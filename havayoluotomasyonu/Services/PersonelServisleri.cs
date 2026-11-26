using havayoluotomasyonu.Data;
using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;

namespace havayoluotomasyonu.Services;

// Services katmanı: iş kuralları burada. Formlar doğrudan Repository'yi değil,
// bu sınıfları çağırır. Kural bozulursa IsKuraliHatasi fırlatılır.
// Ekranda gizlenen düğmeler yetkinin tek koruması değildir: servis de kontrol eder.

// ---------------- Üye 1: Giriş ----------------
public class GirisServisi
{
    private readonly KullaniciRepository _repo = new();

    public Kullanici GirisYap(string kullaniciAdi, string sifre)
    {
        if (string.IsNullOrWhiteSpace(kullaniciAdi))
            throw new IsKuraliHatasi("Kullanıcı adını girin.");
        if (string.IsNullOrEmpty(sifre))
            throw new IsKuraliHatasi("Şifreyi girin.");

        var k = _repo.KullaniciAdiIleGetir(kullaniciAdi.Trim());
        if (k == null)
            throw new IsKuraliHatasi("Kullanıcı adı hatalı.");
        // BCrypt, girilen şifreyi aynı yöntemle hash'leyip saklananla karşılaştırır
        if (!BCrypt.Net.BCrypt.Verify(sifre, k.SifreHash))
            throw new IsKuraliHatasi("Şifre hatalı.");
        if (k.CalisanDurumu == CalisanDurum.Ayrildi)
            throw new IsKuraliHatasi("Şirketten ayrılmış çalışanlar giriş yapamaz.");
        if (!k.Aktif)
            throw new IsKuraliHatasi("Hesabınız pasif durumda. Şefinize başvurun.");

        var yetki = new Yetki(k);
        if (!Enum.GetValues<Modul>().Any(yetki.Gorebilir))
            throw new IsKuraliHatasi($"{k.DepartmanAd} departmanı için henüz bir ekran yok.");
        return k;
    }
}

// ---------------- Üye 1: Çalışan yönetimi, departman ve rozet ----------------
public class CalisanServisi
{
    private readonly CalisanRepository _repo = new();
    private readonly DepartmanRepository _depRepo = new();

    // Rozet saklanmaz, her seferinde işe giriş tarihinden hesaplanır.
    public static string Rozet(DateTime iseGiris)
    {
        var bugun = DateTime.Today;
        if (iseGiris.AddYears(3) <= bugun) return "Altın";
        if (iseGiris.AddYears(1) <= bugun) return "Gümüş";
        return "Bronz";
    }

    public static Color RozetRengi(string rozet) => rozet switch
    {
        "Altın" => Color.FromArgb(212, 175, 55),
        "Gümüş" => Color.FromArgb(170, 170, 180),
        _ => Color.FromArgb(176, 112, 64)
    };

    public List<Departman> Departmanlar() => _depRepo.Listele();

    // Genel Müdür ve İK şefi istediği departmanı görür; diğer şefler sadece kendi departmanını.
    public List<Calisan> Listele(int? departmanId, bool ayrilanlarDahil)
    {
        if (!Oturum.Yetki.TumCalisanlariGorur)
            departmanId = Oturum.AktifKullanici.DepartmanId;
        return _repo.Listele(departmanId, ayrilanlarDahil);
    }

    // hesapOlsun: çalışanın sisteme giriş hesabı olacak mı
    // yeniSifre: yeni hesapta zorunlu; mevcut hesapta boş bırakılırsa şifre değişmez
    public void Kaydet(Calisan c, bool hesapOlsun, string kullaniciAdi, string yeniSifre, bool hesapAktif)
    {
        var ben = Oturum.AktifKullanici;
        var yetki = Oturum.Yetki;
        bool yeni = c.Id == 0;
        var eski = yeni ? null : _repo.Getir(c.Id);

        c.AdSoyad = (c.AdSoyad ?? "").Trim();
        c.Unvan = (c.Unvan ?? "").Trim();
        kullaniciAdi = (kullaniciAdi ?? "").Trim();

        if (!yetki.SefMi)
            throw new IsKuraliHatasi("Çalışan kaydı sadece şefler tarafından yapılabilir.");
        if (!yetki.TumCalisanlariGorur &&
            (c.DepartmanId != ben.DepartmanId || (eski != null && eski.DepartmanId != ben.DepartmanId)))
            throw new IsKuraliHatasi("Sadece kendi departmanınızın çalışanlarını yönetebilirsiniz.");

        if (c.AdSoyad.Length == 0)
            throw new IsKuraliHatasi("Ad soyad boş olamaz.");
        if (c.Unvan.Length == 0)
            throw new IsKuraliHatasi("Unvan boş olamaz.");
        if (c.IseGirisTarihi.Date > DateTime.Today)
            throw new IsKuraliHatasi("İşe giriş tarihi ileri bir tarih olamaz.");

        if (eski != null && eski.SefMi && (c.DepartmanId != eski.DepartmanId || c.Durum == CalisanDurum.Ayrildi))
            throw new IsKuraliHatasi("Bu çalışan departmanının şefi. Önce departmana başka bir şef atayın.");

        if (c.Id == ben.CalisanId && (c.Durum == CalisanDurum.Ayrildi || !hesapOlsun || !hesapAktif))
            throw new IsKuraliHatasi("Kendi hesabınızı kapatamaz veya kendinizi ayrıldı olarak işaretleyemezsiniz.");

        string hash = null;
        if (hesapOlsun)
        {
            if (kullaniciAdi.Length < 3)
                throw new IsKuraliHatasi("Kullanıcı adı en az 3 karakter olmalı.");
            if (_repo.KullaniciAdiVarMi(kullaniciAdi, c.Id))
                throw new IsKuraliHatasi("Bu kullanıcı adı zaten kullanılıyor.");
            bool hesapYeni = eski == null || !eski.HesabiVar;
            if (hesapYeni && string.IsNullOrEmpty(yeniSifre))
                throw new IsKuraliHatasi("Yeni hesap için şifre girin.");
            if (!string.IsNullOrEmpty(yeniSifre))
            {
                if (yeniSifre.Length < 6)
                    throw new IsKuraliHatasi("Şifre en az 6 karakter olmalı.");
                hash = BCrypt.Net.BCrypt.HashPassword(yeniSifre);
            }
        }

        _repo.Kaydet(c, hesapOlsun, kullaniciAdi, hash, hesapAktif);
    }

    // Sadece Genel Müdür şef atar. Yeni şef, kendi departmanının şefi olur;
    // eski şef aynı departmanda personel olarak kalır.
    public void SefAta(Calisan c)
    {
        if (!Oturum.Yetki.SefAtayabilir)
            throw new IsKuraliHatasi("Şef atamasını sadece Genel Müdür yapabilir.");
        if (c.SefMi)
            throw new IsKuraliHatasi($"{c.AdSoyad} zaten {c.DepartmanAd} şefi.");
        if (c.Durum != CalisanDurum.Aktif)
            throw new IsKuraliHatasi("Sadece aktif çalışanlar şef atanabilir.");
        if (c.DepartmanKod == DepartmanKod.Yonetim)
            throw new IsKuraliHatasi("Genel Müdürlük devri bu ekrandan yapılamaz.");
        _depRepo.SefAta(c.DepartmanId, c.Id);
    }
}
