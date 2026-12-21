-- 16) A320 ailesi için ek pilotlar
-- Neden: 2 Ocak'tan sonra A320neo / A321neo birinci subaylarının hepsi "28 günde 100 uçuş saati"
-- FTL sınırına dayanıyordu; Paris, Londra ve Gaziantep seferlerine ekip atanamıyordu.
-- Çözüm: A320neo + A321neo tip yetkili 2 kaptan, 4 birinci subay (gerçekte de A320 ailesi tek tip yetkisidir).
-- Tekrar çalıştırılabilir: lisans no zaten varsa eklemez. Görev ataması 08-veri-yenile.sql / Otomatik Planla ile yapılır.
do $$
declare
    p record;
    yeni int;
begin
    for p in select * from (values
        ('Onur Yalçın', 'Kaptan',        'Kaptan Pilot',  'TR-ATPL-2101', 'ATPL', 9800.0),
        ('Cem Aksu',    'Kaptan',        'Kaptan Pilot',  'TR-ATPL-2102', 'ATPL', 8600.0),
        ('Ece Karaca',  'Birinci Subay', 'Birinci Subay', 'TR-CPL-3101',  'CPL',  2100.0),
        ('Bora Tekin',  'Birinci Subay', 'Birinci Subay', 'TR-CPL-3102',  'CPL',  1750.0),
        ('Deniz Ünal',  'Birinci Subay', 'Birinci Subay', 'TR-CPL-3103',  'CPL',  2400.0),
        ('Kaan Erdem',  'Birinci Subay', 'Birinci Subay', 'TR-CPL-3104',  'CPL',  1600.0)
    ) v(ad, rutbe, unvan, lisans, tur, saat)
    where not exists (select 1 from pilot x where x.lisans_no = v.lisans)
    loop
        insert into calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, us_havalimani_id)
        values (p.ad, (select id from departman where kod = 'UCUS'), p.unvan, date '2024-03-01',
                (select id from havalimani where kod = 'IST'))
        returning id into yeni;
        insert into pilot (calisan_id, rutbe, lisans_no, lisans_turu, saglik_rapor_bitis, son_egitim_tarihi, toplam_ucus_saati)
        values (yeni, p.rutbe, p.lisans, p.tur, date '2027-09-30', date '2026-11-15', p.saat);
        insert into pilot_tip_yetkisi (pilot_id, model_id)
        select yeni, id from ucak_model where ad in ('A320neo', 'A321neo');
    end loop;
end $$;
