# AKEM Jet – Havayolu Otomasyonu

AKEM Jet; bir havayolunun bilet satışı, check-in, uçuş operasyonu, ekip planlama, bakım ve gelir yönetimi işlerini tek programda toplayan masaüstü uygulamasıdır. Görsel Programlama II dersi grup projesi olarak geliştirilmiştir.

## Amaç

Bir havayolunda bir birimin kararı diğerlerini de etkiler: geciken bir uçuş kapı planını, aktarmalı yolcuları ve ekibin çalışma süresini değiştirir. AKEM Jet birimleri aynı veritabanında buluşturur ve önemli kuralları insan dikkatine bırakmadan sistemin denetlemesini sağlar.

## Öne çıkan özellikler

| Alan | Neler yapılıyor? |
|---|---|
| **Satış ve yolcu** | Uçuş arama, bilet kesme ve iptal, karekodlu bilet, check-in, özel yolcu talepleri |
| **Operasyon** | Boarding, kalkış ve iniş takibi, rötar yönetimi, aktarmasını kaçıracak yolcuların ve maliyetin hesaplanması |
| **Kapı planı** | Çakışmayan otomatik kapı ataması, rötar sonrası kapıların yeniden düzenlenmesi |
| **Ekip planlama** | Uçuş ve dinlenme süresi (FTL) kurallarına uygun otomatik planlama, personel değişimi, nöbetçi ataması |
| **IOCC** | Eksik ekip, bakım, kapı çakışması, rötar ve bekleyen talepler için tek ekranda alarm |
| **Bakım** | A/C-check takibi, arıza kayıtları, lisans kontrolü, arızalı uçakların filoda işaretlenmesi |
| **Gelir yönetimi** | Sezona göre talep ve doluluk analizi, fiyat önerisi, admin onayı |
| **Personel** | İzin onayında görevlerin yedeğe devri, vardiya planı, sağlık raporu ve çalışma süresi uyarıları |

## Veritabanının denetlediği kurallar

Bu kurallar PostgreSQL fonksiyonları ve tetikleyicileriyle uygulanır; aykırı işlem veritabanında reddedilir.

- Çalışma süresi sınırını aşan ya da yeterince dinlenmemiş personele görev verilmez.
- Uygun lisansı olmayan teknisyen arıza ya da bakım kaydı kapatamaz.
- Kalkmış ya da kapanmış sefere bilet kesilmez.
- Uçuşa engel arızası olan uçağın kalkışı kaydedilmez.
- Gelir biriminin istediği değişiklik, admin onaylamadan uygulanmaz.

**Çalışma süresi sınırları** (EASA kurallarından sadeleştirilmiştir): günde en fazla 13 saat görev, en az 12 saat dinlenme, 7 günde 60 saat görev, 28 günde 100 saat uçuş, yılda 900 saat uçuş.

## Kullanılan teknolojiler

- C# ve Windows Forms (.NET 10)
- PostgreSQL 17 ve PL/pgSQL
- Npgsql (veritabanı bağlantısı), BCrypt.Net (çalışan şifrelerinin özetlenmesi), QRCoder (karekod)

## Kurulum

**Gerekenler:** Windows, .NET 10 destekli Visual Studio ve PostgreSQL 17.

1. Depoyu indirin:
   ```powershell
   git clone https://github.com/EminSahin0/havayoluotomasyonu.git
   cd havayoluotomasyonu
   ```
2. Boş bir veritabanı oluşturup hazır dosyayı yükleyin:
   ```powershell
   & "C:\Program Files\PostgreSQL\17\bin\createdb.exe" -h localhost -U postgres -T template0 -E UTF8 havayolu_ders
   & "C:\Program Files\PostgreSQL\17\bin\psql.exe" -h localhost -U postgres -d havayolu_ders -f "AKEM-Jet\veritabani\havayolu_ders.sql"
   ```
3. PostgreSQL kurulumunuz şifre istiyorsa `AKEM-Jet/proje/Veritabani.cs` dosyasındaki bağlantı satırına `Password=...` ekleyin. Bu değişikliği GitHub'a göndermeyin.
4. `AKEM-Jet/proje.slnx` dosyasını Visual Studio ile açıp **F5**'e basın.

Deneme hesaplarının giriş bilgileri proje ekibinden istenebilir.

## Klasörler

| Klasör | İçerik |
|---|---|
| `AKEM-Jet/proje` | C# kaynak kodları ve ekranlar |
| `AKEM-Jet/veritabani` | `havayolu_ders.sql`: veritabanının tamamı. Numaralı dosyalar: geliştirme sırasında eklenen kurallar |

Veritabanındaki yolcu, çalışan ve uçuş kayıtları örnek veridir.
## Grup üyeleri

- Ad Soyad:Asude Hilal Kuzu
- Ad Soyad:Kadir Onat Doğan
- Ad Soyad:Muhammed Emin Şahin
- Ad Soyad:Mehdi Moslemi