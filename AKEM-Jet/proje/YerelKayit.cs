using System.Text.Json;

namespace proje;

internal static class YerelKayit
{
    private static readonly string Konum = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AKEM-Jet", "kayitlar.json");

    private sealed record Veri(
        List<Bilet> Biletler,
        HashSet<string> Boarding,
        HashSet<string> Kalkan,
        HashSet<string> Inen,
        HashSet<string> Iptal,
        Dictionary<string, int> Rotarlar,
        HashSet<string> KaraListe,
        Dictionary<string, List<string[]>> EkranKayitlari,
        Dictionary<string, EkEkranlar.BakimDurumu> Bakim,
        Dictionary<string, string> FiloDurumlari,
        string[] Sefler);

    internal static bool Yukle()
    {
        if (!File.Exists(Konum)) return true;
        try
        {
            var veri = JsonSerializer.Deserialize<Veri>(File.ReadAllText(Konum))
                ?? throw new JsonException();
            Bilet.Kayitlar.AddRange(veri.Biletler);
            Bilet.BoardingSeferleri.UnionWith(veri.Boarding);
            EkEkranlar.KalkanSeferler.UnionWith(veri.Kalkan);
            EkEkranlar.InenSeferler.UnionWith(veri.Inen);
            EkEkranlar.IptalSeferler.UnionWith(veri.Iptal);
            EkEkranlar.KaraListe.UnionWith(veri.KaraListe);
            foreach (var (kod, dakika) in veri.Rotarlar) EkEkranlar.Rotarlar[kod] = dakika;
            foreach (var (ad, kayit) in veri.EkranKayitlari) EkEkranlar.Kayitlar[ad] = kayit;
            foreach (var (kuyruk, bakim) in veri.Bakim) EkEkranlar.BakimKayitlari[kuyruk] = bakim;
            foreach (var (kuyruk, durum) in veri.FiloDurumlari) ucfilo.Durumlar[kuyruk] = durum;
            foreach (string sef in veri.Sefler) Hesap.SefYap(sef);
            return true;
        }
        catch (Exception hata) when (hata is IOException or UnauthorizedAccessException or JsonException)
        {
            MessageBox.Show($"Yerel kayıt açılamadı.\n{hata.Message}", "AKEM Jet");
            return false;
        }
    }

    internal static void Kaydet()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Konum)!);
            var veri = new Veri(Bilet.Kayitlar, Bilet.BoardingSeferleri, EkEkranlar.KalkanSeferler,
                EkEkranlar.InenSeferler, EkEkranlar.IptalSeferler, EkEkranlar.Rotarlar, EkEkranlar.KaraListe,
                EkEkranlar.Kayitlar, EkEkranlar.BakimKayitlari, ucfilo.Durumlar,
                Hesap.Calisanlar.Where(h => h.Sef).Select(h => h.Ad).ToArray());
            string gecici = Konum + ".tmp";
            File.WriteAllText(gecici, JsonSerializer.Serialize(veri));
            File.Move(gecici, Konum, overwrite: true);
        }
        catch (Exception hata) when (hata is IOException or UnauthorizedAccessException)
        {
            MessageBox.Show($"Yerel kayıt yazılamadı.\n{hata.Message}", "AKEM Jet");
        }
    }
}
