using havayoluotomasyonu.Data;
using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;

namespace havayoluotomasyonu.Services;

// ---------------- Üye 4: Check-in ve koltuk ----------------
public class CheckInServisi
{
    private readonly BiletRepository _repo = new();
    public const int SiraBasinaKoltuk = FiloServisi.SiraBasinaKoltuk;
    public static readonly string Harfler = "ABCDEF";

    // PNR ile bileti bulur ve check-in yapılabilir mi diye kontrol eder
    public BiletDetay BiletBul(string pnr)
    {
        if (string.IsNullOrWhiteSpace(pnr))
            throw new IsKuraliHatasi("PNR girin (ör. AKEM1).");
        var b = _repo.PnrIleGetir(pnr) ?? throw new IsKuraliHatasi("Bu PNR ile bilet bulunamadı.");
        if (!b.AktifMi)
            throw new IsKuraliHatasi("Bu bilet iptal edilmiş, check-in yapılamaz.");
        if (b.SeferDurumu == SeferDurum.Iptal)
            throw new IsKuraliHatasi("Sefer iptal edilmiş, check-in yapılamaz.");
        if (b.KaraListe)
            throw new IsKuraliHatasi("Yolcu kara listede, check-in yapılamaz.");
        if (b.SeferDurumu != SeferDurum.Planlandi || b.SeferGecmisMi)
            throw new IsKuraliHatasi("Bu seferin check-in'i kapanmış (boarding başlamış veya kalkış geçmiş).");
        if ((b.KalkisZamani - DateTime.Now).TotalMinutes < CheckInKapanisDk)
            throw new IsKuraliHatasi($"Check-in kalkıştan {CheckInKapanisDk} dakika önce kapanır.");
        return b;
    }

    public const int CheckInKapanisDk = 45;
    public const int MaxBagajKg = 32;   // tek parça bagaj üst sınırı

    // Fazla bagaj ücreti: hakkı aşan her kg için sabit ücret
    public static decimal FazlaBagajUcreti(BiletDetay b, decimal kg) =>
        Math.Max(0, kg - b.BagajHakki) * Paket.FazlaBagajKgUcreti;

    public HashSet<string> DoluKoltuklar(BiletDetay b) => _repo.DoluKoltuklar(b.SeferId, b.BiletId);

    // Business sıraları önde: 1. sıradan başlar. Ekonomi sıraları business'tan sonra gelir.
    public static int BusinessSiraSayisi(BiletDetay b) => b.BusinessKoltuk / SiraBasinaKoltuk;
    public static bool BusinessSirasiMi(BiletDetay b, int sira) => sira <= BusinessSiraSayisi(b);

    // "12C" → 12
    public static int SiraNo(string koltukNo) => int.Parse(koltukNo[..^1]);

    // Yolcu sadece kendi sınıfının sıralarından koltuk seçebilir.
    public static bool KoltukSinifaUygun(BiletDetay b, string koltukNo) =>
        BusinessSirasiMi(b, SiraNo(koltukNo)) == b.BusinessMi;

    public void CheckInYap(BiletDetay b, string koltukNo, string kabinBagaji, decimal bagajKg)
    {
        if (string.IsNullOrEmpty(koltukNo))
            throw new IsKuraliHatasi("Koltuk seçin.");
        if (bagajKg < 0 || bagajKg > MaxBagajKg)
            throw new IsKuraliHatasi($"Tek parça bagaj en fazla {MaxBagajKg} kg olabilir.");
        if (!KoltukSinifaUygun(b, koltukNo))
            throw new IsKuraliHatasi(b.BusinessMi
                ? "Business bileti olan yolcu sadece business sıralarından koltuk seçebilir."
                : "Ekonomi bileti olan yolcu business sıralarından koltuk seçemez.");
        if (DoluKoltuklar(b).Contains(koltukNo))
            throw new IsKuraliHatasi("Bu koltuk dolu, başka koltuk seçin.");
        decimal ucret = FazlaBagajUcreti(b, bagajKg);
        _repo.CheckIn(b.BiletId, koltukNo, kabinBagaji, bagajKg, ucret);
        b.KoltukNo = koltukNo;
        b.KabinBagaji = kabinBagaji;
        b.CheckInYapildi = true;
        b.BagajKg = bagajKg > 0 ? bagajKg : null;
        b.BagajUcret = ucret;
    }
}
