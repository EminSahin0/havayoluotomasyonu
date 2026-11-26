using havayoluotomasyonu.Data;
using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;

namespace havayoluotomasyonu.Services;

// ---------------- Üye 3: Bilet satışı (paketli), yolcu işlemleri, iptal ve iade ----------------
public class BiletServisi
{
    private readonly BiletRepository _biletRepo = new();
    private readonly YolcuRepository _yolcuRepo = new();
    private readonly SeferRepository _seferRepo = new();

    public Yolcu YolcuBul(string tc) => Dogrulama.TcGecerliMi(tc) ? _yolcuRepo.TcIleGetir(tc) : null;

    // Satış penceresindeki uçuş listesi: seçilen günün satışa açık seferleri
    public List<Sefer> SatistakiSeferler(DateTime gun, int? kalkisId, int? varisId) =>
        _seferRepo.Listele(gun.Date, gun.Date.AddDays(1))
                  .Where(s => (kalkisId == null || s.KalkisId == kalkisId) && (varisId == null || s.VarisId == varisId))
                  .ToList();

    public List<Havalimani> Havalimanlari() => new HavalimaniRepository().Listele();

    public string BiletSat(int seferId, string paketAdi, string tc, string adSoyad, string telefon)
    {
        tc = (tc ?? "").Trim();
        adSoyad = (adSoyad ?? "").Trim();
        telefon = (telefon ?? "").Trim();

        var paket = Paket.Hepsi.FirstOrDefault(p => p.Ad == paketAdi) ?? throw new IsKuraliHatasi("Paket seçin.");
        if (!Dogrulama.TcGecerliMi(tc))
            throw new IsKuraliHatasi("TC kimlik numarası 11 haneli olmalı ve 0 ile başlamamalı.");

        var sefer = _seferRepo.Getir(seferId) ?? throw new IsKuraliHatasi("Sefer bulunamadı.");
        if (sefer.IptalMi)
            throw new IsKuraliHatasi("Bu sefer iptal edilmiş.");
        if (sefer.GecmisMi || sefer.Durum != SeferDurum.Planlandi)
            throw new IsKuraliHatasi("Bu sefer satışa kapalı (kalkış saati geçmiş veya boarding başlamış).");
        if (sefer.SinifBosKoltuk(paket.Sinif) <= 0)
            throw new IsKuraliHatasi(paket.Sinif == BiletSinif.Business && sefer.BusinessKoltuk == 0
                ? "Bu uçakta business bölümü yok."
                : $"Bu seferde boş {paket.Sinif.ToLower()} koltuk kalmadı.");

        var mevcut = _yolcuRepo.TcIleGetir(tc);
        if (mevcut != null)
        {
            if (mevcut.KaraListe)
                throw new IsKuraliHatasi("Bu yolcu kara listede. Bilet kesilemez.");
        }
        else
        {
            if (adSoyad.Length == 0)
                throw new IsKuraliHatasi("Ad soyad girin.");
            if (!Dogrulama.TelefonGecerliMi(telefon))
                throw new IsKuraliHatasi("Telefon numarası 10-15 rakam olmalı (ör. 05321234567).");
        }

        return _biletRepo.Sat(seferId, paket, tc, adSoyad, telefon);
    }

    public List<BiletDetay> Listele(string filtre) => _biletRepo.Listele(filtre);

    public void YolcuGuncelle(BiletDetay b, string adSoyad, string telefon)
    {
        adSoyad = (adSoyad ?? "").Trim();
        telefon = (telefon ?? "").Trim();
        if (adSoyad.Length == 0)
            throw new IsKuraliHatasi("Ad soyad boş olamaz.");
        if (!Dogrulama.TelefonGecerliMi(telefon))
            throw new IsKuraliHatasi("Telefon numarası 10-15 rakam olmalı.");
        _yolcuRepo.BilgiGuncelle(b.YolcuId, adSoyad, telefon);
    }

    // İptalde iade, paketin iade oranına göre hesaplanır. Sefer iptal edildiyse tam iade.
    public static decimal IadeTutari(BiletDetay b) =>
        b.SeferDurumu == SeferDurum.Iptal ? b.Fiyat : Math.Round(b.Fiyat * Paket.Getir(b.Paket).IadeOrani, 2);

    public decimal Iptal(BiletDetay b)
    {
        if (!b.AktifMi)
            throw new IsKuraliHatasi("Bu bilet zaten iptal edilmiş.");
        if (b.SeferDurumu is SeferDurum.Kalkti or SeferDurum.Indi || (b.SeferGecmisMi && b.SeferDurumu != SeferDurum.Iptal))
            throw new IsKuraliHatasi("Kalkışı geçmiş seferin bileti iptal edilemez.");
        if (b.Bindi)
            throw new IsKuraliHatasi("Uçağa binmiş yolcunun bileti iptal edilemez.");
        decimal iade = IadeTutari(b);
        _biletRepo.Iptal(b.BiletId, iade);
        return iade;
    }
}

// ---------------- Üye 3: Yolcu listesi ve kara liste (Genel Müdür) ----------------
public class YolcuServisi
{
    private readonly YolcuRepository _repo = new();

    public List<Yolcu> Listele(string arama) => _repo.Listele(arama);

    public void KaraListeAyarla(Yolcu y, bool karaListe)
    {
        if (!Oturum.Yetki.GenelMudurMu)
            throw new IsKuraliHatasi("Kara liste işlemlerini sadece Genel Müdür yapabilir.");
        _repo.KaraListeAyarla(y.Id, karaListe);
    }
}
