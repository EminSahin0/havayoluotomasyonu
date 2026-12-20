using Npgsql;

namespace proje;

internal enum HesapTuru { Admin, Calisan, Musteri }
internal record Hesap(string Ad, string AdSoyad, HesapTuru Tur, string Departman, bool Sef = false)
{
    // Müşteri girişi için veritabanında tablo yok, şimdilik kodda kalıyor
    private static readonly Hesap musteri = new("musteri", "Deniz Kaya", HesapTuru.Musteri, "Müşteri");

    // Veritabanındaki departman kodları -> ekranların kullandığı adlar
    private static readonly Dictionary<string, string> departmanAdlari = new()
    {
        ["YONETIM"] = "Genel Müdür",
        ["OPERASYON"] = "Uçuş Operasyonları",
        ["UCUS"] = "Uçuş Ekibi",
        ["KABIN"] = "Kabin Ekibi",
        ["BAKIM"] = "Bakım",
        ["HAVALIMANI"] = "Havalimanı",
        ["SATIS"] = "Satış",
        ["GELIR"] = "Gelir Yönetimi",
        ["IK"] = "İnsan Kaynakları"
    };

    private const string HesapSorgusu = """
        select k.kullanici_adi, c.ad_soyad, d.kod, d.ad, d.sef_id = c.id as sef, k.sifre_hash
        from kullanici k
        join calisan c on c.id = k.calisan_id
        join departman d on d.id = c.departman_id
        where k.aktif and c.durum = 'Aktif'
        """;


    private const string CalisanSorgusu = """
    select coalesce(k.kullanici_adi, c.id::text), c.ad_soyad, d.kod, d.ad, d.sef_id = c.id as sef
    from calisan c
    join departman d on d.id = c.departman_id
    left join kullanici k on k.calisan_id = c.id and k.aktif
    where c.durum = 'Aktif'
    """;

    private static List<Hesap>? hesaplar;

    public static Hesap? Dogrula(string ad, string sifre)
    {
        ad = ad.Trim();
        if (string.Equals(ad, musteri.Ad, StringComparison.OrdinalIgnoreCase))
            return sifre == "musteri123" ? musteri : null;

        using var baglanti = Veritabani.Ac();
        using var komut = new NpgsqlCommand(HesapSorgusu + " and lower(k.kullanici_adi) = lower(@ad)", baglanti);
        komut.Parameters.AddWithValue("ad", ad);
        using var okuyucu = komut.ExecuteReader();
        if (!okuyucu.Read() || !BCrypt.Net.BCrypt.Verify(sifre, okuyucu.GetString(5))) return null;

        var hesap = Oku(okuyucu);
        hesaplar = null;
        return hesap;
    }

    // Giriş yapan hesabın calisan tablosundaki id'si (müşteri için 0)
    internal int CalisanId => calisanId ??= Veritabani.Deger<int>("""
        select c.id from calisan c left join kullanici k on k.calisan_id = c.id
        where coalesce(k.kullanici_adi, c.id::text) = @ad
        """, ("ad", Ad));
    private int? calisanId;

    internal static IEnumerable<Hesap> Calisanlar =>
        Hepsi().Where(h => h.Tur == HesapTuru.Calisan);

    // Yeni çalışan eklenince listenin veritabanından tekrar okunması için
    internal static void Yenile() => hesaplar = null;

    internal static void SefYap(string kullaniciAdi)
    {
        using var baglanti = Veritabani.Ac();
        using var komut = new NpgsqlCommand("""
    update departman d set sef_id = c.id
    from calisan c left join kullanici k on k.calisan_id = c.id
    where coalesce(k.kullanici_adi, c.id::text) = @ad and d.id = c.departman_id
    """, baglanti);
        komut.Parameters.AddWithValue("ad", kullaniciAdi);
        komut.ExecuteNonQuery();
        hesaplar = null;
    }

    private static List<Hesap> Hepsi()
    {
        if (hesaplar is not null) return hesaplar;
        using var baglanti = Veritabani.Ac();
        using var komut = new NpgsqlCommand(CalisanSorgusu, baglanti);
        using var okuyucu = komut.ExecuteReader();
        var liste = new List<Hesap>();
        while (okuyucu.Read()) liste.Add(Oku(okuyucu));
        return hesaplar = liste;
    }

    private static Hesap Oku(NpgsqlDataReader okuyucu)
    {
        string kod = okuyucu.GetString(2);
        bool sef = !okuyucu.IsDBNull(4) && okuyucu.GetBoolean(4);
        return new Hesap(
            okuyucu.GetString(0),
            okuyucu.GetString(1),
            kod == "YONETIM" ? HesapTuru.Admin : HesapTuru.Calisan,
            departmanAdlari.GetValueOrDefault(kod, okuyucu.GetString(3)),
            sef);
    }
}