-- =====================================================================
-- IOCC alarm ekranı ve otomatik yedek ekip
-- =====================================================================

create or replace view iocc_alarm as
-- 1) Göreve hazırım bildirimi yapmayan uçucu personel (rapor saatine 90 dk kala)
select g.rapor_saati as zaman,
       case when now() >= g.rapor_saati - interval '30 minutes' then 'Kritik' else 'Uyarı' end as seviye,
       'Check-in yok'::text as tur, g.ilk_sefer as sefer_id, g.calisan_id,
       format('%s, %s görevi için "göreve hazırım" bildirimi yapmadı (rapor %s)',
              c.ad_soyad, g.seferler, to_char(g.rapor_saati, 'HH24:MI')) as mesaj
from ekip_gorev_gunu g
join calisan c on c.id = g.calisan_id
join sefer s on s.id = g.ilk_sefer
where g.checkin_zamani is null and g.gun between current_date and current_date + 1
  and now() >= g.rapor_saati - interval '90 minutes'
  and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
union all
-- 2) Eksik ekipli sefer (48 saat içinde)
select s.kalkis_zamani, 'Kritik', 'Eksik ekip', s.id, null,
       format('%s %s: ekip eksik (kaptan %s, F/O %s, kabin %s/%s)', s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM HH24:MI'),
              count(*) filter (where se.gorev = 'Kaptan'), count(*) filter (where se.gorev = 'Birinci Subay'),
              count(*) filter (where se.gorev in ('Kabin Amiri', 'Kabin Memuru')), m.min_kabin_memuru)
from sefer s
join ucak u on u.id = s.ucak_id join ucak_model m on m.id = u.model_id
left join sefer_ekibi se on se.sefer_id = s.id
where s.durum = 'Planlandi' and s.kalkis_zamani > now() and s.kalkis_zamani < now() + interval '48 hours'
group by s.id, m.min_kabin_memuru
having count(*) filter (where se.gorev = 'Kaptan') = 0 or count(*) filter (where se.gorev = 'Birinci Subay') = 0
    or count(*) filter (where se.gorev in ('Kabin Amiri', 'Kabin Memuru')) < m.min_kabin_memuru
union all
-- 3) FTL ihlali (genelde rötar sonrası mesai dolması)
select f.gorev_bas, 'Kritik', 'FTL ihlali',
       (select se.sefer_id from sefer_ekibi se join sefer s on s.id = se.sefer_id
        where se.calisan_id = f.calisan_id and s.kalkis_zamani::date = f.gun order by s.kalkis_zamani limit 1),
       f.calisan_id,
       format('%s (%s) %s: %s. Görev süresi %s sa %s dk', f.ad_soyad, f.rutbe, to_char(f.gun, 'DD.MM'), f.ihlal,
              f.fdp_dk / 60, f.fdp_dk % 60)
from ftl_durumu f
where f.ihlal is not null and f.gun between current_date and current_date + 2
union all
-- 4) Bakım: uçuşa engel arıza, zorunlu bakım süresi dolmuş ya da bakımdaki uçağa planlı sefer
select min(s.kalkis_zamani), 'Kritik', 'Bakım', min(s.id), null,
       format('%s: %s — 24 saat içinde %s planlı sefer', b.kuyruk_no,
              case when b.ucusa_engel then 'uçuşa engel açık arıza'
                   when b.durum = 'Bakimda' then 'uçak bakımda'
                   else format('A-check süresi doldu (%s sa aşım)', -b.acheck_kalan) end, count(*))
from bakim_durumu b
join sefer s on s.ucak_id = b.ucak_id and s.durum = 'Planlandi'
     and s.kalkis_zamani > now() and s.kalkis_zamani < now() + interval '24 hours'
where b.ucusa_engel or b.acheck_kalan <= 0 or b.durum = 'Bakimda'
group by b.ucak_id, b.kuyruk_no, b.ucusa_engel, b.durum, b.acheck_kalan
union all
-- 5) Kapı çakışması
select k.bas, 'Uyarı', 'Kapı çakışması', coalesce(k.kalkis_sefer, k.inis_sefer), null,
       format('%s kapısında %s itibarıyla çakışma', k.kapi, to_char(k.bas, 'DD.MM HH24:MI'))
from kapi_cakismasi k
where k.bas > now() - interval '1 hour' and k.bas < now() + interval '48 hours'
union all
-- 6) Rötarlı seferler
select s.kalkis_zamani, case when s.gecikme_dakika >= 180 then 'Kritik' else 'Uyarı' end, 'Rötar', s.id, null,
       format('%s %s: %s dk rötar %s', s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM HH24:MI'), s.gecikme_dakika,
              coalesce(nullif('(' || s.rotar_aciklama || ')', '()'), ''))
from sefer s
where s.gecikme_dakika > 0 and s.durum = 'Planlandi'
  and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
  and s.kalkis_zamani < now() + interval '24 hours'
union all
-- 7) Kalkışa 24 saatten az kaldığı hâlde karşılanmamış özel yolcu talepleri
--    Her talep ayrı satır: yolcunun adı, PNR'ı, koltuğu, talep türü ve açıklaması görünür
select s.kalkis_zamani, case when s.kalkis_zamani < now() + interval '3 hours' then 'Kritik' else 'Uyarı' end,
       'Özel talep', s.id, null,
       format('%s %s: %s, PNR %s, koltuk %s — %s%s', s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM HH24:MI'),
              y.ad_soyad, b.pnr, coalesce(b.koltuk_no, 'seçilmedi'), t.tur,
              coalesce(nullif(' (' || t.aciklama || ')', ' ()'), ''))
from yolcu_talebi t join bilet b on b.id = t.bilet_id and b.durum = 'Aktif' join sefer s on s.id = b.sefer_id
     join yolcu y on y.id = b.yolcu_id
where t.durum = 'Bekliyor' and s.durum in ('Planlandi', 'Boarding')
  and s.kalkis_zamani > now() and s.kalkis_zamani < now() + interval '24 hours';

-- Rapor saatine 30 dk kala hâlâ check-in yapmamış personelin yerine otomatik nöbetçi atar.
create or replace function iocc_otomatik_yedek() returns int language plpgsql as $$
declare
    r record;
    yeni text;
    atanan int := 0;
begin
    for r in select g.calisan_id, g.ilk_sefer, c.ad_soyad, g.seferler
             from ekip_gorev_gunu g
             join calisan c on c.id = g.calisan_id
             join sefer s on s.id = g.ilk_sefer
             where g.checkin_zamani is null and g.gun between current_date and current_date + 1
               and now() >= g.rapor_saati - interval '30 minutes'
               and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
    loop
        yeni := standby_devreye_al(r.ilk_sefer, r.calisan_id, 'göreve hazırım bildirimi yapılmadı');
        if yeni is not null then
            atanan := atanan + 1;
        elsif not exists (select 1 from iocc_olay o where o.sefer_id = r.ilk_sefer and o.tur = 'Yedek Yok'
                          and o.aciklama like r.ad_soyad || '%') then
            insert into iocc_olay (tur, sefer_id, aciklama)
            values ('Yedek Yok', r.ilk_sefer, r.ad_soyad || ' için uygun nöbetçi bulunamadı (' || r.seferler || ')');
        end if;
    end loop;
    return atanan;
end $$;
