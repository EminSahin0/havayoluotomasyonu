-- Gelir değişikliklerinde admin onayı, sezona göre hat analizi, uçucu personel uyarıları.

-- ---------------------------------------------------------------- 1) Sezona göre hat analizi
-- p_sezon null: gelecek haftanın sezonu. Satış sütunları seçilen sezonun tarih aralığını,
-- sezon seçilmediyse önümüzdeki 14 günü kapsar.
-- Dönüş sütunları değiştiği için önce eskisi kaldırılır
drop function if exists gelir_analizi(int);
create or replace function gelir_analizi(p_sezon int)
returns table (id int, sefer_no text, rota text, model text, kapasite int, gunluk_talep int, gecmis_ort numeric,
               tahmin int, doluluk int, onerilen_model text, fiyat numeric, sezon_fiyati numeric, onerilen_fiyat numeric,
               satilan int, satis_geliri numeric, sezon text, sezon_carpani numeric, rota_uzun text)
language sql stable as $$
    with sezon as (
        select coalesce(max(z.ad), 'Tanımsız') as ad, coalesce(max(z.carpan), 1) as fiyat, coalesce(max(z.talep_carpani), 1) as talep,
               case when p_sezon is null then current_date else max(z.baslangic) end as ilk,
               case when p_sezon is null then current_date + 13 else max(z.bitis) end as son
        from (select * from sezon_tarifesi t
              where case when p_sezon is null then current_date + 7 between t.baslangic and t.bitis else t.id = p_sezon end
              order by t.id desc limit 1) z
    ), gecmis as (
        select s.program_id, avg((select count(*) from bilet b where b.sefer_id = s.id and b.durum = 'Aktif')) as ort
        from sefer s where s.kalkis_zamani >= current_date - 14 and s.kalkis_zamani < current_date
        group by s.program_id
    ), satis as (
        select s.program_id, count(*) as adet, sum(b.fiyat) as gelir
        from sezon z join sefer s on s.kalkis_zamani >= z.ilk and s.kalkis_zamani < z.son + 1
        join bilet b on b.sefer_id = s.id and b.durum = 'Aktif'
        group by s.program_id
    ), temel as (
        select p.id, p.sefer_no, hk.kod || ' → ' || hv.kod as rota, m.ad as model, m.toplam_koltuk as kapasite, p.fiyat,
               h.gunluk_talep, round(coalesce(g.ort, 0), 1) as gecmis_ort,
               -- tahmin: baz talep x sezon talep çarpanı; gerçekleşen satış daha yüksekse o esas alınır
               greatest(round(h.gunluk_talep * z.talep), round(coalesce(g.ort, 0)))::int as tahmin,
               hv.ulke <> 'Türkiye' or hk.ulke <> 'Türkiye' as dis_hat,
               coalesce(st.adet, 0) as adet, coalesce(st.gelir, 0) as gelir, z.ad as sezon, z.fiyat as carpan,
               -- ekranda: havalimanı adı (kodu), ör. Esenboğa (ESB) → İstanbul (IST)
               replace(hk.ad, ' Havalimanı', '') || ' (' || hk.kod || ') → ' || replace(hv.ad, ' Havalimanı', '') || ' (' || hv.kod || ')' as rota_uzun
        from sefer_programi p
        join havalimani hk on hk.id = p.kalkis_id join havalimani hv on hv.id = p.varis_id
        join ucak_model m on m.id = p.model_id
        left join hat_talebi h on h.program_id = p.id
        left join gecmis g on g.program_id = p.id
        left join satis st on st.program_id = p.id
        cross join sezon z
        where p.aktif
    )
    select t.id, t.sefer_no, t.rota, t.model, t.kapasite, t.gunluk_talep, t.gecmis_ort, t.tahmin,
           round(100.0 * t.tahmin / t.kapasite)::int,
           coalesce((select m2.ad from ucak_model m2
                     where m2.toplam_koltuk >= t.tahmin * 1.05 and (not t.dis_hat or m2.ad <> '42-600')
                     order by m2.toplam_koltuk limit 1),
                    (select m3.ad from ucak_model m3 order by m3.toplam_koltuk desc limit 1)),
           t.fiyat, round(t.fiyat * t.carpan),
           round(t.fiyat * case when 1.0 * t.tahmin / t.kapasite >= 0.95 then 1.15
                                when 1.0 * t.tahmin / t.kapasite >= 0.85 then 1.08
                                when 1.0 * t.tahmin / t.kapasite < 0.50 then 0.88
                                when 1.0 * t.tahmin / t.kapasite < 0.65 then 0.95 else 1 end / 10) * 10,
           t.adet::int, t.gelir, t.sezon, t.carpan, t.rota_uzun
    from temel t
$$;
-- Eski görünümün yerini gelir_analizi(null) aldı
drop view if exists gelir_hat_analizi;

-- ---------------------------------------------------------------- 2) Gelir değişikliği onayı
create table if not exists gelir_onay (
    id serial primary key,
    tur varchar(10) not null check (tur in ('Fiyat', 'Ucak', 'Talep', 'Sezon', 'SezonSil', 'Tarife')),
    hedef_id int,                       -- sefer_programi.id ya da sezon_tarifesi.id; yeni sezonda boş
    konu text not null,
    eski text not null,
    yeni text not null,
    veri jsonb not null default '{}',   -- onaylanınca uygulanacak değerler
    isteyen_id int not null references calisan(id),
    istek_zamani timestamp not null default now(),
    durum varchar(10) not null default 'Bekliyor' check (durum in ('Bekliyor', 'Onaylandi', 'Reddedildi')),
    karar_veren_id int references calisan(id),
    karar_zamani timestamp
);
-- Sezon silme isteği türü (tablo önceden oluşturulduysa kısıt güncellenir)
alter table gelir_onay drop constraint if exists gelir_onay_tur_check;
alter table gelir_onay add constraint gelir_onay_tur_check
    check (tur in ('Fiyat', 'Ucak', 'Talep', 'Sezon', 'SezonSil', 'Tarife'));
-- Aynı konuda tek bekleyen istek olur; yenisi eskisinin yerine geçer
create unique index if not exists ux_gelir_onay_bekleyen on gelir_onay (tur, hedef_id) where durum = 'Bekliyor';

-- Gelir birimi bir değişiklik ister. Hiçbir fiyat burada değişmez.
create or replace function gelir_istek(p_tur text, p_hedef int, p_veri jsonb, p_isteyen int) returns void language plpgsql as $$
declare
    k text; e text; y text; v jsonb := p_veri;
begin
    if p_tur in ('Fiyat', 'Ucak', 'Talep') then
        select a.sefer_no || ' ' || a.rota || case p_tur when 'Fiyat' then ' fiyatı' when 'Ucak' then ' uçak modeli' else ' baz talebi' end,
               case p_tur when 'Fiyat' then a.fiyat::int || ' TL' when 'Ucak' then a.model else coalesce(a.gunluk_talep, 0) || ' yolcu/gün' end,
               case p_tur when 'Fiyat' then a.onerilen_fiyat::int || ' TL' when 'Ucak' then a.onerilen_model else (p_veri ->> 'talep') || ' yolcu/gün' end,
               case p_tur when 'Fiyat' then jsonb_build_object('fiyat', a.onerilen_fiyat)
                          when 'Ucak' then jsonb_build_object('model', a.onerilen_model) else p_veri end
        into k, e, y, v
        from gelir_analizi(null) a where a.id = p_hedef;
        if k is null then raise exception 'Aktif hat bulunamadı.'; end if;
    elsif p_tur = 'Sezon' then
        y := format('%s: %s – %s, fiyat ×%s, talep ×%s', p_veri ->> 'ad', to_char((p_veri ->> 'bas')::date, 'DD.MM.YYYY'),
                    to_char((p_veri ->> 'bit')::date, 'DD.MM.YYYY'), p_veri ->> 'carpan', p_veri ->> 'talep');
        if p_hedef is null then
            k := 'Yeni sezon'; e := '-';
        else
            select 'Sezon: ' || z.ad, format('%s: %s – %s, fiyat ×%s, talep ×%s', z.ad, to_char(z.baslangic, 'DD.MM.YYYY'),
                   to_char(z.bitis, 'DD.MM.YYYY'), z.carpan, z.talep_carpani)
            into k, e from sezon_tarifesi z where z.id = p_hedef;
        end if;
    elsif p_tur = 'SezonSil' then
        select 'Sezonu sil: ' || z.ad, format('%s: %s – %s, fiyat ×%s, talep ×%s', z.ad, to_char(z.baslangic, 'DD.MM.YYYY'),
               to_char(z.bitis, 'DD.MM.YYYY'), z.carpan, z.talep_carpani), 'Silinecek'
        into k, e, y from sezon_tarifesi z where z.id = p_hedef;
        if k is null then raise exception 'Sezon bulunamadı.'; end if;
    else
        k := 'Sezon tarifesini seferlere uygula'; e := 'Mevcut sefer fiyatları';
        select count(*) || ' gelecek sefer: program fiyatı × sezon çarpanı' into y
        from sefer where durum = 'Planlandi' and kalkis_zamani > now();
    end if;
    if e = y then raise exception '% zaten %. Değişiklik yok.', k, y; end if;
    insert into gelir_onay (tur, hedef_id, konu, eski, yeni, veri, isteyen_id)
    values (p_tur, case when p_tur = 'Tarife' then 0 else p_hedef end, k, e, y, v, p_isteyen)
    on conflict (tur, hedef_id) where durum = 'Bekliyor'
    do update set konu = excluded.konu, eski = excluded.eski, yeni = excluded.yeni, veri = excluded.veri,
                  isteyen_id = excluded.isteyen_id, istek_zamani = now();
end $$;

-- Admin kararı. Değişiklik ancak onaylanınca uygulanır.
create or replace function gelir_karar(p_id int, p_onay boolean, p_karar_veren int) returns text language plpgsql as $$
declare
    o gelir_onay; n int;
begin
    if not exists (select 1 from calisan c join departman d on d.id = c.departman_id where c.id = p_karar_veren and d.kod = 'YONETIM') then
        raise exception 'Gelir değişikliğini yalnızca admin onaylayabilir.';
    end if;
    select * into o from gelir_onay where id = p_id for update;
    if o.id is null or o.durum <> 'Bekliyor' then raise exception 'Bu istek daha önce sonuçlandırılmış.'; end if;
    update gelir_onay set durum = case when p_onay then 'Onaylandi' else 'Reddedildi' end,
                          karar_veren_id = p_karar_veren, karar_zamani = now() where id = p_id;
    if not p_onay then return o.konu || ': reddedildi, hiçbir şey değişmedi.'; end if;

    if o.tur = 'Fiyat' then
        update sefer_programi p set business_fiyat = round(p.business_fiyat * (o.veri ->> 'fiyat')::numeric / p.fiyat),
                                    fiyat = (o.veri ->> 'fiyat')::numeric
        where p.id = o.hedef_id;
        update sefer s set fiyat = round(x.fiyat * x.carpan), business_fiyat = round(x.business_fiyat * x.carpan)
        from (select s2.id, p.fiyat, p.business_fiyat,
                     coalesce((select z.carpan from sezon_tarifesi z
                               where s2.kalkis_zamani::date between z.baslangic and z.bitis order by z.id desc limit 1), 1) as carpan
              from sefer s2 join sefer_programi p on p.id = s2.program_id
              where p.id = o.hedef_id and s2.durum = 'Planlandi' and s2.kalkis_zamani > now()) x
        where x.id = s.id;
        get diagnostics n = row_count;
        return format('%s: %s oldu, %s gelecek sefere yansıdı.', o.konu, o.yeni, n);
    elsif o.tur = 'Ucak' then
        update sefer_programi set model_id = (select id from ucak_model where ad = o.veri ->> 'model'), tercih_ucak_id = null
        where id = o.hedef_id;
    elsif o.tur = 'Talep' then
        insert into hat_talebi (program_id, gunluk_talep) values (o.hedef_id, (o.veri ->> 'talep')::int)
        on conflict (program_id) do update set gunluk_talep = excluded.gunluk_talep, guncelleme = now();
    elsif o.tur = 'Sezon' and o.hedef_id is null then
        insert into sezon_tarifesi (ad, baslangic, bitis, carpan, talep_carpani)
        values (o.veri ->> 'ad', (o.veri ->> 'bas')::date, (o.veri ->> 'bit')::date, (o.veri ->> 'carpan')::numeric, (o.veri ->> 'talep')::numeric);
    elsif o.tur = 'SezonSil' then
        delete from sezon_tarifesi where id = o.hedef_id;
        -- silinen sezon için bekleyen düzenleme isteği artık anlamsız
        update gelir_onay set durum = 'Reddedildi', karar_veren_id = p_karar_veren, karar_zamani = now()
        where tur = 'Sezon' and hedef_id = o.hedef_id and durum = 'Bekliyor';
        return o.konu || ': onaylandı, sezon silindi. Sefer fiyatlarına yansıması için "Seferlere Uygula" gerekir.';
    elsif o.tur = 'Sezon' then
        update sezon_tarifesi set ad = o.veri ->> 'ad', baslangic = (o.veri ->> 'bas')::date, bitis = (o.veri ->> 'bit')::date,
                                  carpan = (o.veri ->> 'carpan')::numeric, talep_carpani = (o.veri ->> 'talep')::numeric
        where id = o.hedef_id;
    else
        n := sezon_tarifesi_uygula();
        return format('%s gelecek seferin fiyatı güncellendi.', n);
    end if;
    return o.konu || ': onaylandı → ' || o.yeni;
end $$;

-- ---------------------------------------------------------------- 3) Uçucu personel uyarıları
-- Sağlık raporu / kabin sertifikası 30 gün içinde bitenler ve bugünden itibaren 7 gün içinde
-- FTL sınırının %90'ına ulaşanlar. seviye 2: kırmızı (süresi geçmiş / ihlal), 1: sarı.
create or replace function ucucu_uyarilari(p_calisan int default null)
returns table (calisan_id int, seviye int, mesaj text) language sql stable as $$
    select b.id, case when b.bitis < current_date then 2 else 1 end,
           b.belge || case when b.bitis < current_date then format(' %s tarihinde bitti. Yenilenene kadar görev verilemez.', to_char(b.bitis, 'DD.MM.YYYY'))
                           when b.bitis = current_date then ' bugün bitiyor.'
                           else format(' %s gün sonra bitiyor (%s).', b.bitis - current_date, to_char(b.bitis, 'DD.MM.YYYY')) end
    from (select p.calisan_id as id, 'Sağlık raporu' as belge, p.saglik_rapor_bitis as bitis from pilot p
          union all select k.calisan_id, 'Kabin sertifikası', k.sertifika_bitis from kabin_memuru k) b
    where b.bitis <= current_date + 30 and (p_calisan is null or b.id = p_calisan)
    union all
    select x.calisan_id, x.seviye, x.mesaj
    from (select distinct on (f.calisan_id, l.ad) f.calisan_id, case when l.deger > l.sinir then 2 else 1 end as seviye,
                 format('%s %s: %s / %s saat, kalan %s.', to_char(f.gun, 'DD.MM'), l.ad, l.deger / 60 || ':' || lpad((l.deger % 60)::text, 2, '0'),
                        l.sinir / 60, greatest(0, l.sinir - l.deger) / 60 || ':' || lpad((greatest(0, l.sinir - l.deger) % 60)::text, 2, '0')) as mesaj
          from ftl_durumu f
          cross join lateral (values ('günlük görev süresi', f.fdp_dk, 780), ('7 günlük görev süresi', f.gorev_7g_dk, 3600),
                                     ('28 günlük uçuş süresi', f.ucus_28g_dk, 6000)) l(ad, deger, sinir)
          where f.gun between current_date and current_date + 6 and l.deger >= l.sinir * 0.9
            and (p_calisan is null or f.calisan_id = p_calisan)
          order by f.calisan_id, l.ad, l.deger desc) x
$$;
