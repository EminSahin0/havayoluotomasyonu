-- =====================================================================
-- Veritabanı açıklamaları (COMMENT ON): her tablo, sütun, görünüm ve önemli fonksiyon
-- için kısa Türkçe açıklama. Veritabanının içine kaydedilir.
--
-- Nasıl görülür?
--   pgAdmin : tabloya / sütuna sağ tık > Properties > General sekmesinde "Comment"
--             ya da tabloyu seçince sağdaki "SQL" sekmesinde COMMENT ON satırları
--   psql    : \dt+          (tabloların açıklamaları)
--             \d+ bilet     (bilet tablosunun sütun açıklamaları)
--             \df+ coz      (fonksiyon açıklaması)
--   SQL     : select * from tablo_aciklamalari;   (aşağıdaki görünüm: hepsi tek listede)
-- =====================================================================

do $$ begin
    execute format('comment on database %I is %L', current_database(),
        'AKEM Jet havayolu otomasyonu. 32 tablo, 6 modül. Açıklamaları görmek için: select * from tablo_aciklamalari; '
        'Yolcu TC/telefon şifrelidir: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; select coz(tc), coz(telefon) from yolcu;');
end $$;

-- ---------------------------------------------------------------- Organizasyon ve personel
comment on table departman is 'Şirket birimleri (Yönetim, Uçuş, Kabin, Bakım, Satış ...) ve şefleri';
comment on column departman.id is 'Birincil anahtar';
comment on column departman.kod is 'Kısa kod (ör. YONETIM, BAKIM); tekil';
comment on column departman.ad is 'Departmanın adı';
comment on column departman.sef_id is 'Departman şefi → calisan.id';

comment on table calisan is 'Bütün personel (pilot, kabin, teknisyen, yer ve ofis çalışanları)';
comment on column calisan.id is 'Birincil anahtar';
comment on column calisan.ad_soyad is 'Ad soyad';
comment on column calisan.departman_id is 'Çalıştığı departman → departman.id';
comment on column calisan.unvan is 'Unvan (Kaptan, Teknisyen, Check-in Görevlisi ...)';
comment on column calisan.ise_giris_tarihi is 'İşe başlama tarihi';
comment on column calisan.durum is 'Aktif / Izinli / Raporlu / Ayrildi';
comment on column calisan.us_havalimani_id is 'Personelin üssü → havalimani.id';

comment on table kullanici is 'Programa giriş hesapları; her hesap bir çalışana aittir (bire-bir)';
comment on column kullanici.id is 'Birincil anahtar';
comment on column kullanici.calisan_id is 'Hesabın sahibi → calisan.id (tekil: bir çalışanın tek hesabı olur)';
comment on column kullanici.kullanici_adi is 'Giriş adı; tekil';
comment on column kullanici.sifre_hash is 'Şifrenin BCrypt özeti; şifrenin kendisi saklanmaz, geri çözülemez';
comment on column kullanici.aktif is 'Hesap açık mı';

comment on table izin is 'İzin talepleri; onaylanınca uçucunun görevleri izin_onayla() ile devredilir';
comment on column izin.id is 'Birincil anahtar';
comment on column izin.calisan_id is 'İzni isteyen → calisan.id';
comment on column izin.tur is 'Yillik / Rapor / Mazeret / Egitim';
comment on column izin.baslangic is 'İznin ilk günü';
comment on column izin.bitis is 'İznin son günü (başlangıçtan önce olamaz)';
comment on column izin.durum is 'Bekliyor / Onaylandi / Reddedildi';
comment on column izin.aciklama is 'Çalışanın notu';
comment on column izin.talep_zamani is 'Talebin girildiği an';
comment on column izin.onaylayan_id is 'Onaylayan / reddeden şef → calisan.id';

comment on table vardiya is 'Yer personelinin vardiyaları; vardiya_kural tetikleyicisi dinlenme kuralını denetler';
comment on column vardiya.id is 'Birincil anahtar';
comment on column vardiya.calisan_id is 'Vardiyadaki çalışan → calisan.id';
comment on column vardiya.tarih is 'Vardiya günü';
comment on column vardiya.tur is 'Sabah / Aksam / Gece';
comment on column vardiya.gorev_yeri is 'Görev yeri (check-in bankosu, kapı, hangar ...)';

-- ---------------------------------------------------------------- Uçuş ekibi
comment on table pilot is 'Pilot bilgileri; calisan tablosunun alt tipi (anahtar = calisan_id)';
comment on column pilot.calisan_id is 'Birincil anahtar ve → calisan.id';
comment on column pilot.rutbe is 'Kaptan / Birinci Subay';
comment on column pilot.lisans_no is 'Pilot lisans numarası; tekil';
comment on column pilot.lisans_turu is 'ATPL (havayolu) / CPL (ticari)';
comment on column pilot.saglik_rapor_bitis is 'Sağlık raporunun bitişi; geçmişse görev verilmez';
comment on column pilot.son_egitim_tarihi is 'Son simülatör / tazeleme eğitimi';
comment on column pilot.toplam_ucus_saati is 'Kariyer boyunca toplam uçuş saati';

comment on table kabin_memuru is 'Kabin ekibi bilgileri; calisan tablosunun alt tipi';
comment on column kabin_memuru.calisan_id is 'Birincil anahtar ve → calisan.id';
comment on column kabin_memuru.rutbe is 'Kabin Amiri / Kabin Memuru';
comment on column kabin_memuru.sertifika_bitis is 'Kabin sertifikasının bitişi';
comment on column kabin_memuru.diller is 'Konuştuğu yabancı diller';

comment on table pilot_tip_yetkisi is 'Pilotun uçabildiği uçak modelleri (çoka-çok bağlantı tablosu)';
comment on column pilot_tip_yetkisi.pilot_id is 'Pilot → pilot.calisan_id';
comment on column pilot_tip_yetkisi.model_id is 'Yetkili olduğu model → ucak_model.id';

comment on table sefer_ekibi is 'Hangi seferde kim, hangi görevle (çoka-çok); sefer_ekibi_ftl tetikleyicisi FTL ihlalini reddeder';
comment on column sefer_ekibi.sefer_id is 'Sefer → sefer.id';
comment on column sefer_ekibi.calisan_id is 'Ekip üyesi → calisan.id';
comment on column sefer_ekibi.gorev is 'Kaptan / Birinci Subay / Kabin Amiri / Kabin Memuru';

comment on table standby is 'Nöbetçi (yedek) ekip; standby_planla() oluşturur, standby_devreye_al() göreve çağırır';
comment on column standby.id is 'Birincil anahtar';
comment on column standby.calisan_id is 'Nöbetçi → calisan.id';
comment on column standby.tarih is 'Nöbet günü';
comment on column standby.yer is 'Havalimani (hemen hazır) / Ev';
comment on column standby.baslangic is 'Nöbetin başladığı saat';
comment on column standby.bitis is 'Nöbetin bittiği saat';
comment on column standby.durum is 'Bekliyor / Gorevlendirildi';
comment on column standby.sefer_id is 'Göreve çağrıldığı sefer → sefer.id';

comment on table ekip_checkin is '"Göreve hazırım" bildirimleri; yapılmazsa IOCC alarm verir ve nöbetçi atar';
comment on column ekip_checkin.calisan_id is 'Bildirimi yapan → calisan.id (gün ile birlikte anahtar)';
comment on column ekip_checkin.gun is 'Görev günü (kişi başına günde bir bildirim)';
comment on column ekip_checkin.zaman is 'Bildirim anı';
comment on column ekip_checkin.kaynak is 'Mobil (ekip portalı) / IOCC (elle)';

comment on table otel is 'İstanbul dışında gece kalan ekibin oteli; her havalimanında bir otel';
comment on column otel.havalimani_id is 'Birincil anahtar ve → havalimani.id';
comment on column otel.ad is 'Otel adı';
comment on column otel.adres is 'Adres';
comment on column otel.telefon is 'Otelin telefonu (kişisel veri değil, şifresiz)';

-- ---------------------------------------------------------------- Uçuş planı ve operasyon
comment on table havalimani is 'Havalimanları';
comment on column havalimani.id is 'Birincil anahtar';
comment on column havalimani.kod is 'IATA kodu (IST, ESB ...); tekil';
comment on column havalimani.ad is 'Havalimanı adı';
comment on column havalimani.sehir is 'Şehir';
comment on column havalimani.ulke is 'Ülke; Türkiye dışı ise dış hat sayılır';

comment on table kapi is 'Havalimanı kapıları; kapi_ata() seferlere kapı dağıtır';
comment on column kapi.havalimani_id is '→ havalimani.id (kod ile birlikte anahtar)';
comment on column kapi.kod is 'Kapı kodu (A1, B4 ...)';
comment on column kapi.dis_hat is 'Dış hat (pasaport kontrollü) kapısı mı';

comment on table sefer_programi is 'Haftalık tarife: her gün tekrarlanan uçuş; gerçek seferler buradan üretilir';
comment on column sefer_programi.id is 'Birincil anahtar';
comment on column sefer_programi.sefer_no is 'Sefer numarası (AK101); tekil';
comment on column sefer_programi.kalkis_id is 'Kalkış havalimanı → havalimani.id';
comment on column sefer_programi.varis_id is 'Varış havalimanı → havalimani.id';
comment on column sefer_programi.model_id is 'Bu hatta kullanılacak model → ucak_model.id';
comment on column sefer_programi.tercih_ucak_id is 'Tercih edilen uçak → ucak.id (boş olabilir)';
comment on column sefer_programi.kalkis_saati is 'Kalkış saati';
comment on column sefer_programi.sure_dakika is 'Uçuş süresi (dk)';
comment on column sefer_programi.gunler is 'Uçulan günler: 1=Pzt ... 7=Paz (1234567 = her gün)';
comment on column sefer_programi.gecerlilik_bas is 'Tarifenin başladığı tarih';
comment on column sefer_programi.gecerlilik_bit is 'Tarifenin bittiği tarih';
comment on column sefer_programi.fiyat is 'Ekonomi taban fiyatı (TL); sezon çarpanıyla sefere yansır';
comment on column sefer_programi.business_fiyat is 'Business taban fiyatı (TL)';
comment on column sefer_programi.aktif is 'Tarife kullanımda mı';

comment on table sefer is 'Tek tek uçuşlar: tarih/saat, uçak, kapı, fiyat, durum ve rötar';
comment on column sefer.id is 'Birincil anahtar';
comment on column sefer.sefer_no is 'Sefer numarası (AK101)';
comment on column sefer.program_id is 'Üretildiği tarife → sefer_programi.id';
comment on column sefer.kalkis_id is 'Kalkış havalimanı → havalimani.id';
comment on column sefer.varis_id is 'Varış havalimanı → havalimani.id (kalkışla aynı olamaz)';
comment on column sefer.ucak_id is 'Uçağı → ucak.id';
comment on column sefer.kalkis_zamani is 'Planlanan kalkış (rötarsız)';
comment on column sefer.sure_dakika is 'Uçuş süresi (dk)';
comment on column sefer.kapi is 'Kalkış kapısı';
comment on column sefer.fiyat is 'Ekonomi bilet fiyatı (TL)';
comment on column sefer.business_fiyat is 'Business bilet fiyatı (TL), ekonomiden düşük olamaz';
comment on column sefer.durum is 'Planlandi / Boarding / Kalkti / Indi / Iptal';
comment on column sefer.gecikme_dakika is 'Rötar (dk); gerçek kalkış = kalkis_zamani + gecikme_dakika';
comment on column sefer.rotar_kodu is 'Rötar nedeni kodu';
comment on column sefer.rotar_aciklama is 'Rötar nedeni ("Zincirleme rötar" = önceki seferden geçti)';
comment on column sefer.gercek_kalkis is 'Gerçekleşen kalkış anı';
comment on column sefer.gercek_inis is 'Gerçekleşen iniş anı';
comment on column sefer.varis_kapi is 'Varış kapısı';

comment on table iocc_olay is 'IOCC operasyon günlüğü: rötar, uçak değişimi, ekip takası, yedek atama';
comment on column iocc_olay.id is 'Birincil anahtar';
comment on column iocc_olay.zaman is 'Olay anı';
comment on column iocc_olay.tur is 'Rotar / Ucak Degisimi / Ekip Takasi / Yedek Atandi / Yedek Yok ...';
comment on column iocc_olay.sefer_id is 'İlgili sefer → sefer.id';
comment on column iocc_olay.aciklama is 'Ne olduğu';

comment on table rotar_maliyet is 'Rötar maliyet parametreleri; rotar_etkisi() okur';
comment on column rotar_maliyet.kalem is 'Otel / Ikram / Tazminat Ic Hat / Tazminat Dis Hat / Asgari Aktarma Suresi';
comment on column rotar_maliyet.tutar is 'Tutar (TL) ya da süre (dk)';
comment on column rotar_maliyet.aciklama is 'Kalemin açıklaması';

-- ---------------------------------------------------------------- Bilet ve yolcu
comment on table yolcu is 'Yolcular. TC ve telefon AES-256 ile şifreli; okumak için: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; select coz(tc), coz(telefon) from yolcu;';
comment on column yolcu.id is 'Birincil anahtar';
comment on column yolcu.tc is 'ŞİFRELİ T.C. kimlik no (bytea). Çözmek: önce set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; sonra coz(tc). Aramak: where tc = tc_sifrele(''12345678901''). Tekil.';
comment on column yolcu.ad_soyad is 'Ad soyad';
comment on column yolcu.telefon is 'ŞİFRELİ telefon (bytea). Çözmek: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; select coz(telefon) from yolcu;';
comment on column yolcu.kara_liste is 'Kara listede mi (bilet kesilmez, check-in ve biniş yapılamaz)';

comment on table bilet is 'Biletler: yolcuyu sefere bağlar (yolcu–sefer çoka-çok ilişkisinin ara tablosu)';
comment on column bilet.id is 'Birincil anahtar';
comment on column bilet.pnr is 'Rezervasyon kodu (AKEM82470); tekil';
comment on column bilet.sefer_id is 'Sefer → sefer.id';
comment on column bilet.yolcu_id is 'Yolcu → yolcu.id (aynı yolcu aynı sefere iki aktif bilet alamaz)';
comment on column bilet.sinif is 'Ekonomi / Business';
comment on column bilet.paket is 'Basic / Eco / Flex / Business';
comment on column bilet.fiyat is 'Ödenen fiyat (TL)';
comment on column bilet.bagaj_hakki is 'Bagaj hakkı (kg)';
comment on column bilet.koltuk_no is 'Koltuk (check-in ile verilir; bir koltuğa tek yolcu)';
comment on column bilet.kabin_bagaji is 'Kabin bagajı';
comment on column bilet.durum is 'Aktif / Iptal';
comment on column bilet.iade_tutari is 'İptalde iade edilen tutar';
comment on column bilet.check_in_yapildi is 'Check-in yapıldı mı';
comment on column bilet.bindi is 'Uçağa bindi mi (boarding)';
comment on column bilet.satis_zamani is 'Satış anı';
comment on column bilet.iptal_zamani is 'İptal anı';
comment on column bilet.satin_alan is 'Müşteri hesabıyla alındıysa kullanıcı adı; satış ofisinden ise boş';

comment on table bagaj is 'Bagaj kayıtları (bilet başına bir kayıt)';
comment on column bagaj.id is 'Birincil anahtar';
comment on column bagaj.bilet_id is '→ bilet.id; tekil (bire-bir)';
comment on column bagaj.etiket_no is 'Bagaj etiketi; tekil';
comment on column bagaj.agirlik is 'Ağırlık (kg)';
comment on column bagaj.ucret is 'Fazla bagaj ücreti (TL)';
comment on column bagaj.durum is 'Alindi / Yuklendi / Teslim / Kayip';

comment on table yolcu_talebi is 'Özel yolcu talepleri; kalkışa 24 saatten az kaldığında IOCC alarm verir';
comment on column yolcu_talebi.id is 'Birincil anahtar';
comment on column yolcu_talebi.bilet_id is '→ bilet.id';
comment on column yolcu_talebi.tur is 'Tekerlekli sandalye / Özel yemek / Refakatsiz çocuk / Evcil hayvan ...';
comment on column yolcu_talebi.aciklama is 'Ayrıntı';
comment on column yolcu_talebi.durum is 'Bekliyor / Karsilandi / Reddedildi';
comment on column yolcu_talebi.olusturma is 'Talebin girildiği an';
comment on column yolcu_talebi.olusturan is 'Talebi giren kullanıcı';

-- ---------------------------------------------------------------- Filo ve bakım
comment on table ucak_marka is 'Uçak üreticileri (Airbus, Boeing)';
comment on column ucak_marka.id is 'Birincil anahtar';
comment on column ucak_marka.ad is 'Marka adı; tekil';

comment on table ucak_model is 'Uçak modelleri: koltuk düzeni, menzil, asgari kabin ekibi';
comment on column ucak_model.id is 'Birincil anahtar';
comment on column ucak_model.marka_id is '→ ucak_marka.id';
comment on column ucak_model.ad is 'Model adı (A320neo, 737-800 ...)';
comment on column ucak_model.business_koltuk is 'Business koltuk sayısı (6''nın katı)';
comment on column ucak_model.ekonomi_koltuk is 'Ekonomi koltuk sayısı (6''nın katı)';
comment on column ucak_model.toplam_koltuk is 'Toplam koltuk';
comment on column ucak_model.menzil_km is 'Menzil (km)';
comment on column ucak_model.min_kabin_memuru is 'Uçması için gereken en az kabin görevlisi';

comment on table ucak is 'Filodaki uçaklar ve bakım sayaçları';
comment on column ucak.id is 'Birincil anahtar';
comment on column ucak.kuyruk_no is 'Tescil / kuyruk no (TC-AKA); tekil';
comment on column ucak.model_id is '→ ucak_model.id';
comment on column ucak.uretim_yili is 'Üretim yılı';
comment on column ucak.toplam_ucus_saati is 'Toplam uçuş saati';
comment on column ucak.son_acheck_saati is 'Son A-check yapıldığındaki uçuş saati (her 750 saatte bir)';
comment on column ucak.son_bakim_tarihi is 'Son bakım tarihi';
comment on column ucak.durum is 'Aktif / Bakimda / HizmetDisi';
comment on column ucak.son_ccheck_saati is 'Son C-check yapıldığındaki uçuş saati (her 7500 saatte bir)';

comment on table bakim_kaydi is 'Bakım kayıtları; bakim_atama: lisanssız teknisyen atanamaz, bakim_kapatma: yetkisiz kapatılamaz';
comment on column bakim_kaydi.id is 'Birincil anahtar';
comment on column bakim_kaydi.ucak_id is '→ ucak.id';
comment on column bakim_kaydi.tur is 'Periyodik (A/C-check) / Ariza';
comment on column bakim_kaydi.baslangic is 'Başlangıç tarihi';
comment on column bakim_kaydi.bitis is 'Bitiş tarihi; boşsa bakım sürüyor';
comment on column bakim_kaydi.teknisyen_id is 'Atanan teknisyen → calisan.id';
comment on column bakim_kaydi.aciklama is 'Yapılacak iş';
comment on column bakim_kaydi.kategori is 'B1 (mekanik) / B2 (elektrik-aviyonik) lisans gereği';
comment on column bakim_kaydi.kapatan_id is 'Bakımı kapatan teknisyen → calisan.id';

comment on table ariza_kaydi is 'Arıza bildirimleri; uçuşa engel açık arıza varken uçak kalkamaz';
comment on column ariza_kaydi.id is 'Birincil anahtar';
comment on column ariza_kaydi.ucak_id is '→ ucak.id';
comment on column ariza_kaydi.sefer_id is 'Arızanın görüldüğü sefer → sefer.id';
comment on column ariza_kaydi.bildiren_id is 'Bildiren (pilot / teknisyen) → calisan.id';
comment on column ariza_kaydi.bildirim_zamani is 'Bildirim anı';
comment on column ariza_kaydi.bolum is 'Kabin / Kokpit / Motor / Govde / Elektrik';
comment on column ariza_kaydi.kategori is 'B1 / B2: kapatacak teknisyenin lisansı';
comment on column ariza_kaydi.aciklama is 'Arızanın tarifi';
comment on column ariza_kaydi.ucusa_engel is 'Uçuşa engel mi (MEL dışı)';
comment on column ariza_kaydi.durum is 'Acik / Kapandi (kapandıysa kapatan dolu olmalı)';
comment on column ariza_kaydi.kapatan_id is 'Kapatan teknisyen → calisan.id';
comment on column ariza_kaydi.kapanis_zamani is 'Kapanış anı';
comment on column ariza_kaydi.yapilan_islem is 'Yapılan onarım';

comment on table teknisyen_yetkisi is 'Teknisyen lisansları: hangi modelde B1 / B2 çalışabilir';
comment on column teknisyen_yetkisi.calisan_id is 'Teknisyen → calisan.id';
comment on column teknisyen_yetkisi.model_id is 'Model → ucak_model.id';
comment on column teknisyen_yetkisi.kategori is 'B1 (mekanik) / B2 (elektrik-aviyonik)';
comment on column teknisyen_yetkisi.lisans_no is 'Lisans numarası';
comment on column teknisyen_yetkisi.gecerlilik is 'Lisansın geçerlilik bitişi';

comment on table bakim_araligi is 'Zorunlu bakım aralıkları (parametre)';
comment on column bakim_araligi.tur is 'A-check / C-check';
comment on column bakim_araligi.aralik_saat is 'Kaç uçuş saatinde bir yapılır (750 / 7500)';

-- ---------------------------------------------------------------- Gelir yönetimi
comment on table sezon_tarifesi is 'Sezonlar: tarih aralığında fiyat ve talep çarpanı';
comment on column sezon_tarifesi.id is 'Birincil anahtar';
comment on column sezon_tarifesi.ad is 'Sezon adı';
comment on column sezon_tarifesi.baslangic is 'Başlangıç tarihi';
comment on column sezon_tarifesi.bitis is 'Bitiş tarihi';
comment on column sezon_tarifesi.carpan is 'Fiyat çarpanı (0,5 – 3)';
comment on column sezon_tarifesi.talep_carpani is 'Talep tahmini çarpanı';

comment on table hat_talebi is 'Hattın günlük baz talebi (tarifedeki uçuş başına bir kayıt)';
comment on column hat_talebi.program_id is 'Birincil anahtar ve → sefer_programi.id';
comment on column hat_talebi.gunluk_talep is 'Günde beklenen yolcu';
comment on column hat_talebi.guncelleme is 'Son güncelleme';

comment on table gelir_onay is 'Gelir birimi istekleri; admin onaylayınca gelir_karar() uygular';
comment on column gelir_onay.id is 'Birincil anahtar';
comment on column gelir_onay.tur is 'Fiyat / Ucak / Talep / Sezon / SezonSil / Tarife';
comment on column gelir_onay.hedef_id is 'Değişecek kayıt (sefer_programi.id ya da sezon_tarifesi.id)';
comment on column gelir_onay.konu is 'Ne değişiyor';
comment on column gelir_onay.eski is 'Şimdiki değer';
comment on column gelir_onay.yeni is 'İstenen değer';
comment on column gelir_onay.veri is 'Onaylanınca uygulanacak değerler (JSON)';
comment on column gelir_onay.isteyen_id is 'İsteyen → calisan.id';
comment on column gelir_onay.istek_zamani is 'İstek anı';
comment on column gelir_onay.durum is 'Bekliyor / Onaylandi / Reddedildi';
comment on column gelir_onay.karar_veren_id is 'Karar veren admin → calisan.id';
comment on column gelir_onay.karar_zamani is 'Karar anı';

-- ---------------------------------------------------------------- Görünümler
comment on view ftl_durumu is 'Her ekip üyesinin günlük görev süresi, dinlenmesi, 7/28/365 gün toplamları ve FTL ihlali';
comment on view ekip_gorev_gunu is 'Ekibin görev günleri: rapor saati, check-in, otel ve transfer';
comment on view iocc_alarm is 'IOCC alarmları: check-in yok, eksik ekip, FTL, bakım, kapı çakışması, rötar, özel talep';
comment on view kapi_ihtiyaci is 'Seferlerin kapı kullanım aralıkları';
comment on view kapi_cakismasi is 'Aynı kapıya aynı anda düşen seferler';
comment on view bakim_durumu is 'Uçak başına A/C-check için kalan saat ve uçuşa engel arıza';

-- ---------------------------------------------------------------- Önemli fonksiyonlar
comment on function sifrele(text) is 'Metni AES-256 ile şifreler (anahtar: set akem.anahtar = ...)';
comment on function coz(bytea) is 'Şifreyi çözer. Önce: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; sonra select coz(tc) from yolcu;';
comment on function tc_sifrele(text) is 'TC''nin 11 hane olduğunu denetler ve şifreler; arama: where tc = tc_sifrele(''...'')';
comment on function akem_anahtar() is 'Oturumdaki akem.anahtar ayarından AES anahtarı üretir; yoksa hata verir';
comment on function rotar_kaydet(int, int, text) is 'Rötarı kaydeder, aynı uçağın sonraki seferlerine zincirler, kapıları yeniden atar';
comment on function rotar_zinciri(int, int) is 'Rötar kaydedilmeden zincirleme gecikecek seferleri hesaplar';
comment on function rotar_etkisi(int, int) is 'Bir seferin rötarında aktarmalı yolcular: kaçıran, alternatif uçuş, maliyet';
comment on function rotar_zincir_etkisi(int, int) is 'Zincirdeki bütün gecikmeli seferlerin aktarmalı yolcuları';
comment on function ftl_kontrol(int, int[], int[], int, int) is 'Bir kişiye seferler eklenirse/çıkarılırsa FTL ihlali olur mu';
comment on function standby_devreye_al(int, int, text, int) is 'Ekipten birinin yerine uygun nöbetçiyi atar';
comment on function iocc_otomatik_yedek() is 'Rapor saatine 30 dk kala check-in yapmayanın yerine nöbetçi atar';
comment on function gelir_karar(int, boolean, int) is 'Admin kararı: onaylanan gelir isteğini uygular';

-- ---------------------------------------------------------------- Hepsi tek listede
create or replace view tablo_aciklamalari as
select tablo, sutun, tip, aciklama from (
    select c.relname as tablo, 0 as sira, '(tablo)' as sutun, '' as tip, coalesce(obj_description(c.oid, 'pg_class'), '') as aciklama
    from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
    union all
    select c.relname, a.attnum, a.attname, format_type(a.atttypid, a.atttypmod), coalesce(col_description(c.oid, a.attnum), '')
    from pg_class c
    join pg_attribute a on a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
) x
order by tablo, sira;
comment on view tablo_aciklamalari is 'Bütün tablo ve sütun açıklamaları tek listede: select * from tablo_aciklamalari;';

-- Uçağı Aktif yapma kuralı (05-bakim-ve-ariza.sql)
comment on function trg_ucak_aktif_kontrol() is 'Tetikleyici: uçak Aktif yapılırken açık bakım kaydı, uçuşa engel arıza veya süresi geçmiş A/C-check varsa reddeder.';
