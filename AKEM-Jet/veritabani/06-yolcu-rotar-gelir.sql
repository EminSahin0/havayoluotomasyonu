-- =====================================================================
-- Özel yolcu talepleri, rötar etki analizi (aktarmalı yolcu ve maliyet),
-- gelir yönetimi ve network planlama
-- =====================================================================

-- ---------- Özel yolcu talepleri ----------
create table if not exists yolcu_talebi (
    id serial primary key,
    bilet_id int not null references bilet(id),
    tur varchar(20) not null check (tur in ('Tekerlekli sandalye', 'Özel yemek', 'Refakatsiz çocuk',
                                            'Evcil hayvan', 'Görme/işitme engelli', 'Medikal ekipman', 'Diğer')),
    aciklama varchar(200) not null default '',
    durum varchar(10) not null default 'Bekliyor' check (durum in ('Bekliyor', 'Karsilandi', 'Reddedildi')),
    olusturma timestamp not null default now(),
    olusturan varchar(40)
);
create index if not exists ix_yolcu_talebi_bilet on yolcu_talebi (bilet_id);

-- ---------- Rötar maliyet kalemleri (TL) ----------
create table if not exists rotar_maliyet (
    kalem varchar(30) primary key,
    tutar numeric(10,2) not null,
    aciklama varchar(150) not null
);
insert into rotar_maliyet values
    ('Otel', 2500, 'Aynı gün alternatif uçuş yoksa yolcu başı bir gece konaklama'),
    ('Ikram', 400, '2 saati aşan bekleyişte yolcu başı yemek'),
    ('Tazminat Ic Hat', 3700, 'SHY-Yolcu: iç hat 100 EUR karşılığı'),
    ('Tazminat Dis Hat', 9250, 'SHY-Yolcu: dış hat 250 EUR karşılığı'),
    ('Asgari Aktarma Suresi', 60, 'Dakika: aktarma için gereken en kısa süre')
on conflict do nothing;

-- Bir sefer p_dakika rötar yaparsa aktarmalı yolcular ne olur?
-- Aktarma: aynı yolcunun, bu seferin varış havalimanından 6 saat içinde kalkan başka aktif bileti.
create or replace function rotar_etkisi(p_sefer int, p_dakika int)
returns table (pnr varchar, yolcu varchar, aktarma_sefer text, aktarma_kalkis timestamp,
               yeni_inis timestamp, kalan_dk int, kaciriyor boolean, alternatif text,
               otel numeric, ikram numeric, tazminat numeric, yeni_bilet numeric)
language sql stable as $$
    with s as (
        -- aktarmalı yolcu, tarifedeki (rötarsız) inişe göre bulunur; böylece rötar kaydedildikten sonra da listede kalır
        select s.*, s.kalkis_zamani + make_interval(mins => s.sure_dakika) as plan_inis,
               s.kalkis_zamani + make_interval(mins => s.sure_dakika + p_dakika) as yeni_inis
        from sefer s where s.id = p_sefer
    ), m as (select kalem, tutar from rotar_maliyet), ak as (
        select b1.pnr, y.ad_soyad, s2.id as s2_id, s2.sefer_no, s2.kalkis_id, s2.varis_id, s2.fiyat,
               s2.kalkis_zamani + make_interval(mins => s2.gecikme_dakika) as s2_kalkis, s.yeni_inis,
               hv.ulke <> 'Türkiye' or hk.ulke <> 'Türkiye' as dis_hat
        from s
        join bilet b1 on b1.sefer_id = s.id and b1.durum = 'Aktif'
        join yolcu y on y.id = b1.yolcu_id
        join bilet b2 on b2.yolcu_id = b1.yolcu_id and b2.durum = 'Aktif' and b2.id <> b1.id
        join sefer s2 on s2.id = b2.sefer_id and s2.kalkis_id = s.varis_id and s2.durum <> 'Iptal'
             and s2.kalkis_zamani > s.plan_inis and s2.kalkis_zamani <= s.plan_inis + interval '6 hours'
        join havalimani hk on hk.id = s2.kalkis_id
        join havalimani hv on hv.id = s2.varis_id
    ), sonuc as (
        select ak.*,
               (extract(epoch from ak.s2_kalkis - ak.yeni_inis) / 60)::int as kalan,
               ak.s2_kalkis < ak.yeni_inis + make_interval(mins => (select tutar from m where kalem = 'Asgari Aktarma Suresi')::int) as kacti
        from ak
    ), alt_ucus as (
        -- Alternatif: yalnızca aktarmayı kaçıran yolcu için; aynı hatta, kendi rötarıyla birlikte
        -- asgari aktarma süresinden sonra kalkan ve boş koltuğu olan ilk uçuş
        select r.*, a.sefer_no as alt_no, a.kalkis as alt_zaman, a.bos
        from sonuc r
        left join lateral (
            select x.sefer_no, x.kalkis_zamani + make_interval(mins => x.gecikme_dakika) as kalkis,
                   um.toplam_koltuk - (select count(*) from bilet b where b.sefer_id = x.id and b.durum = 'Aktif') as bos
            from sefer x join ucak u on u.id = x.ucak_id join ucak_model um on um.id = u.model_id
            where r.kacti and x.kalkis_id = r.kalkis_id and x.varis_id = r.varis_id and x.durum = 'Planlandi' and x.id <> r.s2_id
              and x.kalkis_zamani + make_interval(mins => x.gecikme_dakika)
                  >= r.yeni_inis + make_interval(mins => (select tutar from m where kalem = 'Asgari Aktarma Suresi')::int)
              and um.toplam_koltuk > (select count(*) from bilet b where b.sefer_id = x.id and b.durum = 'Aktif')
            order by 2 limit 1
        ) a on true
    )
    select r.pnr, r.ad_soyad, r.sefer_no, r.s2_kalkis, r.yeni_inis, r.kalan, r.kacti,
           case when not r.kacti then '-'
                when r.alt_no is null then 'Yok (bilet iadesi)'
                else r.alt_no || ' ' || to_char(r.alt_zaman, 'DD.MM HH24:MI') || ' (' || r.bos || ' boş koltuk)' end,
           case when r.kacti and (r.alt_zaman is null or r.alt_zaman::date > r.yeni_inis::date)
                then (select tutar from m where kalem = 'Otel') else 0 end,
           case when r.kacti then (select tutar from m where kalem = 'Ikram') else 0 end,
           case when r.kacti then (select tutar from m where kalem = case when r.dis_hat then 'Tazminat Dis Hat' else 'Tazminat Ic Hat' end) else 0 end,
           case when r.kacti then r.fiyat else 0 end
    from alt_ucus r
$$;

-- ---------- Örnek aktarmalı yolcular (iç hat -> İstanbul -> dış hat) ----------
do $$
declare
    cift record;
    gun date;
    n int := 0;
    y int;
begin
    -- TC şifrelendiyse (13-kisisel-veri-sifreleme.sql) örnek yolcular zaten eklenmiştir
    if (select atttypid from pg_attribute where attrelid = 'yolcu'::regclass and attname = 'tc') = 'bytea'::regtype then return; end if;
    if exists (select 1 from yolcu where tc like '7000000%') then return; end if;
    for gun in select generate_series(current_date, current_date + 3, interval '1 day')::date loop
        for cift in select * from (values ('AK402', 'AK707', 5), ('AK602', 'AK707', 4), ('AK302', 'AK707', 3),
                                          ('AK104', 'AK703', 4), ('AK204', 'AK703', 5), ('AK102', 'AK709', 0),
                                          ('AK202', 'AK705', 0), ('AK502', 'AK707', 3)) v(gelen, giden, adet) loop
            for i in 1 .. cift.adet loop
                n := n + 1;
                insert into yolcu (tc, ad_soyad, telefon)
                values ('7000000' || lpad(n::text, 4, '0'),
                        (array['Selim','Nazan','Orhan','Berna','Kaya','Tülin','Rıza','Melek','Cengiz','Aylin'])[1 + n % 10] || ' ' ||
                        (array['Aktaş','Bayram','Çınar','Duman','Erkan','Fidan','Gezer','Hızlı'])[1 + n % 8],
                        '0532' || lpad((5550000 + n)::text, 7, '0'))
                returning id into y;
                insert into bilet (sefer_id, yolcu_id, fiyat)
                select s.id, y, s.fiyat from sefer s
                where s.sefer_no in (cift.gelen, cift.giden) and s.kalkis_zamani::date = gun;
            end loop;
        end loop;
    end loop;
end $$;

-- ---------- Gelir yönetimi ve network planlama ----------
insert into departman (kod, ad) values ('GELIR', 'Gelir Yönetimi ve Network Planlama') on conflict (kod) do nothing;

do $$
declare yeni int;
begin
    if exists (select 1 from kullanici where kullanici_adi = 'gelir') then return; end if;
    insert into calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi)
    values ('Burcu Tanrıverdi', (select id from departman where kod = 'GELIR'),
            'Gelir Yönetimi ve Network Planlama Uzmanı', '2025-03-01')
    returning id into yeni;
    insert into kullanici (calisan_id, kullanici_adi, sifre_hash)
    values (yeni, 'gelir', crypt('calisan123', gen_salt('bf', 11)));
    update departman set sef_id = yeni where kod = 'GELIR';
end $$;

-- Sezonluk tarife: tarih aralığına göre fiyat çarpanı
create table if not exists sezon_tarifesi (
    id serial primary key,
    ad varchar(40) not null,
    baslangic date not null,
    bitis date not null,
    carpan numeric(4,2) not null check (carpan between 0.5 and 3),
    talep_carpani numeric(4,2) not null default 1 check (talep_carpani > 0),
    check (bitis >= baslangic)
);
insert into sezon_tarifesi (ad, baslangic, bitis, carpan, talep_carpani)
select * from (values ('Kış (normal)', date '2026-11-01', date '2026-12-19', 1.00, 0.85),
                      ('Yılbaşı tatili', date '2026-12-20', date '2027-01-04', 1.25, 1.20),
                      ('Kış (sakin)', date '2027-01-05', date '2027-03-31', 0.90, 0.75),
                      ('Yaz sezonu', date '2027-06-01', date '2027-09-15', 1.35, 1.30)) v
where not exists (select 1 from sezon_tarifesi);

-- Hat bazında baz talep (günlük beklenen yolcu); network planlama uzmanı günceller
create table if not exists hat_talebi (
    program_id int primary key references sefer_programi(id),
    gunluk_talep int not null check (gunluk_talep >= 0),
    guncelleme timestamp not null default now()
);
insert into hat_talebi (program_id, gunluk_talep)
select p.id, case
        when m.ad = '42-600' then 38 + (p.id % 5) * 3
        when hv.ulke <> 'Türkiye' or hk.ulke <> 'Türkiye' then 150 + (p.id * 37) % 80
        else 120 + (p.id * 53) % 110 end
from sefer_programi p
join ucak_model m on m.id = p.model_id
join havalimani hk on hk.id = p.kalkis_id
join havalimani hv on hv.id = p.varis_id
on conflict do nothing;

-- Hat analizi: talep tahmini, doluluk, önerilen uçak ve fiyat
create or replace view gelir_hat_analizi as
with sezon as (
    select coalesce((select talep_carpani from sezon_tarifesi where current_date + 7 between baslangic and bitis order by id desc limit 1), 1) as talep,
           coalesce((select carpan from sezon_tarifesi where current_date + 7 between baslangic and bitis order by id desc limit 1), 1) as fiyat,
           coalesce((select ad from sezon_tarifesi where current_date + 7 between baslangic and bitis order by id desc limit 1), 'Tanımsız') as ad
), satis as (
    select s.program_id,
           avg(b.sayi) filter (where s.kalkis_zamani < current_date) as gecmis_ort,
           sum(b.sayi) filter (where s.kalkis_zamani >= current_date and s.kalkis_zamani < current_date + 14) as gelecek_satis
    from sefer s
    left join lateral (select count(*) as sayi from bilet b where b.sefer_id = s.id and b.durum = 'Aktif') b on true
    where s.kalkis_zamani >= current_date - 14 and s.kalkis_zamani < current_date + 14
    group by s.program_id
), temel as (
    select p.id, p.sefer_no, hk.kod || ' → ' || hv.kod as rota, m.id as model_id, m.ad as model,
           m.toplam_koltuk as kapasite, p.fiyat, p.business_fiyat, h.gunluk_talep,
           round(coalesce(st.gecmis_ort, 0), 1) as gecmis_ort, coalesce(st.gelecek_satis, 0) as gelecek_satis,
           -- tahmin: baz talep x sezon talep çarpanı; gerçekleşen satış daha yüksekse o esas alınır
           greatest(round(h.gunluk_talep * sz.talep), round(coalesce(st.gecmis_ort, 0)))::int as tahmin,
           hv.ulke <> 'Türkiye' or hk.ulke <> 'Türkiye' as dis_hat, sz.ad as sezon, sz.fiyat as sezon_carpani
    from sefer_programi p
    join havalimani hk on hk.id = p.kalkis_id
    join havalimani hv on hv.id = p.varis_id
    join ucak_model m on m.id = p.model_id
    left join hat_talebi h on h.program_id = p.id
    left join satis st on st.program_id = p.id
    cross join sezon sz
    where p.aktif
)
select t.*, round(100.0 * t.tahmin / t.kapasite) as doluluk,
       coalesce((select m2.ad from ucak_model m2
                 where m2.toplam_koltuk >= t.tahmin * 1.05 and (not t.dis_hat or m2.ad <> '42-600')
                 order by m2.toplam_koltuk limit 1),
                (select m3.ad from ucak_model m3 order by m3.toplam_koltuk desc limit 1)) as onerilen_model,
       round(t.fiyat * case when 1.0 * t.tahmin / t.kapasite >= 0.95 then 1.15
                            when 1.0 * t.tahmin / t.kapasite >= 0.85 then 1.08
                            when 1.0 * t.tahmin / t.kapasite < 0.50 then 0.88
                            when 1.0 * t.tahmin / t.kapasite < 0.65 then 0.95 else 1 end / 10) * 10 as onerilen_fiyat
from temel t;

-- Gelecek (henüz satışı süren) seferlerin fiyatlarını program fiyatı x sezon çarpanına göre günceller
create or replace function sezon_tarifesi_uygula() returns int language sql as $$
    with carpanli as (
        select s.id, p.fiyat, p.business_fiyat,
               coalesce((select t.carpan from sezon_tarifesi t
                         where s.kalkis_zamani::date between t.baslangic and t.bitis
                         order by t.id desc limit 1), 1) as carpan
        from sefer s join sefer_programi p on p.id = s.program_id
        where s.durum = 'Planlandi' and s.kalkis_zamani > now()
    ), g as (
        update sefer s set fiyat = round(c.fiyat * c.carpan),
                           business_fiyat = round(c.business_fiyat * c.carpan)
        from carpanli c where c.id = s.id
        returning 1)
    select count(*)::int from g
$$;
