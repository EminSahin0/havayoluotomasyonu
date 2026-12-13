namespace proje;

internal sealed record Bilet(string Pnr, string Sefer, string Yolcu, string? Musteri, string KimlikNo, string Telefon, string Eposta, string Paket)
{
    public string? Koltuk { get; set; }
    public bool Bindi { get; set; }
    public decimal BagajKg { get; set; }
    public int BagajHakki => Paket switch { "Eco" => 20, "Flex" => 25, "Business" => 30, _ => 0 };
    public decimal FazlaBagajUcreti => Math.Max(0, BagajKg - BagajHakki) * 150;
    public bool IptalEdildi { get; set; }
    public bool BoardingBasladi => BoardingSeferleri.Contains(Sefer);
    public static HashSet<string> BoardingSeferleri { get; } = new();
    public static List<Bilet> Kayitlar { get; } = new();

    public static Bilet Olustur(string sefer, string yolcu, string? musteri, string kimlikNo, string telefon, string eposta, string paket)
    {
        string pnr;
        do
        {
            pnr = "AKEM" + Guid.NewGuid().ToString("N")[..8].ToUpperInvariant();
        }
        while (Kayitlar.Any(b => b.Pnr == pnr));

        var bilet = new Bilet(pnr, sefer, yolcu, musteri, kimlikNo, telefon, eposta, paket);
        Kayitlar.Add(bilet);
        return bilet;
    }
}
