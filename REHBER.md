# AKEM Jet Havayolu Otomasyonu: Proje Rehberi ve İlerleme Durumu

Bu belge projenin şu ana kadar gelinen noktasını, yapılan kısımların nasıl çalıştığını ve kalan işlerin planını özetler. Kurulum adımları ve giriş hesapları [README.md](README.md) dosyasındadır.

## 1. Projenin amacı

AKEM Jet adında hayali bir havayolu şirketinin günlük işlerini tek bir masaüstü uygulamasında toplamak: filo ve sefer yönetimi, bilet satışı, check-in, uçuş ekibi planlama, operasyon takibi ve personel işleri. Şirket 11 departmandan oluşur (Yönetim, Uçuş Operasyonları, Uçuş Ekibi, Kabin, Bakım, Havalimanı, Satış, Müşteri Hizmetleri, İK, Finans, Emniyet). Her departmanın bir şefi vardır. Kullanıcı yalnızca kendi rolünün izin verdiği ekranları görür.

## 2. Genel durum

| Aşama | Durum |
|---|---|
| Gereksinimler ve ekran akışı | Tamamlandı |
| Veritabanı tasarımı (21 tablo) ve örnek veri | Tamamlandı |
| Katmanlı mimari, giriş, rol/yetki sistemi, tek panel | Tamamlandı |
| Filo (marka, model, uçak) ve seferler | Tamamlandı |
| Paketli bilet satışı, yolcu işlemleri, kara liste | Tamamlandı |
| Check-in, koltuk seçimi, bagaj, biniş kartı | Tamamlandı |
| Çalışan yönetimi ve şef atama | Tamamlandı |
| Uçuş programı, ekip planlama, operasyon kontrol, bakım | Devam ediyor |
| İzin, vardiya, kişisel sayfa, yönetim özeti | Sırada |
| Rapor ve sunum | Sırada |

## 3. Kullanılan teknolojiler

- **C# Windows Forms, .NET 10** (Visual Studio 2026). Formlar Designer ile tasarlandı (`.cs` + `.Designer.cs`).
- **PostgreSQL 17.** Veritabanı adı `havayolu`.
- **Npgsql**: PostgreSQL bağlantısı. Tüm sorgular parametreli yazıldı, SQL enjeksiyonuna kapalı.
- **BCrypt.Net-Next**: şifreler açık metin olarak değil, BCrypt özetiyle saklanır.
- **QRCoder**: biniş kartındaki QR kod.

## 4. Mimari

Uygulama dört katmana ayrıldı. Her katman yalnızca bir alttakiyle konuşur:

```
Forms (ekranlar)  →  Services (iş kuralları)  →  Data (SQL)  →  PostgreSQL
                          ↑
                    Models (veri sınıfları), Helpers (bağlantı, oturum, mesaj)
```

- **Forms**: Sadece kullanıcıdan bilgi alır ve sonucu gösterir. İçinde SQL ya da iş kuralı yoktur.
- **Services**: "Kara listedeki yolcuya bilet kesilmez" gibi kuralları kontrol eder. Bir kural bozulursa `IsKuraliHatasi` fırlatır, form da bunu kullanıcıya anlaşılır bir uyarı olarak gösterir. Beklenmeyen hatalar ayrı bir mesajla gösterilir.
- **Data**: Repository sınıfları. Her tablo grubunun SQL'i kendi sınıfındadır.
- **Models**: Tablolara karşılık gelen sınıflar ve rol/yetki tablosu (`Yetki`).

**Tek panel yapısı:** Her rol için ayrı form yazmak yerine tek bir ana form (`FrmPanel`) var. Giriş yapan kişinin yetkisine göre bu forma sekmeler eklenir. Her sekme ayrı bir UserControl dosyasıdır (`UcFilo`, `UcUcuslar`, `UcCheckIn`...). Böylece dört kişi aynı anda farklı dosyalarda çalışabiliyor ve aynı form dosyasında çakışma yaşanmıyor.

## 5. Veritabanı

Veritabanı projenin tüm kapsamı düşünülerek baştan tasarlandı. Bu yüzden henüz ekranı yazılmamış modüllerin tabloları da hazır:

| Konu | Tablolar |
|---|---|
| Organizasyon | departman, calisan, kullanici, izin, vardiya |
| Filo ve bakım | ucak_marka, ucak_model, ucak, bakim_kaydi |
| Uçuş ekibi | pilot, pilot_tip_yetkisi, kabin_memuru, sefer_ekibi |
| Uçuşlar | havalimani, sefer_programi, sefer |
| Satış | yolcu, bilet, bagaj |
| İleride | sikayet, sadakat |

Önemli tasarım kararları:

- **Rol saklanmaz.** Kişinin rolü, departmanından ve o departmanın şefi olup olmamasından hesaplanır. Genel Müdür birini şef atadığında yetkiler kendiliğinden gelir; ayrıca rol güncellemek gerekmez.
- **Kayıt silinmez.** Ayrılan çalışanın durumu "Ayrıldı" yapılır ve giriş yapamaz. Bilet silinmez, iptal edilir. Geçmiş kayıtlar böylece korunur.
- **PNR veritabanında üretilir** (`'AKEM' || nextval('pnr_sira')`): AKEM1, AKEM2... İki satış aynı anda yapılsa bile aynı PNR çıkmaz.
- **Kısmi tekil indeks:** Bir seferde aynı koltuk iki aktif bilete verilemez. İptal edilen biletin koltuğu yeniden satılabilir.
- **Örnek veri bugünün tarihine göre üretilir.** Betik hangi gün çalıştırılırsa çalıştırılsın "bugün", "yarın" ve "geçen hafta" dolu görünür: yaklaşık 160 çalışan, 7 uçak, 30 hatlık günlük program, ±1 ay sefer, on binlerce bilet.

## 6. Tamamlanan modüller ve nasıl çalıştıkları

### Giriş ve yetki

Kullanıcı adı ve şifre girilir. Şifre BCrypt ile doğrulanır. Ayrılmış çalışan ve pasif hesap giriş yapamaz. Girişten sonra `Yetki` sınıfı kişinin hangi sekmeleri göreceğine karar verir. Yetki kontrolü yalnızca ekranda değil servis katmanında da yapılır; düğme gizlense bile yetkisiz işlem çalışmaz. Ekranı henüz yazılmamış bir departmandan giriş yapılırsa bu durum kullanıcıya bildirilir.

### Filo

Üç seviyeli yapı: **marka → model → uçak**. Model; business ve ekonomi koltuk sayısını, menzili ve gereken en az kabin memuru sayısını belirler. Koltuk düzeni 6'lı (A-F) olduğu için koltuk sayıları 6'nın katı olmalıdır. Uçak kuyruk numarası `TC-ABC` biçimindedir ve tekildir. Uçak durumu Aktif / Bakımda / Hizmet dışı olabilir; aktif olmayan uçak sefere atanamaz.

### Seferler

Seçilen tarih aralığındaki seferler doluluk oranı ve durumuyla listelenir. Uçuş Operasyonları yeni sefer ekleyebilir. Eklerken kontrol edilenler:

- Sefer numarası `AK` + 3-4 rakam ve aynı gün içinde tekil.
- Kalkış ve varış farklı, tarih geçmişte değil, business fiyatı ekonomiden düşük değil.
- **Uçak çakışması:** Seçilen uçağın o saat aralığında başka bir seferi varsa ekleme yapılmaz. Bunun için sefer tablosunda uçuş süresi (`sure_dakika`) tutulur. İki zaman aralığı, biri bitmeden diğeri başlıyorsa çakışır.

### Bilet satışı (Uçuşlar)

Satış temsilcisi tarih ve güzergâh seçip uçuş arar, ardından paket seçerek bilet keser:

| Paket | Fiyat | Bagaj | İptalde iade |
|---|---|---|---|
| Basic | taban fiyat | sadece kabin bagajı | yok |
| Eco | taban × 1,25 | 20 kg | %50 |
| Flex | taban × 1,6 | 25 kg | %90 |
| Business | business fiyatı | 30 kg | %90 |

Satış **tek bir transaction** içinde yapılır:
1. Sefer satırı `FOR UPDATE` ile kilitlenir ve boş koltuk sayısı kontrol edilir.
2. Yolcu TC'ye göre bulunur, yoksa oluşturulur.
3. Bilet yazılır, PNR veritabanından alınır.

Bu adımlardan biri başarısız olursa hiçbiri kaydedilmez. Kilit sayesinde iki temsilci aynı anda son koltuğu satmaya çalışırsa biri bekler ve "koltuk kalmadı" uyarısı alır. Bilet fiyatı satış anında bilete yazılır; sonradan sefer fiyatı değişse bile eski biletler etkilenmez. Kara listedeki yolcuya bilet kesilmez. TC ve telefon numarası doğrulanır.

### Yolcu işlemleri

PNR'a veya yolcunun TC'sine göre bilet aranır. Yolcunun ad ve telefonu güncellenebilir. İptalde iade tutarı paketin iade oranına göre hesaplanır. Sefer şirket tarafından iptal edildiyse tam iade yapılır. Kalkmış seferin bileti iptal edilemez.

### Check-in ve biniş kartı

Havalimanı görevlisi PNR'ı girer, ardından şunlar kontrol edilir: bilet aktif mi, sefer iptal mi, yolcu kara listede mi, check-in süresi geçti mi (kalkıştan 45 dakika önce kapanır).

- **Koltuk satışta değil check-in'de seçilir.** Koltuk haritası uçağın modelinden çizilir. Business sıraları öndedir ve yolcu yalnızca kendi sınıfının sıralarından koltuk seçebilir. Dolu koltuklar seçilemez.
- **Bagaj:** Tek parça en fazla 32 kg. Paketin bagaj hakkını aşan her kilogram için 150 ₺ fazla bagaj ücreti hesaplanır.
- **Biniş kartı:** Yolcu, uçuş, kapı, koltuk ve kapı kapanış saati bir resim olarak çizilir. Üzerinde PNR, sefer, güzergâh, tarih, koltuk ve sınıf bilgisini içeren bir QR kod bulunur.

### Yolcular / Kara liste

Genel Müdür yolcuları listeler ve kara listeye alır ya da çıkarır. Kara listedeki yolcuya hem satışta hem check-in'de işlem yapılmaz.

### Çalışanlar / Ekibim

Şefler kendi departmanlarının çalışanlarını görür, ekler ve günceller. Genel Müdür ile İK Şefi tüm şirketi görür. Çalışana isteğe bağlı olarak giriş hesabı açılabilir. **Şef atamasını yalnızca Genel Müdür yapar.** Şef "Ayrıldı" yapılamaz ve departmanı değiştirilemez; önce yerine başka bir şef atanmalıdır. Çalışanın yanında kıdemine göre bir rozet gösterilir: 3 yıl ve üstü Altın, 1-3 yıl Gümüş, 1 yıldan az Bronz. Rozet saklanmaz, işe giriş tarihinden hesaplanır.

## 7. Denemek için hazır durumlar

- Yarınki **AK101** (İstanbul → Ankara):
  - **AKEM1** Eco paketli, check-in yapılmış.
  - **AKEM2** Business, check-in bekliyor.
  - **AKEM3** Basic, check-in bekliyor.
- Yarınki **AK401** (ATR, İstanbul → Trabzon) tamamen dolu; satış denenirse "koltuk kalmadı" uyarısı çıkar.
- **TC-AKE** uçağı bakımda; sefere atanamaz.
- TC **45678901234** kara listede.

## 8. Kalan işler ve iş bölümü

| Üye | Tamamlanan | Sıradaki |
|---|---|---|
| Üye 1 | Veritabanı, giriş ve roller, çalışan yönetimi, şef atama | İzin talep ve onay (İş Kanunu md. 53'e göre yıllık izin hakkı), yer personeli vardiya planı, kişisel "Benim Sayfam" ekranı |
| Üye 2 | Filo, seferler, uçak çakışma kontrolü | Sezon uçuş programı ve programdan sefer üretme, operasyon kontrol (boarding → kalkış → iniş, IATA kodlu rötar, iptal), bakım kayıtları |
| Üye 3 | Paketli satış, yolcu işlemleri, iade, kara liste | Yönetim özeti ekranı (zamanında kalkış oranı, doluluk, gelir) |
| Üye 4 | Check-in, koltuk haritası, bagaj, biniş kartı | Pilot ve kabin ekibi kayıtları (lisans, sağlık raporu, tip yetkisi), sefere ekip atama ve uçuş süresi sınırlamaları, kapıda boarding |

Ekip planlamada uygulanacak kurallar (EASA uçuş süresi sınırlamalarının sadeleştirilmiş hali):
- Günlük görev süresi en fazla 13 saat.
- İki görev arasında en az 12 saat dinlenme.
- Son 28 günde en fazla 100, yılda en fazla 900 uçuş saati.
- En fazla 6 ardışık görev günü.
- Pilotun uçağın modeline tip yetkisi ve geçerli sağlık raporu olmalı; kaptan ATPL lisanslı olmalı.

Proje bittikten sonra rapor ve sunum hazırlanacak.
