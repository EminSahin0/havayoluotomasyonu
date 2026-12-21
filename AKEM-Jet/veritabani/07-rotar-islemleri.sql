-- =====================================================================
-- Rötar yönetimi: rötar kaydı (zincirleme gecikme), uçak değişimi (aircraft swap),
-- ekip kaydırma ve yedek atama (crew swap & standby)
-- =====================================================================

alter table sefer drop constraint if exists sefer_rotar_kodu_check;

-- Uçağın o günkü kalan rotasyonu: bu seferden itibaren aynı uçağın seferleri
create or replace function kalan_rotasyon(p_sefer int) returns int[] language sql stable as $$
    select coalesce(array_agg(s.id order by s.kalkis_zamani), '{}')
    from sefer s join sefer h on h.id = p_sefer
    where s.ucak_id = h.ucak_id and s.kalkis_zamani::date = h.kalkis_zamani::date
      and s.kalkis_zamani >= h.kalkis_zamani and s.durum <> 'Iptal'
$$;

-- Rötarı kaydeder; aynı uçağın sonraki seferlerine zincirleme gecikme yansıtır
-- (iki sefer arası en az 35 dk yer hizmeti), kapıları yeniden atar, IOCC günlüğüne yazar.
create or replace function rotar_kaydet(p_sefer int, p_dakika int, p_aciklama text)
returns int language plpgsql as $$
declare
    r record;
    onceki_inis timestamp;
    gecikme int;
    etkilenen int := 0;
    gun date;
begin
    select kalkis_zamani::date into gun from sefer where id = p_sefer;
    update sefer set gecikme_dakika = p_dakika, rotar_aciklama = left(coalesce(p_aciklama, ''), 100)
    where id = p_sefer;
    for r in select s.id, s.kalkis_zamani, s.sure_dakika, s.gecikme_dakika
             from sefer s where s.id = any (kalan_rotasyon(p_sefer)) order by s.kalkis_zamani loop
        if r.id = p_sefer then
            gecikme := p_dakika;
        else
            gecikme := greatest(0, ceil(extract(epoch from onceki_inis + interval '35 minutes' - r.kalkis_zamani) / 60)::int);
            if gecikme <> r.gecikme_dakika then
                update sefer set gecikme_dakika = gecikme,
                       rotar_aciklama = case when gecikme > 0 then 'Zincirleme rötar' else '' end
                where id = r.id;
                etkilenen := etkilenen + 1;
            end if;
        end if;
        onceki_inis := r.kalkis_zamani + make_interval(mins => gecikme + r.sure_dakika);
    end loop;
    insert into iocc_olay (tur, sefer_id, aciklama)
    values ('Rotar', p_sefer, format('%s dk rötar kaydedildi (%s). Zincirleme etkilenen sefer: %s',
                                     p_dakika, coalesce(nullif(p_aciklama, ''), 'neden belirtilmedi'), etkilenen));
    perform kapi_ata(gun, gun);
    return etkilenen;
end $$;


-- Rötar kaydedilmeden önce zincirleme etkiyi gösterir: aynı uçağın o günkü kalan seferleri
-- yeni kalkış saati ve gecikmesiyle (rotar_kaydet ile aynı hesap: iki sefer arası en az 35 dk).
create or replace function rotar_zinciri(p_sefer int, p_dakika int)
returns table (sefer_id int, sefer_no varchar, rota text, plan_kalkis timestamp, yeni_kalkis timestamp,
               gecikme int, yolcu int, kapi varchar)
language plpgsql stable as $$
#variable_conflict use_column
declare
    r record;
    onceki_inis timestamp;
    g int;
begin
    for r in select s.id, s.sefer_no, hk.kod || '→' || hv.kod as rota, s.kalkis_zamani, s.sure_dakika, s.kapi,
                    (select count(*)::int from bilet b where b.sefer_id = s.id and b.durum = 'Aktif') as yolcu
             from sefer s join havalimani hk on hk.id = s.kalkis_id join havalimani hv on hv.id = s.varis_id
             where s.id = any (kalan_rotasyon(p_sefer)) order by s.kalkis_zamani loop
        g := case when r.id = p_sefer then p_dakika
                  else greatest(0, ceil(extract(epoch from onceki_inis + interval '35 minutes' - r.kalkis_zamani) / 60)::int) end;
        onceki_inis := r.kalkis_zamani + make_interval(mins => g + r.sure_dakika);
        sefer_id := r.id; sefer_no := r.sefer_no; rota := r.rota; plan_kalkis := r.kalkis_zamani;
        yeni_kalkis := r.kalkis_zamani + make_interval(mins => g); gecikme := g; yolcu := r.yolcu; kapi := r.kapi;
        return next;
    end loop;
end $$;

-- Zincirdeki her gecikmeli seferin aktarmalı yolcuları (rotar_etkisi, o seferin kendi gecikmesiyle)
create or replace function rotar_zincir_etkisi(p_sefer int, p_dakika int)
returns table (etkilenen_sefer varchar, pnr varchar, yolcu varchar, aktarma_sefer text, aktarma_kalkis timestamp,
               yeni_inis timestamp, kalan_dk int, kaciriyor boolean, alternatif text,
               otel numeric, ikram numeric, tazminat numeric, yeni_bilet numeric)
language sql stable as $$
    select z.sefer_no, e.*
    from rotar_zinciri(p_sefer, p_dakika) z
    cross join lateral rotar_etkisi(z.sefer_id, z.gecikme) e
    where z.sefer_id = p_sefer or z.gecikme > 0
$$;

-- Rötar senaryosunda ekibin FTL durumu
create or replace function rotar_ekip_riski(p_sefer int, p_dakika int)
returns table (calisan_id int, ad_soyad varchar, gorev varchar, fdp_simdi int, fdp_rotarli int, ihlal text)
language sql stable as $$
    select se.calisan_id, c.ad_soyad, se.gorev,
           (select g.fdp_dk from ekip_gorevleri(se.calisan_id) g where g.gun = s.kalkis_zamani::date),
           (select g.fdp_dk from ekip_gorevleri(se.calisan_id, '{}', '{}', p_sefer, p_dakika) g where g.gun = s.kalkis_zamani::date),
           (select string_agg(to_char(g.gun, 'DD.MM') || ': ' || g.ihlal, ' | ' order by g.gun)
            from ekip_gorevleri(se.calisan_id, '{}', '{}', p_sefer, p_dakika) g
            where g.gun between s.kalkis_zamani::date and s.kalkis_zamani::date + 1 and g.ihlal is not null)
    from sefer s
    join sefer_ekibi se on se.sefer_id = s.id
    join calisan c on c.id = se.calisan_id
    where s.id = p_sefer
    order by array_position(array['Kaptan', 'Birinci Subay', 'Kabin Amiri', 'Kabin Memuru'], se.gorev::text), c.ad_soyad
$$;

-- Uçak değişimi adayları:
--  'Boşta'  : hangarda/boşta bekleyen, o saatte kalkış yerinde olan uçak
--  'Takas'  : aynı yerden ±2 saat içinde kalkan, daha az yolculu bir iç hat seferinin uçağı
create or replace function ucak_degisim_adaylari(p_sefer int)
returns table (ucak_id int, kuyruk_no varchar, model varchar, kapasite int, tur text,
               diger_sefer int, diger_sefer_no text, diger_yolcu int, aciklama text)
language sql stable as $$
    with h as (
        select s.*, kalan_rotasyon(s.id) as rota,
               (select max(cnt) from (select count(*) cnt from bilet b where b.sefer_id = any (kalan_rotasyon(s.id))
                                       and b.durum = 'Aktif' group by b.sefer_id) x) as yolcu,
               (select max(s2.kalkis_zamani + make_interval(mins => s2.sure_dakika + s2.gecikme_dakika))
                from sefer s2 where s2.id = any (kalan_rotasyon(s.id))) as rota_bitis,
               (select array_agg(se.calisan_id) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kaptan', 'Birinci Subay')) as pilotlar,
               (select count(*) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kabin Amiri', 'Kabin Memuru')) as kabin,
               (select m.min_kabin_memuru from ucak u join ucak_model m on m.id = u.model_id where u.id = s.ucak_id) as min_kabin
        from sefer s where s.id = p_sefer
    ), uygun_ucak as (
        select u.id, u.kuyruk_no, m.ad, m.toplam_koltuk, m.id as model_id
        from ucak u join ucak_model m on m.id = u.model_id
        join bakim_durumu bd on bd.ucak_id = u.id
        cross join h
        where u.durum = 'Aktif' and u.id <> h.ucak_id and not bd.ucusa_engel and bd.acheck_kalan > 10
          -- büyük uçak daha çok kabin görevlisi ister: mevcut kabin ekibi yeni modele yetmeli
          and m.min_kabin_memuru <= h.kabin
          and not exists (select 1 from bakim_kaydi b where b.ucak_id = u.id and b.bitis is null)
          -- mevcut pilotlar yeni modele yetkili olmalı
          and not exists (select 1 from unnest(h.pilotlar) pl
                          where not exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = pl and t.model_id = m.id))
    ), konum as (
        -- uçağın h.kalkis anındaki yeri: o günkü son inişi; hiç uçmadıysa üs (İstanbul)
        select uu.*,
               coalesce((select s.varis_id from sefer s where s.ucak_id = uu.id and s.durum <> 'Iptal'
                           and s.kalkis_zamani::date = h.kalkis_zamani::date
                           and s.kalkis_zamani + make_interval(mins => s.sure_dakika + s.gecikme_dakika) <= h.kalkis_zamani
                         order by s.kalkis_zamani desc limit 1),
                        (select id from havalimani where kod = 'IST')) as yer
        from uygun_ucak uu cross join h
    )
    select k.id, k.kuyruk_no, k.ad, k.toplam_koltuk, 'Boşta', null::int, null::text, null::int,
           'Hangarda / boşta, ' || (select kod from havalimani where id = k.yer) || ' havalimanında'
    from konum k cross join h
    where k.yer = h.kalkis_id and k.toplam_koltuk >= coalesce(h.yolcu, 0)
      and not exists (select 1 from sefer s where s.ucak_id = k.id and s.durum <> 'Iptal'
                      and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) < h.rota_bitis + interval '35 minutes'
                      and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika + s.sure_dakika) > h.kalkis_zamani - interval '45 minutes')
    union all
    select k.id, k.kuyruk_no, k.ad, k.toplam_koltuk, 'Takas', d.id, d.sefer_no || ' ' || to_char(d.kalkis_zamani, 'HH24:MI'),
           d.yolcu::int, d.rota || ' iç hat seferi rötarı üstlenir'
    from konum k cross join h
    join lateral (
        select s.id, s.sefer_no, s.kalkis_zamani, hk.kod || '→' || hv.kod as rota,
               (select count(*) from bilet b where b.sefer_id = s.id and b.durum = 'Aktif') as yolcu,
               (select array_agg(se.calisan_id) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kaptan', 'Birinci Subay')) as pilotlar,
               (select count(*) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kabin Amiri', 'Kabin Memuru')) as kabin
        from sefer s
        join havalimani hk on hk.id = s.kalkis_id join havalimani hv on hv.id = s.varis_id
        where s.ucak_id = k.id and s.kalkis_id = h.kalkis_id and s.durum = 'Planlandi'
          and hk.ulke = 'Türkiye' and hv.ulke = 'Türkiye'
          and s.kalkis_zamani between h.kalkis_zamani - interval '2 hours' and h.kalkis_zamani + interval '2 hours'
    ) d on true
    where d.yolcu < coalesce(h.yolcu, 0) and k.toplam_koltuk >= coalesce(h.yolcu, 0)
      -- takas edilen seferin kabin ekibi de gecikmeli uçağa yetmeli
      and d.kabin >= h.min_kabin
      -- takas edilen seferin pilotları da gecikmeli uçağın modeline yetkili olmalı
      and not exists (select 1 from unnest(d.pilotlar) pl
                      where not exists (select 1 from pilot_tip_yetkisi t join ucak u on u.model_id = t.model_id
                                        where t.pilot_id = pl and u.id = h.ucak_id))
$$;

-- Uçak değişimini uygular: gecikmeli uçağın kalan rotasyonu yeni uçağa geçer;
-- takasta diğer seferin kalan rotasyonu gecikmeli uçağa geçer.
create or replace function ucak_degistir(p_sefer int, p_yeni_ucak int, p_diger_sefer int default null)
returns int language plpgsql as $$
declare
    eski_ucak int;
    rota1 int[] := kalan_rotasyon(p_sefer);
    rota2 int[] := case when p_diger_sefer is null then '{}' else kalan_rotasyon(p_diger_sefer) end;
    gun date;
begin
    select ucak_id, kalkis_zamani::date into eski_ucak, gun from sefer where id = p_sefer;
    update sefer set ucak_id = p_yeni_ucak where id = any (rota1);
    update sefer set ucak_id = eski_ucak where id = any (rota2);
    insert into iocc_olay (tur, sefer_id, aciklama)
    select 'Ucak Degisimi', p_sefer,
           format('%s → %s. %s sefer yeni uçağa geçti.', (select kuyruk_no from ucak where id = eski_ucak),
                  (select kuyruk_no from ucak where id = p_yeni_ucak), cardinality(rota1))
           || case when p_diger_sefer is null then ''
                   else format(' Takas: %s seferi ve sonrası %s uçağına geçti.',
                               (select sefer_no from sefer where id = p_diger_sefer),
                               (select kuyruk_no from ucak where id = eski_ucak)) end;
    perform kapi_ata(gun, gun);
    return cardinality(rota1) + cardinality(rota2);
end $$;

-- Ekip kaydırma seçenekleri: nöbetçi ya da başka seferin aynı rütbedeki ekip üyesiyle yer değiştirme
create or replace function ekip_kaydirma_adaylari(p_sefer int, p_calisan int)
returns table (calisan_id int, ad_soyad varchar, tur text, diger_sefer int, aciklama text)
language plpgsql stable as $$
#variable_conflict use_column
declare
    blok int[] := sefer_blogu(p_sefer, p_calisan);
    rol text;
    gun date;
    model int;
begin
    select se.gorev, s.kalkis_zamani::date, u.model_id into rol, gun, model
    from sefer_ekibi se join sefer s on s.id = se.sefer_id join ucak u on u.id = s.ucak_id
    where se.sefer_id = p_sefer and se.calisan_id = p_calisan;

    return query
    select sb.calisan_id, c.ad_soyad, 'Nöbetçi'::text, null::int,
           case sb.yer when 'Ev' then 'Evde nöbetçi' else 'Havalimanında nöbetçi' end
           || ' ' || to_char(sb.baslangic, 'HH24:MI') || '-' || to_char(sb.bitis, 'HH24:MI')
    from standby sb
    join calisan c on c.id = sb.calisan_id
    left join pilot p on p.calisan_id = c.id
    left join kabin_memuru k on k.calisan_id = c.id
    where sb.tarih = gun and sb.durum = 'Bekliyor' and coalesce(p.rutbe, k.rutbe) = rol
      and (select (min(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) - interval '60 minutes')::time
           from sefer s where s.id = any (blok)) between sb.baslangic and sb.bitis
      and (p.calisan_id is null or exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = c.id and t.model_id = model))
      and ftl_kontrol(sb.calisan_id, blok) is null
    order by (sb.yer = 'Havalimani') desc;

    return query
    select x.calisan_id, c.ad_soyad, 'Takas'::text, x.sefer_id, x.sefer_no || ' ' || to_char(x.kalkis_zamani, 'HH24:MI') || ' ekibinden'
    from (
        select distinct on (se.calisan_id) se.calisan_id, s.id as sefer_id, s.sefer_no, s.kalkis_zamani
        from sefer_ekibi se join sefer s on s.id = se.sefer_id
        join sefer h on h.id = p_sefer
        where se.gorev = rol and se.calisan_id <> p_calisan and s.id <> all (blok)
          and s.kalkis_zamani::date = gun and s.kalkis_id = h.kalkis_id and s.durum = 'Planlandi'
          and s.kalkis_zamani > now()
        order by se.calisan_id, s.kalkis_zamani
    ) x
    join calisan c on c.id = x.calisan_id
    join sefer s2 on s2.id = x.sefer_id join ucak u2 on u2.id = s2.ucak_id
    where (rol not in ('Kaptan', 'Birinci Subay')
           or (exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = x.calisan_id and t.model_id = model)
               and exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = p_calisan and t.model_id = u2.model_id)))
      and ftl_kontrol(x.calisan_id, blok, sefer_blogu(x.sefer_id, x.calisan_id)) is null
      and ftl_kontrol(p_calisan, sefer_blogu(x.sefer_id, x.calisan_id), blok) is null
    limit 8;
end $$;

-- Ekip takası: iki kişinin bloklarını değiştirir
create or replace function ekip_takas(p_sefer int, p_calisan int, p_diger_sefer int, p_diger int)
returns void language plpgsql as $$
declare
    blok1 int[] := sefer_blogu(p_sefer, p_calisan);
    blok2 int[] := sefer_blogu(p_diger_sefer, p_diger);
    rol text;
begin
    select gorev into rol from sefer_ekibi where sefer_id = p_sefer and calisan_id = p_calisan;
    delete from sefer_ekibi where (calisan_id = p_calisan and sefer_id = any (blok1))
                               or (calisan_id = p_diger and sefer_id = any (blok2));
    insert into sefer_ekibi (sefer_id, calisan_id, gorev)
    select x, p_diger, rol from unnest(blok1) x
    union all
    select x, p_calisan, rol from unnest(blok2) x;
    insert into iocc_olay (tur, sefer_id, aciklama)
    select 'Ekip Takasi', p_sefer,
           format('%s (%s) ile %s (%s) görevleri değiştirildi.',
                  (select ad_soyad from calisan where id = p_calisan), (select sefer_no from sefer where id = p_sefer),
                  (select ad_soyad from calisan where id = p_diger), (select sefer_no from sefer where id = p_diger_sefer));
end $$;
