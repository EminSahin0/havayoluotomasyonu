namespace proje;

internal sealed record Bilet(int Id, string Pnr, string Sefer, string Yolcu, string? Musteri, string KimlikNo, string Telefon, string Paket)
{
    public string? Koltuk { get; set; }
    public bool Bindi { get; set; }
    public decimal BagajKg { get; set; }
    public int BagajHakki => Paket switch { "Eco" => 20, "Flex" => 25, "Business" => 30, _ => 0 };
    public decimal FazlaBagajUcreti => Math.Max(0, BagajKg - BagajHakki) * 150;
    public bool IptalEdildi { get; set; }
    public string SeferVtDurumu { get; init; } = "Planlandi";
    public bool BoardingBasladi => SeferVtDurumu != "Planlandi";
    // Boarding başladıysa ya da kalkış saati geçtiyse koltuk, bagaj ve iptal işlemi yapılamaz
    public bool IslemeKapali => BoardingBasladi || Kalkis <= DateTime.Now;

    // Bilet görselindeki uçuş ve havalimanı bilgileri
    public string SeferNo { get; init; } = "";
    public string KalkisKod { get; init; } = "";
    public string KalkisSehir { get; init; } = "";
    public string KalkisAd { get; init; } = "";
    public string VarisKod { get; init; } = "";
    public string VarisSehir { get; init; } = "";
    public string VarisAd { get; init; } = "";
    public DateTime Kalkis { get; init; }
    public DateTime Inis { get; init; }
    public string Kapi { get; init; } = "";
    public string Ucak { get; init; } = "";

    public string DurumMetni => IptalEdildi ? "İptal" : Bindi ? "Uçtu / bindi"
        : SeferVtDurumu is "Kalkti" or "Indi" || Kalkis <= DateTime.Now ? "Uçuş kapandı"
        : Koltuk is null ? "Check-in bekliyor" : "Check-in yapıldı";

    private const string Sorgu = """
        select b.id, b.pnr, s.sefer_no || ' ' || to_char(s.kalkis_zamani, 'DD.MM'), y.ad_soyad, b.satin_alan,
               coz(y.tc), coz(y.telefon), b.paket, b.koltuk_no, b.bindi,
               coalesce((select g.agirlik from bagaj g where g.bilet_id = b.id), 0),
               b.durum = 'Iptal', s.durum,
               s.sefer_no, k.kod, k.sehir, k.ad, v.kod, v.sehir, v.ad,
               s.kalkis_zamani + make_interval(mins => s.gecikme_dakika),
               s.kalkis_zamani + make_interval(mins => s.gecikme_dakika + s.sure_dakika), s.kapi, u.kuyruk_no
        from bilet b
        join yolcu y on y.id = b.yolcu_id
        join sefer s on s.id = b.sefer_id
        join havalimani k on k.id = s.kalkis_id
        join havalimani v on v.id = s.varis_id
        join ucak u on u.id = s.ucak_id
        """;

    private static Bilet Donustur(object[] s) =>
        new((int)s[0], (string)s[1], (string)s[2], (string)s[3], s[4] as string,
            ((string)s[5]).Trim(), (string)s[6], (string)s[7])
        {
            Koltuk = s[8] as string,
            Bindi = (bool)s[9],
            BagajKg = (decimal)s[10],
            IptalEdildi = (bool)s[11],
            SeferVtDurumu = (string)s[12],
            SeferNo = (string)s[13],
            KalkisKod = (string)s[14], KalkisSehir = (string)s[15], KalkisAd = (string)s[16],
            VarisKod = (string)s[17], VarisSehir = (string)s[18], VarisAd = (string)s[19],
            Kalkis = (DateTime)s[20], Inis = (DateTime)s[21], Kapi = (string)s[22], Ucak = (string)s[23]
        };

    public static Bilet? Bul(string pnr) =>
        Veritabani.Oku(Sorgu + " where upper(b.pnr) = upper(@pnr)", ("pnr", pnr.Trim()))
            .Select(Donustur).FirstOrDefault();

    public static List<Bilet> MusteriBiletleri(string musteri) =>
        Veritabani.Oku(Sorgu + " where b.satin_alan = @musteri order by s.kalkis_zamani desc", ("musteri", musteri))
            .Select(Donustur).ToList();

    public static HashSet<string> DoluKoltuklar(Bilet bilet) =>
        Veritabani.Oku("""
            select koltuk_no from bilet
            where sefer_id = (select sefer_id from bilet where id = @id)
              and id <> @id and durum = 'Aktif' and koltuk_no is not null
            """, ("id", bilet.Id))
            .Select(s => (string)s[0]).ToHashSet();

    public static Bilet Olustur(int seferId, string yolcu, string? musteri, string kimlikNo, string telefon, string paket)
    {
        int bagajHakki = paket switch { "Eco" => 20, "Flex" => 25, "Business" => 30, _ => 0 };
        var satir = Veritabani.Oku("""
            with y as (
                insert into yolcu (tc, ad_soyad, telefon) values (tc_sifrele(@tc), @ad, sifrele(@telefon))
                on conflict (tc) do update set ad_soyad = excluded.ad_soyad, telefon = excluded.telefon
                returning id)
            insert into bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki, satin_alan)
            select s.id, y.id,
                   case when @paket = 'Business' then 'Business' else 'Ekonomi' end, @paket,
                   case when @paket = 'Business' then s.business_fiyat else s.fiyat end,
                   @hakki, @musteri
            from sefer s cross join y
            where s.id = @sefer
            returning pnr
            """, ("tc", kimlikNo), ("ad", yolcu), ("telefon", telefon), ("paket", paket),
            ("hakki", bagajHakki), ("musteri", (object?)musteri ?? DBNull.Value), ("sefer", seferId));
        return Bul((string)satir[0][0])!;
    }

    public void KoltukKaydet(string koltuk)
    {
        Veritabani.Calistir("update bilet set koltuk_no = @koltuk, check_in_yapildi = true where id = @id",
            ("koltuk", koltuk), ("id", Id));
        Koltuk = koltuk;
    }

    public void BagajKaydet(decimal kg)
    {
        if (kg > 0)
            Veritabani.Calistir("""
                insert into bagaj (bilet_id, agirlik, ucret) values (@id, @kg, @ucret)
                on conflict (bilet_id) do update set agirlik = excluded.agirlik, ucret = excluded.ucret
                """, ("id", Id), ("kg", kg), ("ucret", Math.Max(0, kg - BagajHakki) * 150));
        else
            Veritabani.Calistir("delete from bagaj where bilet_id = @id", ("id", Id));
        BagajKg = kg;
    }

    public void Bindir()
    {
        Veritabani.Calistir("update bilet set bindi = true where id = @id", ("id", Id));
        Bindi = true;
    }

    public void IptalEt()
    {
        Veritabani.Calistir("""
            update bilet set durum = 'Iptal', koltuk_no = null, check_in_yapildi = false, iptal_zamani = now(),
                   iade_tutari = case when paket in ('Flex', 'Business') then fiyat else 0 end
            where id = @id
            """, ("id", Id));
        IptalEdildi = true;
        Koltuk = null;
    }

    public Bilet YolcuGuncelle(string ad, string telefon)
    {
        Veritabani.Calistir("update yolcu set ad_soyad = @ad, telefon = sifrele(@telefon) where tc = tc_sifrele(@tc)",
            ("ad", ad), ("telefon", telefon), ("tc", KimlikNo));
        return this with { Yolcu = ad, Telefon = telefon };
    }
}