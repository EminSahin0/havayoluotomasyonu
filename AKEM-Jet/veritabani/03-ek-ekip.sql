-- =====================================================================
-- FTL kuralları uygulanınca mevcut ekip havuzu 46 seferlik günlük tarifeye
-- yetmiyordu (ör. 18 kabin amiri, ATR'ye yetkili 3 kaptan). Bu betik ekip
-- havuzunu büyütür. Yeni personel 01.12.2026 işe giriş tarihiyle eklenir.
-- Tekrar çalıştırılırsa ikinci kez eklemez.
-- =====================================================================
do $$
declare
    adlar text[] := array['Arda','Beril','Cansu','Doruk','Ezgi','Furkan','Gökay','Hande','Ilgaz','Jale',
                          'Koray','Lale','Mert','Nehir','Oya','Poyraz','Rüya','Sarp','Tuana','Umut',
                          'Volkan','Yağmur','Zafer','Aslı','Bora','Ceyda','Efe','Feyza','Kuzey','Defne'];
    soyadlar text[] := array['Akın','Başaran','Coşkun','Durmaz','Ekinci','Gündoğdu','Işık','Karakaya',
                             'Metin','Oral','Pekcan','Sevim','Taşkın','Uysal','Vural','Yalçın','Zengin',
                             'Altun','Bilgin','Çakır'];
    plan record;
    i int;
    yeni int;
    sira int := 0;
begin
    if exists (select 1 from calisan where ise_giris_tarihi = '2026-12-01' and unvan in
               ('Kaptan Pilot', 'Birinci Subay', 'Kabin Amiri', 'Kabin Memuru')) then
        raise notice 'Ek ekip zaten eklenmiş.';
        return;
    end if;

    for plan in select * from (values
        ('Kaptan', 'A320neo,A321neo', 5), ('Kaptan', '737-800', 4), ('Kaptan', '42-600', 4),
        ('Birinci Subay', 'A320neo,A321neo', 5), ('Birinci Subay', '737-800', 4), ('Birinci Subay', '42-600', 2),
        ('Kabin Amiri', '', 16), ('Kabin Memuru', '', 30)) v(rutbe, modeller, adet)
    loop
        for i in 1 .. plan.adet loop
            sira := sira + 1;
            insert into calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, us_havalimani_id)
            values (adlar[1 + (sira * 7) % 30] || ' ' || soyadlar[1 + (sira * 3) % 20],
                    (select id from departman where kod = case when plan.rutbe in ('Kaptan', 'Birinci Subay') then 'UCUS' else 'KABIN' end),
                    case plan.rutbe when 'Kaptan' then 'Kaptan Pilot' else plan.rutbe end,
                    '2026-12-01', (select id from havalimani where kod = 'IST'))
            returning id into yeni;

            if plan.rutbe in ('Kaptan', 'Birinci Subay') then
                insert into pilot (calisan_id, rutbe, lisans_no, lisans_turu, saglik_rapor_bitis, son_egitim_tarihi, toplam_ucus_saati)
                values (yeni, plan.rutbe,
                        case plan.rutbe when 'Kaptan' then 'TR-ATPL-' else 'TR-CPL-' end || (3000 + sira),
                        case plan.rutbe when 'Kaptan' then 'ATPL' else 'CPL' end,
                        '2027-09-30', '2026-11-15', case plan.rutbe when 'Kaptan' then 7200 else 1900 end);
                insert into pilot_tip_yetkisi (pilot_id, model_id)
                select yeni, m.id from ucak_model m where m.ad = any (string_to_array(plan.modeller, ','));
            else
                insert into kabin_memuru (calisan_id, rutbe, sertifika_bitis, diller)
                values (yeni, plan.rutbe, '2027-11-30', case when sira % 3 = 0 then 'İngilizce, Almanca' else 'İngilizce' end);
            end if;
        end loop;
    end loop;
end $$;
