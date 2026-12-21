-- =====================================================================
-- Ekip planlama (FTL'ye uygun), nöbetçi (standby) ekip, ekip check-in,
-- otel / transfer bilgisi ve IOCC olay günlüğü
-- =====================================================================

-- Uçucu personelin "göreve hazırım" bildirimi: görev günü başına bir kayıt
create table if not exists ekip_checkin (
    calisan_id int not null references calisan(id),
    gun date not null,
    zaman timestamp not null default now(),
    kaynak varchar(10) not null default 'Mobil' check (kaynak in ('Mobil', 'IOCC')),
    primary key (calisan_id, gun)
);

-- Nöbetçi ekip: havalimanında ya da evde bekleyen personel
create table if not exists standby (
    id serial primary key,
    calisan_id int not null references calisan(id),
    tarih date not null,
    yer varchar(10) not null check (yer in ('Havalimani', 'Ev')),
    baslangic time not null default '05:00',
    bitis time not null default '17:00',
    durum varchar(20) not null default 'Bekliyor' check (durum in ('Bekliyor', 'Gorevlendirildi')),
    sefer_id int references sefer(id),
    unique (calisan_id, tarih)
);

-- Ekip konaklaması için havalimanı başına anlaşmalı otel
create table if not exists otel (
    havalimani_id int primary key references havalimani(id),
    ad varchar(80) not null,
    adres varchar(150) not null,
    telefon varchar(20) not null
);

-- IOCC (Entegre Operasyon Kontrol Merkezi) olay günlüğü
create table if not exists iocc_olay (
    id serial primary key,
    zaman timestamp not null default now(),
    tur varchar(20) not null,
    sefer_id int references sefer(id),
    aciklama varchar(300) not null
);

insert into otel (havalimani_id, ad, adres, telefon)
select h.id, h.sehir || ' Crew Hotel', h.sehir || ' Havalimanı yanı, ekip girişi', '+90 212 555 01' || lpad(h.id::text, 2, '0')
from havalimani h where h.kod <> 'IST'
on conflict do nothing;

-- Bir seferin görev bloğu: aynı uçak + aynı gün + aynı ekip
create or replace function sefer_blogu(p_sefer int, p_calisan int)
returns int[] language sql stable as $$
    select coalesce(array_agg(s.id order by s.kalkis_zamani), '{}')
    from sefer s
    join sefer h on h.id = p_sefer and s.ucak_id = h.ucak_id and s.kalkis_zamani::date = h.kalkis_zamani::date
    join sefer_ekibi se on se.sefer_id = s.id and se.calisan_id = p_calisan
    where s.kalkis_zamani >= h.kalkis_zamani
$$;

-- Bir görev için uygun aday: rütbe, tip yetkisi, izin, aynı gün başka görev, FTL
create or replace function ekip_adaylari(p_blok int[], p_gorev text, p_haric int[] default '{}')
returns table (calisan_id int, ad_soyad varchar, yuk int)
language plpgsql stable as $$
#variable_conflict use_column
begin
    return query
    with b as (
        select min(s.kalkis_zamani)::date as gun, min(u.model_id) as model
        from sefer s join ucak u on u.id = s.ucak_id where s.id = any (p_blok)
    ), yakin as (
        -- bloğun gününden ±6 gün içindeki görevler: iş yükü ve aynı gün meşguliyet
        select se.calisan_id, count(distinct s.kalkis_zamani::date)::int as yuk,
               bool_or(s.kalkis_zamani::date = b.gun and s.id <> all (p_blok)) as mesgul
        from b join sefer s on s.kalkis_zamani >= b.gun - 6 and s.kalkis_zamani < b.gun + 7
        join sefer_ekibi se on se.sefer_id = s.id
        group by se.calisan_id
    )
    select c.id, c.ad_soyad, coalesce(y.yuk, 0)
    from calisan c cross join b
    left join yakin y on y.calisan_id = c.id
    left join pilot p on p.calisan_id = c.id
    left join kabin_memuru k on k.calisan_id = c.id
    where c.durum = 'Aktif' and c.id <> all (p_haric)
      and coalesce(p.rutbe, k.rutbe) = p_gorev
      and coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) >= b.gun
      and (p.calisan_id is null or exists (
            select 1 from pilot_tip_yetkisi t where t.pilot_id = c.id and t.model_id = b.model))
      and not exists (select 1 from izin i where i.calisan_id = c.id and i.durum = 'Onaylandi'
                      and b.gun between i.baslangic and i.bitis)
      and not coalesce(y.mesgul, false)
      and not exists (select 1 from standby sb where sb.calisan_id = c.id and sb.tarih = b.gun
                      and sb.durum = 'Bekliyor')
    order by 3, c.id
    ;
end $$;

-- Bir bloğa tam ekip atar; tam ekip bulunamazsa hiçbir şey eklemez.
create or replace function ekip_blok_ata(p_blok int[]) returns int language plpgsql as $$
declare
    kabin int;
    rol record;
    aday record;
    secilen int[] := '{}';
    gorevler text[] := '{}';
    n int;
begin
    select m.min_kabin_memuru into kabin
    from sefer s join ucak u on u.id = s.ucak_id join ucak_model m on m.id = u.model_id
    where s.id = p_blok[1];

    for rol in select * from (values ('Kaptan', 1, 1), ('Birinci Subay', 1, 2),
                                     ('Kabin Amiri', 1, 3), ('Kabin Memuru', kabin - 1, 4)) v(gorev, adet, sira)
               order by sira loop
        n := 0;
        continue when rol.adet <= 0;
        for aday in select * from ekip_adaylari(p_blok, rol.gorev, secilen) loop
            if ftl_kontrol(aday.calisan_id, p_blok) is null then
                secilen := secilen || aday.calisan_id;
                gorevler := gorevler || rol.gorev;
                n := n + 1;
                exit when n = rol.adet;
            end if;
        end loop;
        if n < rol.adet then return 0; end if;
    end loop;

    perform set_config('akem.ftl_denetlendi', 'evet', true);
    insert into sefer_ekibi (sefer_id, calisan_id, gorev)
    select s, c.id, c.gorev
    from unnest(p_blok) s cross join unnest(secilen, gorevler) c(id, gorev);
    perform set_config('akem.ftl_denetlendi', 'hayir', true);
    return cardinality(secilen) * cardinality(p_blok);
end $$;

-- Ekibi olmayan seferleri uçak-gün bazında bloklara böler ve her bloğa FTL'ye uygun ekip atar.
-- Ekibin üssü İstanbul olduğu için blok yalnızca İstanbul'dan kalkan bir seferle başlar:
-- uçağın günü önce rotasyonlara (İstanbul → ... → İstanbul) ayrılır, ardışık rotasyonlar
-- en fazla 4 sektör ve 13 saat görev süresi olacak şekilde aynı ekibe verilir.
create or replace function ekip_planla(p_ilk date, p_son date)
returns table (eklenen int, eksik int) language plpgsql as $$
declare
    g record;
    blok int[];
    rota int[];
    blok_bas timestamp;
    rota_bas timestamp;
    rota_bit timestamp;
    i int;
    sonuc int;
begin
    eklenen := 0; eksik := 0;
    for g in
        select s.ucak_id, s.kalkis_zamani::date as gun,
               array_agg(s.id order by s.kalkis_zamani) as seferler,
               array_agg(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) order by s.kalkis_zamani) as kalkislar,
               array_agg(s.sure_dakika order by s.kalkis_zamani) as sureler,
               array_agg(h.sehir = 'İstanbul' order by s.kalkis_zamani) as ussten
        from sefer s join havalimani h on h.id = s.kalkis_id
        where s.kalkis_zamani::date between p_ilk and p_son and s.durum <> 'Iptal'
          and not exists (select 1 from sefer_ekibi se where se.sefer_id = s.id)
        group by 1, 2
        order by 2, min(s.kalkis_zamani)
    loop
        blok := '{}';
        rota := '{}';
        for i in 1 .. cardinality(g.seferler) + 1 loop
            -- yeni rotasyon üsten kalkışla başlar (i = n + 1: günün sonu)
            if cardinality(rota) > 0 and (i > cardinality(g.seferler) or g.ussten[i]) then
                if cardinality(blok) > 0 and (cardinality(blok) + cardinality(rota) > 4
                                              or rota_bit - blok_bas > interval '13 hours') then
                    sonuc := ekip_blok_ata(blok);
                    if sonuc = 0 then eksik := eksik + cardinality(blok); else eklenen := eklenen + sonuc; end if;
                    blok := '{}';
                end if;
                if cardinality(blok) = 0 then blok_bas := rota_bas; end if;
                blok := blok || rota;
                rota := '{}';
            end if;
            exit when i > cardinality(g.seferler);
            if cardinality(rota) = 0 then rota_bas := g.kalkislar[i] - interval '60 minutes'; end if;
            rota := rota || g.seferler[i];
            rota_bit := g.kalkislar[i] + make_interval(mins => g.sureler[i]) + interval '30 minutes';
        end loop;
        if cardinality(blok) > 0 then
            sonuc := ekip_blok_ata(blok);
            if sonuc = 0 then eksik := eksik + cardinality(blok); else eklenen := eklenen + sonuc; end if;
        end if;
    end loop;
    return next;
end $$;

-- Her gün için görevsiz ve izinsiz personelden nöbetçi ekip ayırır.
-- Pilotlar: her uçak modeli için o modele yetkili birer kaptan ve F/O, sabah (05-17) ve akşam (11-23) nöbeti.
-- Kabin: 3 kabin amiri ve 6 kabin memuru, sabah/akşam dönüşümlü.
-- Tekrar çalıştırılınca yalnızca eksik kalan nöbetçiyi tamamlar (Otomatik Planla'ya iki kez basmak sayıyı katlamaz).
create or replace function standby_planla(p_ilk date, p_son date) returns int language plpgsql as $$
declare
    gun date;
    rol record;
    toplam int := 0;
    n int;
begin
    for gun in select generate_series(p_ilk, p_son, interval '1 day')::date loop
        for rol in
            select m.id as model, r.gorev, v.bas, v.bit, 1 as adet
            from ucak_model m
            cross join (values ('Kaptan'), ('Birinci Subay')) r(gorev)
            cross join (values (time '05:00', time '17:00'), (time '11:00', time '23:00')) v(bas, bit)
            where exists (select 1 from sefer s join ucak u on u.id = s.ucak_id
                          where u.model_id = m.id and s.kalkis_zamani::date = gun)
            union all
            select null, r.gorev, v.bas, v.bit, r.adet
            from (values ('Kabin Amiri', 2), ('Kabin Memuru', 3)) r(gorev, adet)
            cross join (values (time '05:00', time '17:00'), (time '11:00', time '23:00')) v(bas, bit)
        loop
            insert into standby (calisan_id, tarih, yer, baslangic, bitis)
            select c.id, gun, case when random() < 0.5 then 'Havalimani' else 'Ev' end, rol.bas, rol.bit
            from calisan c
            left join pilot p on p.calisan_id = c.id
            left join kabin_memuru k on k.calisan_id = c.id
            where c.durum = 'Aktif' and coalesce(p.rutbe, k.rutbe) = rol.gorev
              and coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) >= gun
              and (rol.model is null or exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = c.id and t.model_id = rol.model))
              and not exists (select 1 from standby s where s.calisan_id = c.id and s.tarih = gun)
              and not exists (select 1 from sefer_ekibi se join sefer s on s.id = se.sefer_id
                              where se.calisan_id = c.id and s.kalkis_zamani >= gun - 1 and s.kalkis_zamani < gun + 1)
              and not exists (select 1 from izin i where i.calisan_id = c.id and i.durum = 'Onaylandi'
                              and gun between i.baslangic and i.bitis)
            -- önce tek modele yetkili olanlar (çok yetkili pilotlar uçuşa kalsın)
            order by (select count(*) from pilot_tip_yetkisi t where t.pilot_id = c.id), random()
            limit greatest(0, rol.adet - (
                select count(*) from standby s
                left join pilot p on p.calisan_id = s.calisan_id
                left join kabin_memuru k on k.calisan_id = s.calisan_id
                where s.tarih = gun and s.baslangic = rol.bas and coalesce(p.rutbe, k.rutbe) = rol.gorev
                  and (rol.model is null or exists (select 1 from pilot_tip_yetkisi t
                                                    where t.pilot_id = s.calisan_id and t.model_id = rol.model))));
            get diagnostics n = row_count;
            toplam := toplam + n;
        end loop;
    end loop;
    return toplam;
end $$;

-- Nöbetçiyi devreye sokar: p_eski kişinin bloğunu (bu seferden itibaren o günkü seferler)
-- FTL'ye uygun bir nöbetçiye devreder. Dönüş: yeni çalışanın adı, bulunamazsa null.
drop function if exists standby_devreye_al(int, int, text);
create or replace function standby_devreye_al(p_sefer int, p_eski int, p_neden text, p_yedek int default null)
returns text language plpgsql as $$
declare
    blok int[];
    rol text;
    yedek record;
    gun date;
begin
    blok := sefer_blogu(p_sefer, p_eski);
    if cardinality(blok) = 0 then return null; end if;
    select gorev into rol from sefer_ekibi where sefer_id = p_sefer and calisan_id = p_eski;
    select kalkis_zamani::date into gun from sefer where id = p_sefer;

    for yedek in
        select sb.id, sb.calisan_id, c.ad_soyad, sb.yer
        from standby sb
        join calisan c on c.id = sb.calisan_id
        left join pilot p on p.calisan_id = sb.calisan_id
        left join kabin_memuru k on k.calisan_id = sb.calisan_id
        where sb.tarih = gun and sb.durum = 'Bekliyor' and c.durum = 'Aktif'
          and (p_yedek is null or sb.calisan_id = p_yedek)
          and coalesce(p.rutbe, k.rutbe) = rol
          -- rapor saati nöbet saatleri içinde olmalı
          and (select (min(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) - interval '60 minutes')::time
               from sefer s where s.id = any (blok)) between sb.baslangic and sb.bitis
          and coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) >= gun
          and (p.calisan_id is null or exists (
                select 1 from pilot_tip_yetkisi t join ucak u on u.model_id = t.model_id
                join sefer s on s.ucak_id = u.id where s.id = p_sefer and t.pilot_id = sb.calisan_id))
        order by (sb.yer = 'Havalimani') desc, sb.id
    loop
        continue when ftl_kontrol(yedek.calisan_id, blok) is not null;
        delete from sefer_ekibi where calisan_id = p_eski and sefer_id = any (blok);
        insert into sefer_ekibi (sefer_id, calisan_id, gorev) select x, yedek.calisan_id, rol from unnest(blok) x;
        update standby set durum = 'Gorevlendirildi', sefer_id = p_sefer where id = yedek.id;
        insert into ekip_checkin (calisan_id, gun, kaynak) values (yedek.calisan_id, gun, 'IOCC')
            on conflict do nothing;
        insert into iocc_olay (tur, sefer_id, aciklama)
        select 'Yedek Atandi', p_sefer,
               format('%s yerine %s nöbetçisi %s atandı (%s). Neden: %s',
                      (select ad_soyad from calisan where id = p_eski),
                      case yedek.yer when 'Ev' then 'evdeki' else 'havalimanındaki' end,
                      yedek.ad_soyad, rol, p_neden);
        return yedek.ad_soyad;
    end loop;
    return null;
end $$;

-- Ekip görev günleri: rapor saati, check-in durumu, gece konaklama ve transfer
create or replace view ekip_gorev_gunu as
with gunluk as (
    select se.calisan_id, s.kalkis_zamani::date as gun,
           min(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) as ilk_kalkis,
           (array_agg(s.varis_id order by s.kalkis_zamani desc))[1] as son_varis,
           (array_agg(s.id order by s.kalkis_zamani))[1] as ilk_sefer,
           string_agg(s.sefer_no, ', ' order by s.kalkis_zamani) as seferler
    from sefer_ekibi se join sefer s on s.id = se.sefer_id
    where s.durum <> 'Iptal'
    group by 1, 2
)
select g.calisan_id, g.gun, g.ilk_sefer, g.seferler,
       g.ilk_kalkis - interval '60 minutes' as rapor_saati,
       g.ilk_kalkis - interval '105 minutes' as transfer_saati,
       ci.zaman as checkin_zamani,
       case when g.son_varis <> coalesce(c.us_havalimani_id, 1) then o.ad end as otel,
       case when g.son_varis <> coalesce(c.us_havalimani_id, 1) then o.adres end as otel_adres,
       case when g.son_varis <> coalesce(c.us_havalimani_id, 1) then o.telefon end as otel_telefon
from gunluk g
join calisan c on c.id = g.calisan_id
left join ekip_checkin ci on ci.calisan_id = g.calisan_id and ci.gun = g.gun
left join otel o on o.havalimani_id = g.son_varis;
