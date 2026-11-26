# AKEM Jet Havayolu Otomasyonu

Görsel Programlama II dersi grup projesi (4 kişi). C# Windows Forms (.NET 10) ve PostgreSQL 17 ile yazılan, bir havayolunun günlük işleyişini örnek alan yönetim otomasyonu.

> **Durum: geliştirme devam ediyor.** Veritabanı tasarımı ve katmanlı mimari tamamlandı. Şu an satış zinciri çalışıyor: filo ve sefer kaydı, paketli bilet satışı, yolcu işlemleri, check-in ve biniş kartı. Ekip planlama, operasyon kontrol, bakım, izin ve vardiya modülleri sırada. Ayrıntılar ve iş bölümü için **[REHBER.md](REHBER.md)** dosyasına bakın.

## Çalışan modüller

| Modül | Kim görür | Ne yapar |
|---|---|---|
| **Seferler** | Genel Müdür, Uçuş Operasyonları | Tarih aralığındaki seferler, doluluk, durum. Operasyon yeni sefer ekler |
| **Filo** | Genel Müdür, Operasyon, Bakım Şefi | Marka → model → uçak. Model kapasiteyi belirler (6'lı koltuk düzeni) |
| **Uçuşlar** | Satış | Tarih ve güzergâha göre uçuş arama, paketli bilet satışı |
| **Yolcu İşlemleri** | Satış | PNR ile bilet bulma, yolcu bilgisi güncelleme, iadeli iptal |
| **Check-in** | Havalimanı | Koltuk haritasından seçim, bagaj ve fazla bagaj ücreti, QR kodlu biniş kartı |
| **Yolcular / Kara Liste** | Genel Müdür | Kara listedeki yolcuya bilet kesilmez, check-in yapılmaz |
| **Çalışanlar / Ekibim** | Şefler | Çalışan ekleme, güncelleme, hesap açma. Genel Müdür şef atar |

## Kurulum

1. **PostgreSQL 17**: pgAdmin'de `havayolu` adında bir veritabanı oluştur.
2. Query Tool'da sırasıyla `Database/schema.sql` ve `Database/ornek_veri.sql` dosyalarını çalıştır.
3. `havayoluotomasyonu/Helpers/Yardimcilar.cs` içindeki `BaglantiCumlesi` satırına kendi postgres şifreni yaz.
4. `havayoluotomasyonu.slnx` dosyasını Visual Studio 2026 ile aç ve F5'e bas. NuGet paketleri (Npgsql, BCrypt.Net-Next, QRCoder) otomatik yüklenir.

Örnek veri bugünün tarihine göre üretilir; betiği ne zaman çalıştırırsan çalıştır seferler ve biletler güncel görünür.

### Giriş hesapları

Şifre `admin` için **admin123**, diğer herkes için **calisan123**.

| Kullanıcı | Kim | Gördüğü sekmeler |
|---|---|---|
| admin | Genel Müdür | Seferler, Filo, Yolcular, Çalışanlar (tümü, şef atama) |
| operasyon | Uçuş Operasyonları Şefi | Seferler, Filo, Ekibim |
| emre | Sefer Planlama Uzmanı | Seferler, Filo |
| satissef | Satış Şefi | Uçuşlar, Yolcu İşlemleri, Ekibim |
| ayse | Satış Temsilcisi | Uçuşlar, Yolcu İşlemleri |
| havalimanisef | Havalimanı Şefi | Check-in, Ekibim |
| mehmet, zeynep | Check-in Görevlisi | Check-in |
| bakimsef | Bakım Şefi | Filo, Ekibim |
| iksef | İK Şefi | Çalışanlar (tümü) |
| baspilot, kabinsef | Başpilot, Kabin Şefi | Ekibim |
| eski | Ayrılmış çalışan | giriş yapamaz |

Ekranı henüz yazılmamış departmanlardan (pilot, kabin memuru, teknisyen) giriş yapılınca "henüz bir ekran yok" mesajı çıkar.

## Klasör yapısı

```
├─ Database/            schema.sql, ornek_veri.sql
└─ havayoluotomasyonu/
   ├─ Forms/            Diyaloglar ve tek panel (FrmPanel). SQL içermez.
   │  └─ Moduller/      Panel sekmeleri, her biri ayrı UserControl
   ├─ Services/         İş kuralları ve yetki kontrolleri
   ├─ Data/             Repository sınıfları, parametreli SQL
   ├─ Models/           Veri sınıfları ve rol/yetki tablosu
   └─ Helpers/          Bağlantı, oturum, mesajlar, doğrulama, tema
```
