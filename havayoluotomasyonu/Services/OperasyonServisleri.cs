using System.Text.RegularExpressions;
using havayoluotomasyonu.Data;
using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;

namespace havayoluotomasyonu.Services;

// ---------------- Üye 2: Filo (marka, model, uçak) ----------------
public class FiloServisi
{
    private readonly MarkaRepository _markaRepo = new();
    private readonly ModelRepository _modelRepo = new();
    private readonly UcakRepository _ucakRepo = new();

    public const int SiraBasinaKoltuk = 6;

    public List<UcakMarka> Markalar() => _markaRepo.Listele();
    public List<UcakModel> Modeller() => _modelRepo.Listele();
    public List<Ucak> Ucaklar() => _ucakRepo.Listele();

    private static void DuzenlemeYetkisi()
    {
        if (!Oturum.Yetki.FiloDuzenleyebilir)
            throw new IsKuraliHatasi("Filoya ekleme ve düzenleme yetkiniz yok.");
    }

    public void MarkaEkle(string ad)
    {
        DuzenlemeYetkisi();
        ad = (ad ?? "").Trim();
        if (ad.Length == 0)
            throw new IsKuraliHatasi("Marka adı girin.");
        if (_markaRepo.VarMi(ad))
            throw new IsKuraliHatasi("Bu marka zaten kayıtlı.");
        _markaRepo.Ekle(ad);
    }

    public void ModelEkle(UcakModel m)
    {
        DuzenlemeYetkisi();
        m.Ad = (m.Ad ?? "").Trim();
        if (m.MarkaId == 0)
            throw new IsKuraliHatasi("Marka seçin.");
        if (m.Ad.Length == 0)
            throw new IsKuraliHatasi("Model adı girin (ör. A320neo).");
        if (m.EkonomiKoltuk <= 0)
            throw new IsKuraliHatasi("Ekonomi koltuk sayısı sıfırdan büyük olmalı.");
        if (m.BusinessKoltuk % SiraBasinaKoltuk != 0 || m.EkonomiKoltuk % SiraBasinaKoltuk != 0)
            throw new IsKuraliHatasi("Koltuk düzeni 6'lı (A-F): business ve ekonomi koltuk sayıları 6'nın katı olmalı.");
        if (m.MenzilKm <= 0)
            throw new IsKuraliHatasi("Menzil sıfırdan büyük olmalı.");
        if (m.MinKabinMemuru < 1)
            throw new IsKuraliHatasi("En az bir kabin memuru gerekir.");
        if (_modelRepo.VarMi(m.MarkaId, m.Ad))
            throw new IsKuraliHatasi("Bu markada aynı adlı bir model zaten var.");
        _modelRepo.Ekle(m);
    }

    // Türk tescilli uçaklarda kuyruk numarası "TC-" ve üç harften oluşur (TC-AKA).
    public static bool KuyrukNoGecerliMi(string no) => Regex.IsMatch(no ?? "", "^TC-[A-Z]{3}$");

    public void UcakKaydet(Ucak u)
    {
        DuzenlemeYetkisi();
        u.KuyrukNo = (u.KuyrukNo ?? "").Trim().ToUpperInvariant();
        if (!KuyrukNoGecerliMi(u.KuyrukNo))
            throw new IsKuraliHatasi("Kuyruk numarası TC-ABC biçiminde olmalı.");
        if (u.ModelId == 0)
            throw new IsKuraliHatasi("Model seçin.");
        if (u.UretimYili < 1970 || u.UretimYili > DateTime.Today.Year)
            throw new IsKuraliHatasi($"Üretim yılı 1970 ile {DateTime.Today.Year} arasında olmalı.");
        if (u.ToplamUcusSaati < 0)
            throw new IsKuraliHatasi("Uçuş saati negatif olamaz.");
        if (u.SonBakimTarihi?.Date > DateTime.Today)
            throw new IsKuraliHatasi("Son bakım tarihi ileri bir tarih olamaz.");
        if (_ucakRepo.KuyrukNoVarMi(u.KuyrukNo, u.Id))
            throw new IsKuraliHatasi("Bu kuyruk numarası başka bir uçakta kayıtlı.");

        if (u.Id == 0) _ucakRepo.Ekle(u);
        else _ucakRepo.Guncelle(u);
    }

    public int GelecekSeferSayisi(Ucak u) => _ucakRepo.GelecekSeferSayisi(u.Id);

    public void DurumDegistir(Ucak u, string durum)
    {
        var yetki = Oturum.Yetki;
        bool bakimSefi = yetki.SefMi && Oturum.AktifKullanici.DepartmanKod == DepartmanKod.Bakim;
        if (!yetki.FiloDuzenleyebilir && !bakimSefi)
            throw new IsKuraliHatasi("Uçak durumunu değiştirme yetkiniz yok.");
        if (!UcakDurum.Hepsi.Contains(durum))
            throw new IsKuraliHatasi("Geçersiz uçak durumu.");
        if (u.Durum == durum)
            throw new IsKuraliHatasi($"Uçak zaten '{UcakDurum.Goster(durum)}' durumunda.");
        _ucakRepo.DurumGuncelle(u.Id, durum);
    }
}

// ---------------- Üye 2: Seferler (liste ve sefer ekleme) ----------------
public class SeferServisi
{
    private readonly SeferRepository _repo = new();
    private readonly UcakRepository _ucakRepo = new();

    public List<Sefer> Listele(DateTime bas, DateTime bit) => _repo.Listele(bas, bit);
    public List<Havalimani> Havalimanlari() => new HavalimaniRepository().Listele();
    public List<Ucak> SefereUygunUcaklar() => _ucakRepo.Listele().Where(u => u.SefereUygun).ToList();

    // Yeni sefer ekleme. (İleride seferler sezon programından otomatik üretilecek.)
    public void Ekle(Sefer s)
    {
        if (!Oturum.Yetki.SeferEkleyebilir)
            throw new IsKuraliHatasi("Sefer ekleme yetkisi Uçuş Operasyonları departmanındadır.");

        s.SeferNo = (s.SeferNo ?? "").Trim().ToUpper();
        s.Kapi = (s.Kapi ?? "").Trim().ToUpper();

        if (!Regex.IsMatch(s.SeferNo, "^AK[0-9]{3,4}$"))
            throw new IsKuraliHatasi("Sefer numarası AK ve 3-4 rakamdan oluşmalı (ör. AK901).");
        if (s.Kapi.Length == 0)
            throw new IsKuraliHatasi("Kapı bilgisini girin (ör. B12).");
        if (s.KalkisId == s.VarisId)
            throw new IsKuraliHatasi("Kalkış ve varış havalimanı aynı olamaz.");
        if (s.KalkisZamani <= DateTime.Now)
            throw new IsKuraliHatasi("Geçmiş bir tarihe sefer eklenemez.");
        if (s.Fiyat <= 0)
            throw new IsKuraliHatasi("Fiyat sıfırdan büyük olmalı.");

        var ucak = _ucakRepo.Getir(s.UcakId) ?? throw new IsKuraliHatasi("Uçak bulunamadı.");
        if (!ucak.SefereUygun)
            throw new IsKuraliHatasi($"{ucak.KuyrukNo} şu an '{UcakDurum.Goster(ucak.Durum)}' durumda, sefere atanamaz.");
        if (ucak.BusinessKoltuk == 0) s.BusinessFiyat = s.Fiyat;
        if (s.BusinessFiyat < s.Fiyat)
            throw new IsKuraliHatasi("Business fiyatı ekonomi fiyatından düşük olamaz.");
        if (_repo.SeferNoVarMi(s.SeferNo, s.KalkisZamani))
            throw new IsKuraliHatasi($"{s.SeferNo} numaralı sefer {s.KalkisZamani:dd.MM.yyyy} tarihinde zaten var.");

        string cakisan = _repo.CakisanSeferNo(s.UcakId, s.KalkisZamani, s.SureDakika);
        if (cakisan != null)
            throw new IsKuraliHatasi($"Seçilen uçak bu saatlerde {cakisan} seferinde. Başka uçak veya saat seçin.");

        _repo.Ekle(s);
    }
}
