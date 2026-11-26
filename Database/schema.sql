-- =============================================================
--  AKEM Jet Havayolu Otomasyonu - Veritabanı şeması
--  Çalıştırma: pgAdmin'de "havayolu" veritabanını seç, Query Tool aç,
--  bu dosyayı çalıştır. Sonra ornek_veri.sql dosyasını çalıştır.
--  Dosya tabloları silip yeniden kurar, tekrar tekrar çalıştırılabilir.
--
--  Bölümler:
--    1) Organizasyon : departman, calisan, kullanici, izin, vardiya
--    2) Filo         : ucak_marka, ucak_model, ucak, bakim_kaydi
--    3) Ekip         : pilot, pilot_tip_yetkisi, kabin_memuru, sefer_ekibi
--    4) Uçuş         : havalimani, sefer_programi, sefer
--    5) Satış / DCS  : yolcu, bilet, bagaj
--    6) Müşteri      : sikayet, sadakat (gelecek çalışma, tablolar hazır)
-- =============================================================

DROP TABLE IF EXISTS sadakat, sikayet, bagaj, bilet, yolcu, sefer_ekibi, sefer, sefer_programi,
    bakim_kaydi, kabin_memuru, pilot_tip_yetkisi, pilot, ucak, ucak_model, ucak_marka,
    vardiya, izin, kullanici, calisan, departman, havalimani CASCADE;
DROP SEQUENCE IF EXISTS pnr_sira, bagaj_etiket_sira;

-- Havalimanları önce kurulur: çalışanın üssü ve seferler buna bağlıdır.
CREATE TABLE havalimani (
    id     SERIAL PRIMARY KEY,
    kod    CHAR(3)      NOT NULL UNIQUE,   -- IATA kodu: IST, ESB, BER...
    ad     VARCHAR(100) NOT NULL,
    sehir  VARCHAR(50)  NOT NULL,
    ulke   VARCHAR(50)  NOT NULL DEFAULT 'Türkiye'
);

-- =============================================================
-- 1) ORGANİZASYON
-- =============================================================

-- "kod" program içinde yetki kontrolü için kullanılır (ör. 'SATIS').
-- sef_id: departmanın şefi (çalışan tablosu henüz yok, bağlantı aşağıda eklenir).
CREATE TABLE departman (
    id      SERIAL PRIMARY KEY,
    kod     VARCHAR(12)  NOT NULL UNIQUE,
    ad      VARCHAR(60)  NOT NULL,
    sef_id  INT
);

-- Şirketteki herkes (pilot, hostes, teknisyen...). Çalışan silinmez; ayrılınca 'Ayrildi' olur.
-- Rozet saklanmaz; ise_giris_tarihi'nden hesaplanır.
-- us_havalimani_id: uçuş ekibinin üssü; görev günü buradan başlar.
CREATE TABLE calisan (
    id                SERIAL PRIMARY KEY,
    ad_soyad          VARCHAR(100) NOT NULL,
    departman_id      INT          NOT NULL REFERENCES departman(id),
    unvan             VARCHAR(60)  NOT NULL,
    ise_giris_tarihi  DATE         NOT NULL,
    durum             VARCHAR(8)   NOT NULL DEFAULT 'Aktif'
                      CHECK (durum IN ('Aktif', 'Izinli', 'Raporlu', 'Ayrildi')),
    us_havalimani_id  INT          REFERENCES havalimani(id)
);

ALTER TABLE departman
    ADD CONSTRAINT fk_departman_sef FOREIGN KEY (sef_id) REFERENCES calisan(id);

-- Giriş hesabı. Rol saklanmaz: departmandan ve şeflikten hesaplanır.
CREATE TABLE kullanici (
    id             SERIAL PRIMARY KEY,
    calisan_id     INT          NOT NULL UNIQUE REFERENCES calisan(id),
    kullanici_adi  VARCHAR(30)  NOT NULL UNIQUE,
    sifre_hash     VARCHAR(100) NOT NULL,     -- BCrypt hash'i
    aktif          BOOLEAN      NOT NULL DEFAULT TRUE
);

-- İzin ve rapor kayıtları. Onaylanan izin günlerinde kişiye uçuş veya vardiya yazılmaz.
-- Yıllık izin hakkı kıdemden hesaplanır (İş Kanunu md. 53), saklanmaz.
CREATE TABLE izin (
    id             SERIAL PRIMARY KEY,
    calisan_id     INT          NOT NULL REFERENCES calisan(id),
    tur            VARCHAR(8)   NOT NULL CHECK (tur IN ('Yillik', 'Rapor', 'Mazeret', 'Egitim')),
    baslangic      DATE         NOT NULL,
    bitis          DATE         NOT NULL,
    durum          VARCHAR(10)  NOT NULL DEFAULT 'Bekliyor'
                   CHECK (durum IN ('Bekliyor', 'Onaylandi', 'Reddedildi')),
    aciklama       VARCHAR(200) NOT NULL DEFAULT '',
    talep_zamani   TIMESTAMP    NOT NULL DEFAULT now(),
    onaylayan_id   INT          REFERENCES calisan(id),
    CHECK (bitis >= baslangic)
);
CREATE INDEX ix_izin_calisan ON izin (calisan_id, baslangic);

-- Yer personeli vardiyası: kişi başına günde en fazla bir vardiya.
-- Sabah 05-13, Akşam 13-21, Gece 21-05 (saatler programda tanımlıdır).
CREATE TABLE vardiya (
    id          SERIAL PRIMARY KEY,
    calisan_id  INT         NOT NULL REFERENCES calisan(id),
    tarih       DATE        NOT NULL,
    tur         VARCHAR(5)  NOT NULL CHECK (tur IN ('Sabah', 'Aksam', 'Gece')),
    gorev_yeri  VARCHAR(40) NOT NULL DEFAULT '',
    UNIQUE (calisan_id, tarih)
);

-- =============================================================
-- 2) FİLO VE BAKIM
-- =============================================================

CREATE TABLE ucak_marka (
    id  SERIAL PRIMARY KEY,
    ad  VARCHAR(40) NOT NULL UNIQUE
);

-- Model; kapasiteyi, minimum kabin ekibini ve pilot tip yetkisini belirler.
-- Koltuk düzeni 6'lı (A-F); business sıraları önde.
CREATE TABLE ucak_model (
    id                SERIAL PRIMARY KEY,
    marka_id          INT         NOT NULL REFERENCES ucak_marka(id),
    ad                VARCHAR(40) NOT NULL,
    business_koltuk   INT         NOT NULL CHECK (business_koltuk >= 0 AND business_koltuk % 6 = 0),
    ekonomi_koltuk    INT         NOT NULL CHECK (ekonomi_koltuk  >  0 AND ekonomi_koltuk  % 6 = 0),
    toplam_koltuk     INT GENERATED ALWAYS AS (business_koltuk + ekonomi_koltuk) STORED,
    menzil_km         INT         NOT NULL CHECK (menzil_km > 0),
    min_kabin_memuru  INT         NOT NULL CHECK (min_kabin_memuru >= 1),   -- kabin amiri dahil toplam
    UNIQUE (marka_id, ad)
);

-- Bakımda veya hizmet dışı uçak sefere atanamaz.
-- son_acheck_saati: son periyodik bakımda (A-check) uçağın toplam uçuş saati.
CREATE TABLE ucak (
    id                 SERIAL PRIMARY KEY,
    kuyruk_no          VARCHAR(10)  NOT NULL UNIQUE,
    model_id           INT          NOT NULL REFERENCES ucak_model(id),
    uretim_yili        INT          NOT NULL CHECK (uretim_yili BETWEEN 1970 AND 2100),
    toplam_ucus_saati  NUMERIC(9,1) NOT NULL DEFAULT 0 CHECK (toplam_ucus_saati >= 0),
    son_acheck_saati   NUMERIC(9,1) NOT NULL DEFAULT 0,
    son_bakim_tarihi   DATE,
    durum              VARCHAR(10)  NOT NULL DEFAULT 'Aktif'
                       CHECK (durum IN ('Aktif', 'Bakimda', 'HizmetDisi'))
);

-- Bakım kaydı açıkken (bitis NULL) uçak 'Bakimda' olur.
CREATE TABLE bakim_kaydi (
    id            SERIAL PRIMARY KEY,
    ucak_id       INT          NOT NULL REFERENCES ucak(id),
    tur           VARCHAR(9)   NOT NULL CHECK (tur IN ('Periyodik', 'Ariza')),
    baslangic     DATE         NOT NULL,
    bitis         DATE,
    teknisyen_id  INT          NOT NULL REFERENCES calisan(id),
    aciklama      VARCHAR(300) NOT NULL DEFAULT '',
    CHECK (bitis IS NULL OR bitis >= baslangic)
);
-- Bir uçağın aynı anda tek açık bakım kaydı olabilir
CREATE UNIQUE INDEX ux_bakim_acik ON bakim_kaydi (ucak_id) WHERE bitis IS NULL;

-- =============================================================
-- 3) UÇUŞ VE KABİN EKİBİ
-- =============================================================

CREATE TABLE pilot (
    calisan_id          INT          PRIMARY KEY REFERENCES calisan(id),
    rutbe               VARCHAR(14)  NOT NULL CHECK (rutbe IN ('Kaptan', 'Birinci Subay')),
    lisans_no           VARCHAR(20)  NOT NULL UNIQUE,
    lisans_turu         VARCHAR(4)   NOT NULL CHECK (lisans_turu IN ('ATPL', 'CPL')),
    saglik_rapor_bitis  DATE         NOT NULL,
    son_egitim_tarihi   DATE         NOT NULL,
    toplam_ucus_saati   NUMERIC(8,1) NOT NULL DEFAULT 0 CHECK (toplam_ucus_saati >= 0)
);

CREATE TABLE pilot_tip_yetkisi (
    pilot_id  INT NOT NULL REFERENCES pilot(calisan_id) ON DELETE CASCADE,
    model_id  INT NOT NULL REFERENCES ucak_model(id),
    PRIMARY KEY (pilot_id, model_id)
);

CREATE TABLE kabin_memuru (
    calisan_id       INT          PRIMARY KEY REFERENCES calisan(id),
    rutbe            VARCHAR(12)  NOT NULL CHECK (rutbe IN ('Kabin Amiri', 'Kabin Memuru')),
    sertifika_bitis  DATE         NOT NULL,
    diller           VARCHAR(100) NOT NULL DEFAULT ''
);

-- =============================================================
-- 4) UÇUŞ PROGRAMI VE SEFERLER
-- =============================================================

-- Tekrarlayan sezon programı: "AK101 her gün 07:00 IST→ESB".
-- gunler: haftanın uçulan günleri, 1=Pazartesi ... 7=Pazar (ör. '1234567', '12345').
-- Seferler bu programdan seçilen tarih aralığı için üretilir.
CREATE TABLE sefer_programi (
    id                SERIAL PRIMARY KEY,
    sefer_no          VARCHAR(10)   NOT NULL UNIQUE,
    kalkis_id         INT           NOT NULL REFERENCES havalimani(id),
    varis_id          INT           NOT NULL REFERENCES havalimani(id),
    model_id          INT           NOT NULL REFERENCES ucak_model(id),
    tercih_ucak_id    INT           REFERENCES ucak(id),
    kalkis_saati      TIME          NOT NULL,
    sure_dakika       INT           NOT NULL CHECK (sure_dakika > 0),
    gunler            VARCHAR(7)    NOT NULL CHECK (gunler ~ '^[1-7]{1,7}$'),
    gecerlilik_bas    DATE          NOT NULL,
    gecerlilik_bit    DATE          NOT NULL,
    fiyat             NUMERIC(10,2) NOT NULL CHECK (fiyat > 0),
    business_fiyat    NUMERIC(10,2) NOT NULL,
    aktif             BOOLEAN       NOT NULL DEFAULT TRUE,
    CHECK (kalkis_id <> varis_id),
    CHECK (gecerlilik_bit >= gecerlilik_bas),
    CHECK (business_fiyat >= fiyat)
);

-- Sefer = bir uçuşun belirli bir tarihteki hali. Sefer numarası tarih başına tekildir.
-- Durum akışı: Planlandi → Boarding → Kalkti → Indi (veya Iptal).
-- gecikme_dakika: duyurulan rötar (tahmini kalkış = planlanan + gecikme).
-- rotar_kodu: IATA rötar kodu (93 = önceki uçuştan kaynaklı rötar gibi).
CREATE TABLE sefer (
    id              SERIAL PRIMARY KEY,
    sefer_no        VARCHAR(10)   NOT NULL,
    program_id      INT           REFERENCES sefer_programi(id),
    kalkis_id       INT           NOT NULL REFERENCES havalimani(id),
    varis_id        INT           NOT NULL REFERENCES havalimani(id),
    ucak_id         INT           NOT NULL REFERENCES ucak(id),
    kalkis_zamani   TIMESTAMP     NOT NULL,
    sure_dakika     INT           NOT NULL DEFAULT 90 CHECK (sure_dakika > 0),
    kapi            VARCHAR(5)    NOT NULL,
    fiyat           NUMERIC(10,2) NOT NULL CHECK (fiyat > 0),
    business_fiyat  NUMERIC(10,2) NOT NULL,
    durum           VARCHAR(10)   NOT NULL DEFAULT 'Planlandi'
                    CHECK (durum IN ('Planlandi', 'Boarding', 'Kalkti', 'Indi', 'Iptal')),
    gecikme_dakika  INT           NOT NULL DEFAULT 0 CHECK (gecikme_dakika >= 0),
    rotar_kodu      VARCHAR(2),
    rotar_aciklama  VARCHAR(100)  NOT NULL DEFAULT '',
    gercek_kalkis   TIMESTAMP,
    gercek_inis     TIMESTAMP,
    CHECK (kalkis_id <> varis_id),
    CHECK (business_fiyat >= fiyat)
);
-- AK101 her gün uçar: numara + tarih tekil
CREATE UNIQUE INDEX ux_sefer_no_tarih ON sefer (sefer_no, (kalkis_zamani::date));
CREATE INDEX ix_sefer_kalkis ON sefer (kalkis_zamani);
CREATE INDEX ix_sefer_ucak ON sefer (ucak_id, kalkis_zamani);

-- Seferde görevli ekip: 1 kaptan, 1 birinci subay, 1 kabin amiri ve
-- modelin istediği sayıda kabin memuru. Kurallar (FTL vb.) serviste kontrol edilir.
CREATE TABLE sefer_ekibi (
    sefer_id    INT         NOT NULL REFERENCES sefer(id),
    calisan_id  INT         NOT NULL REFERENCES calisan(id),
    gorev       VARCHAR(14) NOT NULL
                CHECK (gorev IN ('Kaptan', 'Birinci Subay', 'Kabin Amiri', 'Kabin Memuru')),
    PRIMARY KEY (sefer_id, calisan_id)
);
CREATE INDEX ix_sefer_ekibi_calisan ON sefer_ekibi (calisan_id);

-- =============================================================
-- 5) SATIŞ VE KALKIŞ KONTROL (DCS)
-- =============================================================

CREATE TABLE yolcu (
    id          SERIAL PRIMARY KEY,
    tc          CHAR(11)     NOT NULL UNIQUE CHECK (tc ~ '^[1-9][0-9]{10}$'),
    ad_soyad    VARCHAR(100) NOT NULL,
    telefon     VARCHAR(15)  NOT NULL,
    kara_liste  BOOLEAN      NOT NULL DEFAULT FALSE
);

CREATE SEQUENCE pnr_sira START 1;

-- PNR bilete aittir. Koltuk satışta boştur, check-in'de dolar.
-- paket: Basic / Eco / Flex (ekonomi) veya Business. Fiyat, bagaj hakkı ve iade oranı paketten gelir.
-- fiyat: satış anındaki fiyat. İptalde iade_tutari pakete göre hesaplanır; bilet silinmez.
CREATE TABLE bilet (
    id                SERIAL PRIMARY KEY,
    pnr               VARCHAR(12)   NOT NULL UNIQUE DEFAULT ('AKEM' || nextval('pnr_sira')),
    sefer_id          INT           NOT NULL REFERENCES sefer(id),
    yolcu_id          INT           NOT NULL REFERENCES yolcu(id),
    sinif             VARCHAR(8)    NOT NULL DEFAULT 'Ekonomi' CHECK (sinif IN ('Ekonomi', 'Business')),
    paket             VARCHAR(8)    NOT NULL DEFAULT 'Eco' CHECK (paket IN ('Basic', 'Eco', 'Flex', 'Business')),
    fiyat             NUMERIC(10,2) NOT NULL CHECK (fiyat > 0),
    bagaj_hakki       INT           NOT NULL DEFAULT 20,
    koltuk_no         VARCHAR(4),
    kabin_bagaji      VARCHAR(10)   NOT NULL DEFAULT '8 kg',
    durum             VARCHAR(5)    NOT NULL DEFAULT 'Aktif' CHECK (durum IN ('Aktif', 'Iptal')),
    iade_tutari       NUMERIC(10,2) NOT NULL DEFAULT 0,
    check_in_yapildi  BOOLEAN       NOT NULL DEFAULT FALSE,
    bindi             BOOLEAN       NOT NULL DEFAULT FALSE,
    satis_zamani      TIMESTAMP     NOT NULL DEFAULT now(),
    iptal_zamani      TIMESTAMP,
    CHECK ((paket = 'Business') = (sinif = 'Business'))
);
CREATE INDEX ix_bilet_sefer ON bilet (sefer_id);

-- Aynı seferde aynı koltuk iki aktif bilete verilemez (iptal edilenin koltuğu yeniden satılabilir).
CREATE UNIQUE INDEX ux_bilet_koltuk ON bilet (sefer_id, koltuk_no)
    WHERE durum = 'Aktif' AND koltuk_no IS NOT NULL;

-- Bir yolcunun aynı seferde iki aktif bileti olamaz.
CREATE UNIQUE INDEX ux_bilet_yolcu_sefer ON bilet (sefer_id, yolcu_id)
    WHERE durum = 'Aktif';

-- Check-in'de verilen bagaj. Hakkı aşan her kg için fazla bagaj ücreti alınır.
CREATE SEQUENCE bagaj_etiket_sira START 100001;
CREATE TABLE bagaj (
    id         SERIAL PRIMARY KEY,
    bilet_id   INT           NOT NULL UNIQUE REFERENCES bilet(id),
    etiket_no  VARCHAR(12)   NOT NULL UNIQUE DEFAULT ('AK' || nextval('bagaj_etiket_sira')),
    agirlik    NUMERIC(4,1)  NOT NULL CHECK (agirlik > 0),
    ucret      NUMERIC(10,2) NOT NULL DEFAULT 0,
    durum      VARCHAR(8)    NOT NULL DEFAULT 'Alindi'
               CHECK (durum IN ('Alindi', 'Yuklendi', 'Teslim', 'Kayip'))
);

-- =============================================================
-- 6) MÜŞTERİ (gelecek çalışma: tablolar hazır, ekranı yok)
-- =============================================================

CREATE TABLE sikayet (
    id        SERIAL PRIMARY KEY,
    yolcu_id  INT          NOT NULL REFERENCES yolcu(id),
    konu      VARCHAR(300) NOT NULL,
    durum     VARCHAR(11)  NOT NULL DEFAULT 'Acik' CHECK (durum IN ('Acik', 'Inceleniyor', 'Kapandi')),
    tarih     TIMESTAMP    NOT NULL DEFAULT now()
);

CREATE TABLE sadakat (
    yolcu_id  INT         PRIMARY KEY REFERENCES yolcu(id),
    mil       INT         NOT NULL DEFAULT 0 CHECK (mil >= 0),
    seviye    VARCHAR(8)  NOT NULL DEFAULT 'Classic' CHECK (seviye IN ('Classic', 'Elite', 'Plus'))
);
