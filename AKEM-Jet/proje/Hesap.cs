namespace proje;

internal enum HesapTuru { Admin, Calisan, Musteri }
internal record Hesap(string Ad, string AdSoyad, HesapTuru Tur, string Departman, bool Sef = false)
{
    public static Hesap? Dogrula(string ad, string sifre)
    {
        var hesap = hesaplar.FirstOrDefault(h => string.Equals(h.Ad, ad.Trim(), StringComparison.OrdinalIgnoreCase));
        return hesap is not null && sifre == (hesap.Tur switch
        {
            HesapTuru.Admin => "admin123",
            HesapTuru.Musteri => "musteri123",
            _ => "calisan123"
        }) ? hesap : null;
    }

    internal static IEnumerable<Hesap> Calisanlar =>
        hesaplar.Where(h => h.Tur == HesapTuru.Calisan);

    internal static void SefYap(string kullaniciAdi)
    {
        var secilen = Calisanlar.FirstOrDefault(h => h.Ad == kullaniciAdi);
        if (secilen is null) return;
        for (int i = 0; i < hesaplar.Length; i++)
        {
            var hesap = hesaplar[i];
            if (hesap.Tur == HesapTuru.Calisan && hesap.Departman == secilen.Departman)
                hesaplar[i] = hesap with { Sef = hesap.Ad == kullaniciAdi };
        }
    }

    private static readonly Hesap[] hesaplar =
    [
        new("admin", "Kemal Aydın", HesapTuru.Admin, "Genel Müdür"),
        new("operasyon", "Serkan Yıldız", HesapTuru.Calisan, "Uçuş Operasyonları", true),
        new("emre", "Emre Şahin", HesapTuru.Calisan, "Uçuş Operasyonları"),
        new("baspilot", "Murat Koç", HesapTuru.Calisan, "Uçuş Ekibi", true),
        new("ahmet.arslan", "Ahmet Arslan", HesapTuru.Calisan, "Uçuş Ekibi"),
        new("elif.yurt", "Elif Yurt", HesapTuru.Calisan, "Uçuş Ekibi"),
        new("kabinsef", "Derya Aksoy", HesapTuru.Calisan, "Kabin Ekibi", true),
        new("seda.ay", "Seda Ay", HesapTuru.Calisan, "Kabin Ekibi"),
        new("pinar.gok", "Pınar Gök", HesapTuru.Calisan, "Kabin Ekibi"),
        new("bakimsef", "Hakan Çelik", HesapTuru.Calisan, "Bakım", true),
        new("yusuf", "Yusuf Tan", HesapTuru.Calisan, "Bakım"),
        new("satissef", "Burak Öz", HesapTuru.Calisan, "Satış", true),
        new("ayse", "Ayşe Yılmaz", HesapTuru.Calisan, "Satış"),
        new("havalimanisef", "Selin Kurt", HesapTuru.Calisan, "Havalimanı", true),
        new("mehmet", "Mehmet Kaya", HesapTuru.Calisan, "Havalimanı"),
        new("zeynep", "Zeynep Demir", HesapTuru.Calisan, "Havalimanı"),
        new("iksef", "Gamze Tunç", HesapTuru.Calisan, "İnsan Kaynakları", true),
        new("musteri", "Deniz Kaya", HesapTuru.Musteri, "Müşteri")
    ];
}
