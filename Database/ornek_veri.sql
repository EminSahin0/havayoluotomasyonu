-- =============================================================
--  AKEM Jet - Örnek veri (schema.sql'den sonra çalıştırın)
--  Tüm tarihler bugüne (CURRENT_DATE) göre üretilir: betik ne zaman çalışırsa
--  "bugün" ve "bu ay" dolu görünür. Rastgele sayı kullanılmaz; aynı betik
--  her seferinde aynı veriyi üretir (id'lerden türetilen formüllerle).
--
--  İçerik: 11 departman, ~160 çalışan (46 pilot, 77 kabin), 7 uçak,
--  30 hatlık günlük program, ±1 ay sefer, ±7 günde ~50 bin bilet.
--  Ekip planı ve vardiyalar, ilgili modüller yazıldığında uygulama tarafından
--  oluşturulacak (kuralları C# tarafındaki servisler uygulayacağı için).
--
--  Giriş bilgileri — şifre: admin için admin123, diğer herkes için calisan123
--    admin (Genel Müdür), operasyon, emre (Operasyon), baspilot, kabinsef,
--    bakimsef, yusuf (teknisyen), satissef, ayse (Satış), havalimanisef,
--    mehmet, zeynep (Havalimanı), iksef, eski (ayrılmış, giremez),
--    ahmet.arslan ve elif.yurt (pilot), seda.ay ve pinar.gok (kabin)
-- =============================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ---------------- Havalimanları (id 1-8) ----------------
INSERT INTO havalimani (kod, ad, sehir, ulke) VALUES
('IST', 'İstanbul Havalimanı',            'İstanbul',  'Türkiye'),   -- 1 (ana üs)
('SAW', 'Sabiha Gökçen Havalimanı',       'İstanbul',  'Türkiye'),   -- 2
('ESB', 'Esenboğa Havalimanı',            'Ankara',    'Türkiye'),   -- 3
('ADB', 'Adnan Menderes Havalimanı',      'İzmir',     'Türkiye'),   -- 4
('AYT', 'Antalya Havalimanı',             'Antalya',   'Türkiye'),   -- 5
('TZX', 'Trabzon Havalimanı',             'Trabzon',   'Türkiye'),   -- 6
('BER', 'Berlin Brandenburg Havalimanı',  'Berlin',    'Almanya'),   -- 7
('AMS', 'Amsterdam Schiphol Havalimanı',  'Amsterdam', 'Hollanda');  -- 8

-- ---------------- Departmanlar (id 1-11) ----------------
INSERT INTO departman (kod, ad) VALUES
('YONETIM', 'Üst Yönetim'), ('OPERASYON', 'Uçuş Operasyonları'), ('UCUS', 'Uçuş Ekibi'),
('KABIN', 'Kabin Hizmetleri'), ('BAKIM', 'Teknik Bakım'), ('HAVALIMANI', 'Yer Hizmetleri ve Havalimanı'),
('SATIS', 'Satış ve Rezervasyon'), ('MUSTERI', 'Müşteri İlişkileri'), ('IK', 'İnsan Kaynakları'),
('FINANS', 'Finans'), ('EMNIYET', 'Emniyet');

-- ---------------- Çalışanlar: tanınan kişiler (id 1-26) ----------------
INSERT INTO calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, durum, us_havalimani_id) VALUES
('Kemal Aydın',   1, 'Genel Müdür',           CURRENT_DATE - INTERVAL '6 years',          'Aktif',   NULL), -- 1
('Serkan Yıldız', 2, 'Operasyon Şefi',        CURRENT_DATE - INTERVAL '5 years',          'Aktif',   NULL), -- 2
('Murat Koç',     3, 'Başpilot',              CURRENT_DATE - INTERVAL '8 years',          'Aktif',   1),    -- 3
('Derya Aksoy',   4, 'Kabin Şefi',            CURRENT_DATE - INTERVAL '7 years',          'Aktif',   1),    -- 4
('Hakan Çelik',   5, 'Bakım Şefi',            CURRENT_DATE - INTERVAL '4 years',          'Aktif',   NULL), -- 5
('Selin Kurt',    6, 'Havalimanı Şefi',       CURRENT_DATE - INTERVAL '3 years 2 months', 'Aktif',   NULL), -- 6
('Burak Öz',      7, 'Satış Şefi',            CURRENT_DATE - INTERVAL '2 years',          'Aktif',   NULL), -- 7
('Gamze Tunç',    9, 'İK Şefi',               CURRENT_DATE - INTERVAL '3 years 6 months', 'Aktif',   NULL), -- 8
('Ayşe Yılmaz',   7, 'Satış Temsilcisi',      CURRENT_DATE - INTERVAL '4 years',          'Aktif',   NULL), -- 9
('Mehmet Kaya',   6, 'Check-in Görevlisi',    CURRENT_DATE - INTERVAL '20 months',        'Aktif',   NULL), -- 10
('Zeynep Demir',  6, 'Check-in Görevlisi',    CURRENT_DATE - INTERVAL '3 months',         'Aktif',   NULL), -- 11
('Ali Pasif',     7, 'Satış Temsilcisi',      CURRENT_DATE - INTERVAL '2 years',          'Ayrildi', NULL), -- 12
('Emre Şahin',    2, 'Sefer Planlama Uzmanı', CURRENT_DATE - INTERVAL '15 months',        'Aktif',   NULL), -- 13
('Ahmet Arslan',  3, 'Kaptan Pilot',          CURRENT_DATE - INTERVAL '6 years',          'Aktif',   1),    -- 14
('Cem Doğan',     3, 'Kaptan Pilot',          CURRENT_DATE - INTERVAL '5 years',          'Aktif',   1),    -- 15
('Elif Yurt',     3, 'Birinci Subay',         CURRENT_DATE - INTERVAL '2 years',          'Aktif',   1),    -- 16
('Okan Ateş',     3, 'Birinci Subay',         CURRENT_DATE - INTERVAL '18 months',        'Aktif',   1),    -- 17
('Nazlı Er',      3, 'Birinci Subay',         CURRENT_DATE - INTERVAL '8 months',         'Aktif',   1),    -- 18
('Seda Ay',       4, 'Kabin Amiri',           CURRENT_DATE - INTERVAL '5 years',          'Aktif',   1),    -- 19
('Pınar Gök',     4, 'Kabin Memuru',          CURRENT_DATE - INTERVAL '3 years',          'Aktif',   1),    -- 20
('Tolga Uz',      4, 'Kabin Memuru',          CURRENT_DATE - INTERVAL '2 years',          'Aktif',   1),    -- 21
('İrem Bal',      4, 'Kabin Memuru',          CURRENT_DATE - INTERVAL '14 months',        'Aktif',   1),    -- 22
('Can Eren',      4, 'Kabin Memuru',          CURRENT_DATE - INTERVAL '10 months',        'Aktif',   1),    -- 23
('Ece Kaya',      4, 'Kabin Memuru',          CURRENT_DATE - INTERVAL '4 months',         'Aktif',   1),    -- 24
('Yusuf Tan',     5, 'Teknisyen',             CURRENT_DATE - INTERVAL '3 years',          'Aktif',   NULL), -- 25
('Merve Ok',      5, 'Uçak Bakım Mühendisi',  CURRENT_DATE - INTERVAL '1 year 4 months',  'Aktif',   NULL); -- 26

-- ---------------- Çalışanlar: üretilen kişiler ----------------
-- İsimler iki listeden formülle seçilir. Şema yeni kurulduğu için id'ler sıralıdır:
-- pilotlar 27-66 (g=1..40), kabin 67-136 (g=41..110), yer personeli 137-158 (g=111..132).
CREATE TEMP TABLE isim_ad (i INT, ad TEXT);
INSERT INTO isim_ad SELECT row_number() OVER (), a FROM unnest(ARRAY[
 'Ahmet','Mehmet','Mustafa','Ali','Hüseyin','Hasan','İbrahim','Murat','Ömer','Yusuf',
 'Emre','Burak','Can','Kerem','Onur','Serkan','Tolga','Barış','Deniz','Kaan',
 'Ayşe','Fatma','Zeynep','Elif','Emine','Merve','Esra','Büşra','Selin','Ebru',
 'Gizem','Derya','Pelin','Seda','Ceren','Gamze','İpek','Melis','Nur','Sibel']) a;
CREATE TEMP TABLE isim_soyad (i INT, soyad TEXT);
INSERT INTO isim_soyad SELECT row_number() OVER (), s FROM unnest(ARRAY[
 'Yılmaz','Kaya','Demir','Şahin','Çelik','Yıldız','Yıldırım','Öztürk','Aydın','Özdemir',
 'Arslan','Doğan','Kılıç','Aslan','Çetin','Kara','Koç','Kurt','Özkan','Şimşek',
 'Polat','Özer','Erdoğan','Güneş','Aksoy','Bulut','Tekin','Ünal','Korkmaz','Acar',
 'Uçar','Kaplan','Güler','Bozkurt','Sarı','Avcı','Toprak','Ateş','Keskin','Tunç']) s;

CREATE TEMP VIEW uretilen_isim AS
SELECT g, a.ad || ' ' || s.soyad AS ad_soyad
FROM generate_series(1, 132) g
JOIN isim_ad a ON a.i = (g * 7) % 40 + 1
JOIN isim_soyad s ON s.i = (g * 11 + (g / 40) * 7) % 40 + 1;

-- Pilotlar (g 1-40): çift g kaptan. Filo grubu: 1-18 Airbus, 19-34 Boeing, 35-40 ATR
INSERT INTO calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, durum, us_havalimani_id)
SELECT ad_soyad, 3, CASE WHEN g % 2 = 0 THEN 'Kaptan Pilot' ELSE 'Birinci Subay' END,
       CURRENT_DATE - (150 + (g * 97) % 3200), 'Aktif', 1
FROM uretilen_isim WHERE g BETWEEN 1 AND 40 ORDER BY g;

-- Kabin (g 41-110): ilk 16'sı kabin amiri
INSERT INTO calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, durum, us_havalimani_id)
SELECT ad_soyad, 4, CASE WHEN g <= 56 THEN 'Kabin Amiri' ELSE 'Kabin Memuru' END,
       CURRENT_DATE - (90 + (g * 83) % 2600), 'Aktif', 1
FROM uretilen_isim WHERE g BETWEEN 41 AND 110 ORDER BY g;

-- Yer personeli (g 111-132): 12 havalimanı, 4 satış, 6 bakım
INSERT INTO calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, durum)
SELECT ad_soyad,
       CASE WHEN g <= 122 THEN 6 WHEN g <= 126 THEN 7 ELSE 5 END,
       CASE WHEN g <= 116 THEN 'Check-in Görevlisi' WHEN g <= 122 THEN 'Kapı Görevlisi'
            WHEN g <= 126 THEN 'Çağrı Merkezi Temsilcisi' ELSE 'Uçak Bakım Teknisyeni' END,
       CURRENT_DATE - (60 + (g * 71) % 2400), 'Aktif'
FROM uretilen_isim WHERE g BETWEEN 111 AND 132 ORDER BY g;

-- ---------------- Departman şefleri ----------------
UPDATE departman d SET sef_id = v.sef FROM (VALUES
 ('YONETIM', 1), ('OPERASYON', 2), ('UCUS', 3), ('KABIN', 4), ('BAKIM', 5),
 ('HAVALIMANI', 6), ('SATIS', 7), ('IK', 8)) AS v(kod, sef) WHERE d.kod = v.kod;

-- ---------------- Giriş hesapları ----------------
INSERT INTO kullanici (calisan_id, kullanici_adi, sifre_hash)
SELECT c, k, crypt(CASE WHEN k = 'admin' THEN 'admin123' ELSE 'calisan123' END, gen_salt('bf', 8))
FROM (VALUES (1,'admin'), (2,'operasyon'), (3,'baspilot'), (4,'kabinsef'), (5,'bakimsef'),
             (6,'havalimanisef'), (7,'satissef'), (8,'iksef'), (9,'ayse'), (10,'mehmet'),
             (11,'zeynep'), (12,'eski'), (13,'emre'), (14,'ahmet.arslan'), (16,'elif.yurt'),
             (19,'seda.ay'), (20,'pinar.gok'), (25,'yusuf')) AS h(c, k);

-- ---------------- Filo ----------------
INSERT INTO ucak_marka (ad) VALUES ('Airbus'), ('Boeing'), ('ATR');

INSERT INTO ucak_model (marka_id, ad, business_koltuk, ekonomi_koltuk, menzil_km, min_kabin_memuru) VALUES
(1, 'A320neo', 12, 168, 6300, 4),   -- 1
(1, 'A321neo', 12, 204, 7400, 5),   -- 2
(2, '737-800', 12, 174, 5400, 4),   -- 3
(3, '42-600',   0,  48, 1300, 1);   -- 4

-- son_acheck_saati: A-check her 750 uçuş saatinde. TC-AKB'nin bakımına 30 saat kaldı (uyarı).
INSERT INTO ucak (kuyruk_no, model_id, uretim_yili, toplam_ucus_saati, son_acheck_saati, son_bakim_tarihi, durum) VALUES
('TC-AKA', 1, 2019, 14200, 13650, CURRENT_DATE - 40,  'Aktif'),     -- 1
('TC-AKB', 3, 2015, 32100, 31380, CURRENT_DATE - 75,  'Aktif'),     -- 2
('TC-AKC', 2, 2022,  6100,  5600, CURRENT_DATE - 20,  'Aktif'),     -- 3
('TC-AKD', 4, 2018, 15400, 15100, CURRENT_DATE - 110, 'Aktif'),     -- 4
('TC-AKE', 3, 2012, 41800, 41060, CURRENT_DATE - 2,   'Bakimda'),   -- 5
('TC-AKF', 1, 2021,  9800,  9500, CURRENT_DATE - 15,  'Aktif'),     -- 6
('TC-AKG', 3, 2017, 26500, 25900, CURRENT_DATE - 60,  'Aktif');     -- 7

INSERT INTO bakim_kaydi (ucak_id, tur, baslangic, bitis, teknisyen_id, aciklama) VALUES
(5, 'Ariza',     CURRENT_DATE - 2,   NULL,                25, 'Sol motor yağ basıncı uyarısı'),
(1, 'Periyodik', CURRENT_DATE - 42,  CURRENT_DATE - 40,   26, 'A-check'),
(3, 'Ariza',     CURRENT_DATE - 21,  CURRENT_DATE - 20,   25, 'Kabin basınçlandırma valfi değişimi'),
(6, 'Periyodik', CURRENT_DATE - 16,  CURRENT_DATE - 15,   26, 'A-check'),
(2, 'Periyodik', CURRENT_DATE - 77,  CURRENT_DATE - 75,   26, 'A-check');

-- ---------------- Pilotlar ----------------
INSERT INTO pilot (calisan_id, rutbe, lisans_no, lisans_turu, saglik_rapor_bitis, son_egitim_tarihi, toplam_ucus_saati) VALUES
(3,  'Kaptan',        'TR-ATPL-1001', 'ATPL', CURRENT_DATE + 200, CURRENT_DATE - 60,  12500),
(14, 'Kaptan',        'TR-ATPL-1002', 'ATPL', CURRENT_DATE + 150, CURRENT_DATE - 100,  9800),
(15, 'Kaptan',        'TR-ATPL-1003', 'ATPL', CURRENT_DATE - 10,  CURRENT_DATE - 200, 11000),  -- raporu bitmiş
(16, 'Birinci Subay', 'TR-CPL-2001',  'CPL',  CURRENT_DATE + 300, CURRENT_DATE - 30,   2100),
(17, 'Birinci Subay', 'TR-CPL-2002',  'CPL',  CURRENT_DATE + 20,  CURRENT_DATE - 90,   1800),  -- bitmek üzere
(18, 'Birinci Subay', 'TR-ATPL-2003', 'ATPL', CURRENT_DATE + 250, CURRENT_DATE - 40,   3400);

INSERT INTO pilot (calisan_id, rutbe, lisans_no, lisans_turu, saglik_rapor_bitis, son_egitim_tarihi, toplam_ucus_saati)
SELECT 26 + g,
       CASE WHEN g % 2 = 0 THEN 'Kaptan' ELSE 'Birinci Subay' END,
       CASE WHEN g % 2 = 0 THEN 'TR-ATPL-' || (1100 + g) ELSE 'TR-CPL-' || (2100 + g) END,
       CASE WHEN g % 2 = 0 OR g % 4 = 3 THEN 'ATPL' ELSE 'CPL' END,
       CURRENT_DATE + CASE WHEN g = 7 THEN 12 ELSE 45 + (g * 53) % 320 END,
       CURRENT_DATE - (10 + (g * 29) % 150),
       CASE WHEN g % 2 = 0 THEN 6000 + (g * 373) % 9000 ELSE 1200 + (g * 211) % 3000 END
FROM generate_series(1, 40) g;

-- Tip yetkileri: A320 ve A321 aynı tip yetkisi ailesidir
INSERT INTO pilot_tip_yetkisi (pilot_id, model_id) VALUES
(3, 1), (3, 2), (3, 3), (14, 1), (14, 2), (15, 3), (16, 1), (16, 2), (17, 3), (17, 4), (18, 4), (18, 1), (18, 2);
INSERT INTO pilot_tip_yetkisi (pilot_id, model_id)
SELECT 26 + g, m FROM generate_series(1, 40) g CROSS JOIN LATERAL (
    SELECT unnest(CASE WHEN g <= 18 THEN ARRAY[1, 2] WHEN g <= 34 THEN ARRAY[3] ELSE ARRAY[4] END) AS m) t;

-- ---------------- Kabin ekibi ----------------
INSERT INTO kabin_memuru (calisan_id, rutbe, sertifika_bitis, diller) VALUES
(4,  'Kabin Amiri',  CURRENT_DATE + 300, 'İngilizce, Almanca'),
(19, 'Kabin Amiri',  CURRENT_DATE + 180, 'İngilizce'),
(20, 'Kabin Memuru', CURRENT_DATE + 220, 'İngilizce, Arapça'),
(21, 'Kabin Memuru', CURRENT_DATE - 5,   'İngilizce'),            -- sertifikası bitmiş
(22, 'Kabin Memuru', CURRENT_DATE + 120, 'İngilizce, Rusça'),
(23, 'Kabin Memuru', CURRENT_DATE + 25,  'İngilizce'),            -- bitmek üzere
(24, 'Kabin Memuru', CURRENT_DATE + 400, 'İngilizce, Fransızca');

INSERT INTO kabin_memuru (calisan_id, rutbe, sertifika_bitis, diller)
SELECT 26 + g, CASE WHEN g <= 56 THEN 'Kabin Amiri' ELSE 'Kabin Memuru' END,
       CURRENT_DATE + CASE WHEN g = 60 THEN 8 ELSE 30 + (g * 41) % 400 END,
       (ARRAY['İngilizce', 'İngilizce, Almanca', 'İngilizce, Arapça', 'İngilizce, Rusça']) [g % 4 + 1]
FROM generate_series(41, 110) g;

-- ---------------- İzinler ----------------
INSERT INTO izin (calisan_id, tur, baslangic, bitis, durum, aciklama, onaylayan_id) VALUES
(18, 'Yillik',  CURRENT_DATE - 2,  CURRENT_DATE + 4,  'Onaylandi', 'Aile ziyareti', 3),
(24, 'Rapor',   CURRENT_DATE - 1,  CURRENT_DATE + 2,  'Onaylandi', 'Grip', 4),
(16, 'Yillik',  CURRENT_DATE + 12, CURRENT_DATE + 16, 'Bekliyor',  'Tatil', NULL),
(20, 'Mazeret', CURRENT_DATE + 6,  CURRENT_DATE + 6,  'Bekliyor',  'Taşınma', NULL),
(10, 'Yillik',  CURRENT_DATE + 8,  CURRENT_DATE + 10, 'Bekliyor',  'Düğün', NULL),
(9,  'Yillik',  CURRENT_DATE - 20, CURRENT_DATE - 16, 'Onaylandi', '', 7);

-- Uçuş ekibinden bazılarına bu ay içinde onaylı yıllık izin (çizelgede İ olarak görünür)
INSERT INTO izin (calisan_id, tur, baslangic, bitis, durum, aciklama, onaylayan_id)
SELECT 26 + g, 'Yillik', CURRENT_DATE + ((g * 7) % 30) - 15, CURRENT_DATE + ((g * 7) % 30) - 11,
       'Onaylandi', 'Planlı izin', CASE WHEN g <= 40 THEN 3 ELSE 4 END
FROM generate_series(1, 110) g WHERE g % 9 = 0;

-- ---------------- Uçuş programı ----------------
-- Her hat bir uçağın günlük rotasyonudur; ekip uçağı takip eder.
INSERT INTO sefer_programi (sefer_no, kalkis_id, varis_id, model_id, tercih_ucak_id, kalkis_saati, sure_dakika,
                            gunler, gecerlilik_bas, gecerlilik_bit, fiyat, business_fiyat)
SELECT v.no, v.k, v.v, v.m, v.u, v.saat::time, v.sure, '1234567', CURRENT_DATE - 60, CURRENT_DATE + 120, v.f, v.bf
FROM (VALUES
 -- TC-AKA (A320neo): Ankara mekiği
 ('AK101', 1, 3, 1, 1, '07:00',  70, 1450, 3600), ('AK102', 3, 1, 1, 1, '08:50',  70, 1450, 3600),
 ('AK103', 1, 3, 1, 1, '11:00',  70, 1450, 3600), ('AK104', 3, 1, 1, 1, '12:50',  70, 1450, 3600),
 ('AK105', 1, 3, 1, 1, '17:00',  70, 1550, 3800), ('AK106', 3, 1, 1, 1, '19:00',  70, 1550, 3800),
 -- TC-AKB (737-800): İzmir
 ('AK201', 1, 4, 3, 2, '07:30',  65, 1300, 3200), ('AK202', 4, 1, 3, 2, '09:20',  65, 1300, 3200),
 ('AK203', 1, 4, 3, 2, '13:00',  65, 1250, 3100), ('AK204', 4, 1, 3, 2, '14:50',  65, 1250, 3100),
 ('AK205', 1, 4, 3, 2, '19:30',  65, 1400, 3400), ('AK206', 4, 1, 3, 2, '21:20',  65, 1400, 3400),
 -- TC-AKC (A321neo): Antalya
 ('AK301', 1, 5, 2, 3, '08:00',  75, 1750, 4300), ('AK302', 5, 1, 2, 3, '10:05',  75, 1750, 4300),
 ('AK303', 1, 5, 2, 3, '15:00',  75, 1800, 4400), ('AK304', 5, 1, 2, 3, '17:05',  75, 1800, 4400),
 -- TC-AKD (ATR 42-600): Trabzon (business yok)
 ('AK401', 1, 6, 4, 4, '08:15',  95, 1600, 1600), ('AK402', 6, 1, 4, 4, '10:40', 100, 1600, 1600),
 ('AK403', 1, 6, 4, 4, '15:00',  95, 1650, 1650), ('AK404', 6, 1, 4, 4, '17:25', 100, 1650, 1650),
 -- TC-AKF (A320neo): Antalya ve İzmir
 ('AK501', 1, 5, 1, 6, '06:30',  75, 1700, 4200), ('AK502', 5, 1, 1, 6, '08:35',  75, 1700, 4200),
 ('AK503', 1, 4, 1, 6, '12:00',  65, 1300, 3200), ('AK504', 4, 1, 1, 6, '13:50',  65, 1300, 3200),
 ('AK505', 1, 5, 1, 6, '18:00',  75, 1750, 4300), ('AK506', 5, 1, 1, 6, '20:05',  75, 1750, 4300),
 -- TC-AKG (737-800): Avrupa
 ('AK701', 1, 7, 3, 7, '09:00', 180, 3900, 9500), ('AK702', 7, 1, 3, 7, '13:00', 175, 3900, 9500),
 ('AK703', 1, 8, 3, 7, '17:00', 215, 4200, 10500), ('AK704', 8, 1, 3, 7, '21:35', 205, 4200, 10500)
) AS v(no, k, v, m, u, saat, sure, f, bf);

-- ---------------- Seferler: programdan, bugün -35 ile +30 gün arası ----------------
INSERT INTO sefer (sefer_no, program_id, kalkis_id, varis_id, ucak_id, kalkis_zamani, sure_dakika, kapi, fiyat, business_fiyat)
SELECT p.sefer_no, p.id, p.kalkis_id, p.varis_id, p.tercih_ucak_id, d::date + p.kalkis_saati, p.sure_dakika,
       CASE WHEN p.kalkis_id = 1 THEN 'A' ELSE 'B' END || ((p.id * 3) % 18 + 1), p.fiyat, p.business_fiyat
FROM sefer_programi p
CROSS JOIN generate_series(CURRENT_DATE - 35, CURRENT_DATE + 30, INTERVAL '1 day') d
WHERE position(extract(isodow FROM d)::text IN p.gunler) > 0
ORDER BY d, p.kalkis_saati;

-- Rötarlar: id'den türetilen, yaklaşık %70'i zamanında (IATA rötar kodlarıyla)
UPDATE sefer SET
    gecikme_dakika = CASE (id * 37) % 20
        WHEN 14 THEN 22 + id % 15 WHEN 15 THEN 18 + id % 10 WHEN 16 THEN 38 + id % 20
        WHEN 17 THEN 27 WHEN 18 THEN 19 WHEN 19 THEN 47 ELSE (id * 7) % 9 END,
    rotar_kodu = CASE (id * 37) % 20
        WHEN 14 THEN '93' WHEN 15 THEN '93' WHEN 16 THEN '41' WHEN 17 THEN '89' WHEN 18 THEN '15' WHEN 19 THEN '71' END,
    rotar_aciklama = CASE (id * 37) % 20
        WHEN 14 THEN 'Önceki uçuştan geç gelen uçak' WHEN 15 THEN 'Önceki uçuştan geç gelen uçak'
        WHEN 16 THEN 'Teknik arıza' WHEN 17 THEN 'Kalkış meydanı kısıtlaması'
        WHEN 18 THEN 'Boarding: geç gelen yolcu' WHEN 19 THEN 'Kalkış meydanında hava muhalefeti' ELSE '' END
WHERE kalkis_zamani < LOCALTIMESTAMP + INTERVAL '6 hours';

-- Birkaç geçmiş sefer iptal
UPDATE sefer SET durum = 'Iptal', gecikme_dakika = 0, rotar_kodu = NULL, rotar_aciklama = 'Hava muhalefeti nedeniyle iptal'
WHERE id % 173 = 0 AND kalkis_zamani < LOCALTIMESTAMP;

-- Geçmiş seferler indi, uçuştakiler kalktı
UPDATE sefer SET durum = 'Indi',
    gercek_kalkis = kalkis_zamani + gecikme_dakika * INTERVAL '1 minute',
    gercek_inis = kalkis_zamani + (gecikme_dakika + sure_dakika + (id * 13) % 11 - 5) * INTERVAL '1 minute'
WHERE durum = 'Planlandi'
  AND kalkis_zamani + (gecikme_dakika + sure_dakika) * INTERVAL '1 minute' < LOCALTIMESTAMP;

UPDATE sefer SET durum = 'Kalkti', gercek_kalkis = kalkis_zamani + gecikme_dakika * INTERVAL '1 minute'
WHERE durum = 'Planlandi' AND kalkis_zamani + gecikme_dakika * INTERVAL '1 minute' < LOCALTIMESTAMP;

-- ---------------- Yolcular ----------------
INSERT INTO yolcu (tc, ad_soyad, telefon, kara_liste) VALUES
('12345678901', 'Ahmet Şahin',       '05321112233', FALSE),   -- 1
('23456789012', 'Elif Arslan',       '05332223344', FALSE),   -- 2
('34567890123', 'Can Öztürk',        '05443334455', FALSE),   -- 3
('45678901234', 'Kara Liste Örneği', '05554445566', TRUE);    -- 4

-- 6000 kişilik yolcu havuzu (id 5-6004)
INSERT INTO yolcu (tc, ad_soyad, telefon)
SELECT (60000000000 + g)::text, a.ad || ' ' || s.soyad, '05' || lpad(((g * 7919) % 1000000000)::text, 9, '0')
FROM generate_series(1, 6000) g
JOIN isim_ad a ON a.i = (g * 13) % 40 + 1
JOIN isim_soyad s ON s.i = (g * 17 + g / 40) % 40 + 1
ORDER BY g;

-- ---------------- Demo biletleri (AKEM1-3, yarınki AK101) ----------------
INSERT INTO bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki, koltuk_no, check_in_yapildi)
SELECT s.id, 1, 'Ekonomi', 'Eco', round(s.fiyat * 1.25, 2), 20, '3A', TRUE
FROM sefer s WHERE s.sefer_no = 'AK101' AND s.kalkis_zamani::date = CURRENT_DATE + 1;
INSERT INTO bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki)
SELECT s.id, 2, 'Business', 'Business', s.business_fiyat, 30
FROM sefer s WHERE s.sefer_no = 'AK101' AND s.kalkis_zamani::date = CURRENT_DATE + 1;
INSERT INTO bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki)
SELECT s.id, 3, 'Ekonomi', 'Basic', s.fiyat, 0
FROM sefer s WHERE s.sefer_no = 'AK101' AND s.kalkis_zamani::date = CURRENT_DATE + 1;

-- ---------------- Toplu biletler (son 14 gün ve önümüzdeki 7 gün) ----------------
-- Doluluk oranı her sefer için %45-%94 arası; yarınki AK401 (ATR) tamamen dolu (demo).
-- Paket dağılımı: %40 Basic, %40 Eco, %20 Flex.
INSERT INTO bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki, satis_zamani)
SELECT s.id, 5 + (s.id * 131 + k) % 6000, 'Ekonomi', pk.paket,
       round(s.fiyat * CASE pk.paket WHEN 'Basic' THEN 1 WHEN 'Eco' THEN 1.25 ELSE 1.6 END, 2),
       CASE pk.paket WHEN 'Basic' THEN 0 WHEN 'Eco' THEN 20 ELSE 25 END,
       LEAST(LOCALTIMESTAMP, s.kalkis_zamani - (1 + k % 30) * INTERVAL '1 day')
FROM sefer s
JOIN ucak u ON u.id = s.ucak_id
JOIN ucak_model m ON m.id = u.model_id
CROSS JOIN LATERAL generate_series(1 + CASE WHEN s.sefer_no = 'AK101' AND s.kalkis_zamani::date = CURRENT_DATE + 1 THEN 2 ELSE 0 END,
    CASE WHEN s.sefer_no = 'AK401' AND s.kalkis_zamani::date = CURRENT_DATE + 1 THEN m.ekonomi_koltuk
         ELSE floor(m.ekonomi_koltuk * (0.45 + (s.id * 37 % 50) / 100.0))::int END) k
CROSS JOIN LATERAL (SELECT CASE WHEN k % 10 < 4 THEN 'Basic' WHEN k % 10 < 8 THEN 'Eco' ELSE 'Flex' END AS paket) pk
WHERE s.kalkis_zamani::date BETWEEN CURRENT_DATE - 14 AND CURRENT_DATE + 7
  AND s.durum <> 'Iptal';

INSERT INTO bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki, satis_zamani)
SELECT s.id, 5 + (s.id * 131 + 1000 + k) % 6000, 'Business', 'Business', s.business_fiyat, 30,
       LEAST(LOCALTIMESTAMP, s.kalkis_zamani - (2 + k % 20) * INTERVAL '1 day')
FROM sefer s
JOIN ucak u ON u.id = s.ucak_id
JOIN ucak_model m ON m.id = u.model_id
CROSS JOIN LATERAL generate_series(1, floor(m.business_koltuk * (0.35 + (s.id * 29 % 55) / 100.0))::int
    - CASE WHEN s.sefer_no = 'AK101' AND s.kalkis_zamani::date = CURRENT_DATE + 1 THEN 1 ELSE 0 END) k
WHERE s.kalkis_zamani::date BETWEEN CURRENT_DATE - 14 AND CURRENT_DATE + 7
  AND s.durum <> 'Iptal' AND m.business_koltuk > 0;

-- Gelecek seferlerin bazı biletleri iptal edilmiş (pakete göre iade)
UPDATE bilet b SET durum = 'Iptal', iptal_zamani = b.satis_zamani + INTERVAL '1 day',
    iade_tutari = round(b.fiyat * CASE b.paket WHEN 'Basic' THEN 0 WHEN 'Eco' THEN 0.5 ELSE 0.9 END, 2)
FROM sefer s WHERE s.id = b.sefer_id AND b.id % 53 = 0 AND b.id > 3 AND s.kalkis_zamani > LOCALTIMESTAMP
  AND NOT (s.sefer_no = 'AK401' AND s.kalkis_zamani::date = CURRENT_DATE + 1);   -- demo için dolu kalsın

-- Kalkmış seferlerde herkes check-in yapmış; %4'ü uçağa gelmemiş (no-show).
-- Önümüzdeki 24 saatteki seferlerde yolcuların üçte biri check-in yapmış.
UPDATE bilet b SET check_in_yapildi = TRUE, bindi = (b.id % 25 <> 0 AND s.durum IN ('Kalkti', 'Indi'))
FROM sefer s
WHERE s.id = b.sefer_id AND b.durum = 'Aktif' AND b.id > 3
  AND (s.durum IN ('Kalkti', 'Indi')
       OR (s.kalkis_zamani < LOCALTIMESTAMP + INTERVAL '24 hours' AND b.id % 3 = 0
           AND NOT (s.sefer_no = 'AK101' AND s.kalkis_zamani::date = CURRENT_DATE + 1)));

-- Check-in yapanlara koltuk: business sıraları önde, ekonomi arkada
UPDATE bilet b SET koltuk_no = x.koltuk
FROM (
    SELECT b2.id,
           CASE WHEN b2.sinif = 'Business'
                THEN ((rn - 1) / 6 + 1)::text
                ELSE (m.business_koltuk / 6 + (rn - 1) / 6 + 1)::text END
           || substr('ABCDEF', ((rn - 1) % 6)::int + 1, 1) AS koltuk
    FROM (SELECT b3.*, row_number() OVER (PARTITION BY b3.sefer_id, b3.sinif ORDER BY b3.id) AS rn
          FROM bilet b3 WHERE b3.check_in_yapildi AND b3.durum = 'Aktif' AND b3.id > 3) b2
    JOIN sefer s ON s.id = b2.sefer_id
    JOIN ucak u ON u.id = s.ucak_id
    JOIN ucak_model m ON m.id = u.model_id
) x WHERE x.id = b.id;

-- Check-in'de verilen bagajlar (Basic hariç); hakkı aşan kg için 150 ₺/kg
INSERT INTO bagaj (bilet_id, agirlik, ucret, durum)
SELECT b.id, 12 + b.id % 14, GREATEST(0, 12 + b.id % 14 - b.bagaj_hakki) * 150,
       CASE WHEN s.durum = 'Indi' THEN 'Teslim' WHEN s.durum = 'Kalkti' THEN 'Yuklendi' ELSE 'Alindi' END
FROM bilet b JOIN sefer s ON s.id = b.sefer_id
WHERE b.check_in_yapildi AND b.paket <> 'Basic' AND b.id > 3 AND b.id % 4 <> 0;

DROP VIEW uretilen_isim;
DROP TABLE isim_ad, isim_soyad;
