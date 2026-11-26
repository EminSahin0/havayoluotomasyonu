namespace havayoluotomasyonu.Models;

// Models katmanı: sadece veri taşır, SQL ya da iş kuralı içermez.
// Her sınıf veritabanındaki bir tabloya (ya da birleştirilmiş bir görünüme) karşılık gelir.

// ======================= ORGANİZASYON =======================

// Departman kodları veritabanındaki departman.kod sütunuyla aynıdır.
public static class DepartmanKod
{
    public const string Yonetim = "YONETIM";
    public const string Operasyon = "OPERASYON";
    public const string Ucus = "UCUS";
    public const string Kabin = "KABIN";
    public const string Bakim = "BAKIM";
    public const string Havalimani = "HAVALIMANI";
    public const string Satis = "SATIS";
    public const string Musteri = "MUSTERI";
    public const string Ik = "IK";
    public const string Finans = "FINANS";
    public const string Emniyet = "EMNIYET";
}

public class Departman
{
    public int Id { get; set; }
    public string Kod { get; set; }
    public string Ad { get; set; }
    public int? SefId { get; set; }
    public string SefAdSoyad { get; set; }

    public override string ToString() => Ad;
}

public static class CalisanDurum
{
    public const string Aktif = "Aktif";
    public const string Izinli = "Izinli";
    public const string Raporlu = "Raporlu";
    public const string Ayrildi = "Ayrildi";

    public static readonly string[] Hepsi = { Aktif, Izinli, Raporlu, Ayrildi };

    public static string Goster(string durum) => durum switch
    {
        Izinli => "İzinli",
        Ayrildi => "Ayrıldı",
        _ => durum
    };
}

// Şirketteki herkes: giriş hesabı olsun olmasın.
public class Calisan
{
    public int Id { get; set; }
    public string AdSoyad { get; set; }
    public int DepartmanId { get; set; }
    public string Unvan { get; set; }
    public DateTime IseGirisTarihi { get; set; }
    public string Durum { get; set; } = CalisanDurum.Aktif;

    public string DepartmanKod { get; set; }
    public string DepartmanAd { get; set; }
    public bool SefMi { get; set; }
    public string KullaniciAdi { get; set; }
    public bool HesapAktif { get; set; }

    public bool HesabiVar => KullaniciAdi != null;
    public override string ToString() => $"{AdSoyad} ({Unvan})";
}

// Giriş yapan kullanıcı. Rol saklanmaz; departman ve şeflikten hesaplanır (bkz. Yetki).
public class Kullanici
{
    public int Id { get; set; }
    public int CalisanId { get; set; }
    public string KullaniciAdi { get; set; }
    public string SifreHash { get; set; }
    public bool Aktif { get; set; }

    public string AdSoyad { get; set; }
    public string Unvan { get; set; }
    public DateTime IseGirisTarihi { get; set; }
    public string CalisanDurumu { get; set; }
    public int DepartmanId { get; set; }
    public string DepartmanKod { get; set; }
    public string DepartmanAd { get; set; }
    public bool SefMi { get; set; }
}

// Panelde açılabilecek sekmeler (modüller)
public enum Modul
{
    Calisanlar,
    Seferler,
    Filo,
    Yolcular,
    Ucuslar,
    YolcuIslemleri,
    CheckIn
}

// Rol ve yetki tablosu tek bir yerde. Rol, departman ve şeflikten hesaplanır.
public class Yetki
{
    private readonly Kullanici _k;
    public Yetki(Kullanici k) => _k = k;

    public bool GenelMudurMu => _k.SefMi && _k.DepartmanKod == DepartmanKod.Yonetim;
    public bool SefMi => _k.SefMi;
    private bool Dep(string kod) => _k.DepartmanKod == kod;

    public bool TumCalisanlariGorur => GenelMudurMu || (Dep(DepartmanKod.Ik) && SefMi);
    public bool SefAtayabilir => GenelMudurMu;

    public bool FiloDuzenleyebilir => GenelMudurMu || Dep(DepartmanKod.Operasyon);
    public bool SeferEkleyebilir => Dep(DepartmanKod.Operasyon);

    public string RolAdi =>
        GenelMudurMu ? "Genel Müdür"
        : SefMi ? $"{_k.DepartmanAd} Şefi"
        : _k.Unvan;

    // Bir departmanın ekranı henüz yoksa o departmandan giriş yapılamaz (bkz. GirisServisi).
    public bool Gorebilir(Modul m) => m switch
    {
        Modul.Calisanlar => SefMi,
        Modul.Seferler => GenelMudurMu || Dep(DepartmanKod.Operasyon),
        Modul.Filo => GenelMudurMu || Dep(DepartmanKod.Operasyon) || (SefMi && Dep(DepartmanKod.Bakim)),
        Modul.Yolcular => GenelMudurMu,
        Modul.Ucuslar => Dep(DepartmanKod.Satis),
        Modul.YolcuIslemleri => Dep(DepartmanKod.Satis),
        Modul.CheckIn => Dep(DepartmanKod.Havalimani),
        _ => false
    };
}

// ======================= FİLO VE BAKIM =======================

public class UcakMarka
{
    public int Id { get; set; }
    public string Ad { get; set; }
    public override string ToString() => Ad;
}

public class UcakModel
{
    public int Id { get; set; }
    public int MarkaId { get; set; }
    public string MarkaAd { get; set; }
    public string Ad { get; set; }
    public int BusinessKoltuk { get; set; }
    public int EkonomiKoltuk { get; set; }
    public int MenzilKm { get; set; }
    public int MinKabinMemuru { get; set; }
    public int UcakSayisi { get; set; }

    public int ToplamKoltuk => BusinessKoltuk + EkonomiKoltuk;
    public string TamAd => $"{MarkaAd} {Ad}";
    public override string ToString() => TamAd;
}

public static class UcakDurum
{
    public const string Aktif = "Aktif";
    public const string Bakimda = "Bakimda";
    public const string HizmetDisi = "HizmetDisi";

    public static readonly string[] Hepsi = { Aktif, Bakimda, HizmetDisi };

    public static string Goster(string durum) => durum switch
    {
        Bakimda => "Bakımda",
        HizmetDisi => "Hizmet dışı",
        _ => durum
    };
}

public class Ucak
{
    public int Id { get; set; }
    public string KuyrukNo { get; set; }
    public int ModelId { get; set; }
    public int UretimYili { get; set; }
    public decimal ToplamUcusSaati { get; set; }
    public decimal SonACheckSaati { get; set; }
    public DateTime? SonBakimTarihi { get; set; }
    public string Durum { get; set; } = UcakDurum.Aktif;

    public string ModelAd { get; set; }
    public int BusinessKoltuk { get; set; }
    public int EkonomiKoltuk { get; set; }

    public int KoltukSayisi => BusinessKoltuk + EkonomiKoltuk;
    public bool SefereUygun => Durum == UcakDurum.Aktif;
    public override string ToString() => $"{KuyrukNo} ({ModelAd}, {KoltukSayisi} koltuk)";
}

// ======================= UÇUŞ PROGRAMI VE SEFER =======================

public class Havalimani
{
    public int Id { get; set; }
    public string Kod { get; set; }
    public string Ad { get; set; }
    public string Sehir { get; set; }
    public string Ulke { get; set; }

    public override string ToString() => string.IsNullOrEmpty(Kod) ? Sehir : $"{Kod} - {Sehir}";
}

public static class SeferDurum
{
    public const string Planlandi = "Planlandi";
    public const string Boarding = "Boarding";
    public const string Kalkti = "Kalkti";
    public const string Indi = "Indi";
    public const string Iptal = "Iptal";

    public static string Goster(string durum) => durum switch
    {
        Planlandi => "Planlandı",
        Kalkti => "Kalktı",
        Indi => "İndi",
        Iptal => "İptal",
        _ => durum
    };
}

public static class BiletSinif
{
    public const string Ekonomi = "Ekonomi";
    public const string Business = "Business";
}

// Bilet paketleri: fiyat katsayısı (ekonomi taban fiyatına göre), bagaj hakkı, iptalde iade oranı
public record PaketTanim(string Ad, string Sinif, decimal Katsayi, int BagajKg, decimal IadeOrani, string Aciklama);

public static class Paket
{
    public const string Basic = "Basic";
    public const string Eco = "Eco";
    public const string Flex = "Flex";
    public const string Business = "Business";
    public const decimal FazlaBagajKgUcreti = 150m;

    public static readonly PaketTanim[] Hepsi =
    {
        new(Basic, BiletSinif.Ekonomi, 1.00m, 0, 0.00m, "Sadece kabin bagajı, iade yok"),
        new(Eco, BiletSinif.Ekonomi, 1.25m, 20, 0.50m, "20 kg bagaj, iptalde %50 iade"),
        new(Flex, BiletSinif.Ekonomi, 1.60m, 25, 0.90m, "25 kg bagaj, iptalde %90 iade"),
        new(Business, BiletSinif.Business, 1.00m, 30, 0.90m, "30 kg bagaj, iptalde %90 iade")
    };

    public static PaketTanim Getir(string ad) => Hepsi.First(p => p.Ad == ad);
}

public class Sefer
{
    public int Id { get; set; }
    public string SeferNo { get; set; }
    public int? ProgramId { get; set; }
    public int KalkisId { get; set; }
    public int VarisId { get; set; }
    public int UcakId { get; set; }
    public DateTime KalkisZamani { get; set; }
    public int SureDakika { get; set; }
    public string Kapi { get; set; }
    public decimal Fiyat { get; set; }
    public decimal BusinessFiyat { get; set; }
    public string Durum { get; set; } = SeferDurum.Planlandi;
    public int GecikmeDakika { get; set; }
    public string RotarKodu { get; set; }
    public string RotarAciklama { get; set; } = "";
    public DateTime? GercekKalkis { get; set; }
    public DateTime? GercekInis { get; set; }

    // JOIN'den gelen bilgiler
    public string KalkisKod { get; set; }
    public string KalkisSehir { get; set; }
    public string VarisKod { get; set; }
    public string VarisSehir { get; set; }
    public string UcakKuyruk { get; set; }
    public int ModelId { get; set; }
    public string ModelAd { get; set; }
    public string UcakDurumu { get; set; }
    public int BusinessKoltuk { get; set; }
    public int EkonomiKoltuk { get; set; }
    public int MinKabin { get; set; }
    public int SatilanBusiness { get; set; }
    public int SatilanEkonomi { get; set; }
    public int CheckInSayisi { get; set; }
    public int BinenSayisi { get; set; }

    public string UcakBilgi => $"{UcakKuyruk} {ModelAd}";
    public int KoltukSayisi => BusinessKoltuk + EkonomiKoltuk;
    public int SatilanBilet => SatilanBusiness + SatilanEkonomi;
    public int BosKoltuk => KoltukSayisi - SatilanBilet;
    public int BosBusiness => BusinessKoltuk - SatilanBusiness;
    public int BosEkonomi => EkonomiKoltuk - SatilanEkonomi;
    public bool Dolu => BosKoltuk <= 0;
    public bool IptalMi => Durum == SeferDurum.Iptal;
    public bool GecmisMi => KalkisZamani <= DateTime.Now;
    public DateTime VarisZamani => KalkisZamani.AddMinutes(SureDakika);
    public DateTime TahminiKalkis => KalkisZamani.AddMinutes(GecikmeDakika);
    public DateTime TahminiVaris => TahminiKalkis.AddMinutes(SureDakika);
    public double DolulukOrani => KoltukSayisi == 0 ? 0 : (double)SatilanBilet / KoltukSayisi;

    public int SinifBosKoltuk(string sinif) => sinif == BiletSinif.Business ? BosBusiness : BosEkonomi;
    public decimal FiyatOf(string paket) =>
        paket == Paket.Business ? BusinessFiyat : Math.Round(Fiyat * Paket.Getir(paket).Katsayi, 2);
}

// ======================= YOLCU VE BİLET =======================

public class Yolcu
{
    public int Id { get; set; }
    public string Tc { get; set; }
    public string AdSoyad { get; set; }
    public string Telefon { get; set; }
    public bool KaraListe { get; set; }
}

public class BiletDetay
{
    public int BiletId { get; set; }
    public string Pnr { get; set; }
    public string Sinif { get; set; }
    public string Paket { get; set; }
    public decimal Fiyat { get; set; }
    public int BagajHakki { get; set; }
    public string KoltukNo { get; set; }
    public string KabinBagaji { get; set; }
    public string Durum { get; set; }
    public decimal IadeTutari { get; set; }
    public bool CheckInYapildi { get; set; }
    public bool Bindi { get; set; }
    public decimal? BagajKg { get; set; }
    public decimal BagajUcret { get; set; }
    public string BagajEtiket { get; set; }

    public int YolcuId { get; set; }
    public string Tc { get; set; }
    public string AdSoyad { get; set; }
    public string Telefon { get; set; }
    public bool KaraListe { get; set; }

    public int SeferId { get; set; }
    public string SeferNo { get; set; }
    public DateTime KalkisZamani { get; set; }
    public string Kapi { get; set; }
    public string SeferDurumu { get; set; }
    public string KalkisKod { get; set; }
    public string KalkisSehir { get; set; }
    public string VarisKod { get; set; }
    public string VarisSehir { get; set; }
    public int BusinessKoltuk { get; set; }
    public int EkonomiKoltuk { get; set; }

    public int KoltukSayisi => BusinessKoltuk + EkonomiKoltuk;
    public bool BusinessMi => Sinif == BiletSinif.Business;
    public bool AktifMi => Durum == BiletDurum.Aktif;
    public bool SeferGecmisMi => KalkisZamani <= DateTime.Now;
    public DateTime KapiKapanis => KalkisZamani.AddMinutes(-20);
}

public static class BiletDurum
{
    public const string Aktif = "Aktif";
    public const string Iptal = "Iptal";
}
