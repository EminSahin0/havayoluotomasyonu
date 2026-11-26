using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using Npgsql;

namespace havayoluotomasyonu.Data;

public class SeferRepository
{
    // Sefer + havalimanları + uçak/model + sınıf başına satış + check-in/biniş
    private const string SeferSorgusu = @"
        SELECT s.id, s.sefer_no, s.program_id, s.kalkis_id, s.varis_id, s.ucak_id, s.kalkis_zamani, s.sure_dakika,
               s.kapi, s.fiyat, s.business_fiyat, s.durum, s.gecikme_dakika, s.rotar_kodu, s.rotar_aciklama,
               s.gercek_kalkis, s.gercek_inis,
               k.kod, k.sehir, v.kod, v.sehir, u.kuyruk_no, u.durum, m.id, mk.ad || ' ' || m.ad,
               m.business_koltuk, m.ekonomi_koltuk, m.min_kabin_memuru,
               COALESCE(bt.bus, 0), COALESCE(bt.eko, 0), COALESCE(bt.ci, 0), COALESCE(bt.bin, 0)
        FROM sefer s
        JOIN havalimani k ON k.id = s.kalkis_id
        JOIN havalimani v ON v.id = s.varis_id
        JOIN ucak u ON u.id = s.ucak_id
        JOIN ucak_model m ON m.id = u.model_id
        JOIN ucak_marka mk ON mk.id = m.marka_id
        LEFT JOIN LATERAL (
            SELECT count(*) FILTER (WHERE b.sinif = 'Business') AS bus,
                   count(*) FILTER (WHERE b.sinif = 'Ekonomi') AS eko,
                   count(*) FILTER (WHERE b.check_in_yapildi) AS ci,
                   count(*) FILTER (WHERE b.bindi) AS bin
            FROM bilet b WHERE b.sefer_id = s.id AND b.durum = 'Aktif') bt ON TRUE";

    // [bas, bit) aralığında kalkan seferler
    public List<Sefer> Listele(DateTime bas, DateTime bit)
    {
        var liste = new List<Sefer>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(SeferSorgusu +
            " WHERE s.kalkis_zamani >= @bas AND s.kalkis_zamani < @bit ORDER BY s.kalkis_zamani, s.sefer_no", bag);
        cmd.Parameters.AddWithValue("bas", bas);
        cmd.Parameters.AddWithValue("bit", bit);
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) liste.Add(Oku(dr));
        return liste;
    }

    public Sefer Getir(int id)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(SeferSorgusu + " WHERE s.id = @id", bag);
        cmd.Parameters.AddWithValue("id", id);
        using var dr = cmd.ExecuteReader();
        return dr.Read() ? Oku(dr) : null;
    }

    // Sefer numarası tarih başına tekildir (AK101 her gün uçar)
    public bool SeferNoVarMi(string seferNo, DateTime gun)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            "SELECT COUNT(*) FROM sefer WHERE sefer_no = @no AND kalkis_zamani::date = @gun", bag);
        cmd.Parameters.AddWithValue("no", seferNo);
        cmd.Parameters.AddWithValue("gun", DateOnly.FromDateTime(gun));
        return (long)cmd.ExecuteScalar() > 0;
    }

    // Uçağın, [kalkış, varış] aralığıyla kesişen başka bir seferi var mı?
    // İki aralık şu durumda çakışır: A başlangıcı < B bitişi VE A bitişi > B başlangıcı.
    // İptal edilmiş seferler uçağı meşgul etmez.
    public string CakisanSeferNo(int ucakId, DateTime kalkis, int sureDakika, int haricSeferId = 0)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT sefer_no FROM sefer
              WHERE ucak_id = @ucak AND durum <> 'Iptal' AND id <> @haric
                AND kalkis_zamani < @bitis
                AND kalkis_zamani + sure_dakika * INTERVAL '1 minute' > @baslangic
              LIMIT 1", bag);
        cmd.Parameters.AddWithValue("ucak", ucakId);
        cmd.Parameters.AddWithValue("haric", haricSeferId);
        cmd.Parameters.AddWithValue("baslangic", kalkis);
        cmd.Parameters.AddWithValue("bitis", kalkis.AddMinutes(sureDakika));
        return cmd.ExecuteScalar() as string;
    }

    public int Ekle(Sefer s)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"INSERT INTO sefer (sefer_no, program_id, kalkis_id, varis_id, ucak_id, kalkis_zamani, sure_dakika, kapi, fiyat, business_fiyat)
              VALUES (@no, @prog, @kalkis, @varis, @ucak, @zaman, @sure, @kapi, @fiyat, @busFiyat) RETURNING id", bag);
        cmd.Parameters.AddWithValue("no", s.SeferNo);
        cmd.Parameters.AddWithValue("prog", (object)s.ProgramId ?? DBNull.Value);
        cmd.Parameters.AddWithValue("kalkis", s.KalkisId);
        cmd.Parameters.AddWithValue("varis", s.VarisId);
        cmd.Parameters.AddWithValue("ucak", s.UcakId);
        cmd.Parameters.AddWithValue("zaman", s.KalkisZamani);
        cmd.Parameters.AddWithValue("sure", s.SureDakika);
        cmd.Parameters.AddWithValue("kapi", s.Kapi);
        cmd.Parameters.AddWithValue("fiyat", s.Fiyat);
        cmd.Parameters.AddWithValue("busFiyat", s.BusinessFiyat);
        return (int)cmd.ExecuteScalar();
    }

    private static Sefer Oku(NpgsqlDataReader dr) => new Sefer
    {
        Id = dr.GetInt32(0),
        SeferNo = dr.GetString(1),
        ProgramId = dr.IsDBNull(2) ? null : dr.GetInt32(2),
        KalkisId = dr.GetInt32(3),
        VarisId = dr.GetInt32(4),
        UcakId = dr.GetInt32(5),
        KalkisZamani = dr.GetDateTime(6),
        SureDakika = dr.GetInt32(7),
        Kapi = dr.GetString(8),
        Fiyat = dr.GetDecimal(9),
        BusinessFiyat = dr.GetDecimal(10),
        Durum = dr.GetString(11),
        GecikmeDakika = dr.GetInt32(12),
        RotarKodu = dr.IsDBNull(13) ? null : dr.GetString(13),
        RotarAciklama = dr.GetString(14),
        GercekKalkis = dr.IsDBNull(15) ? null : dr.GetDateTime(15),
        GercekInis = dr.IsDBNull(16) ? null : dr.GetDateTime(16),
        KalkisKod = dr.GetString(17).Trim(),
        KalkisSehir = dr.GetString(18),
        VarisKod = dr.GetString(19).Trim(),
        VarisSehir = dr.GetString(20),
        UcakKuyruk = dr.GetString(21),
        UcakDurumu = dr.GetString(22),
        ModelId = dr.GetInt32(23),
        ModelAd = dr.GetString(24),
        BusinessKoltuk = dr.GetInt32(25),
        EkonomiKoltuk = dr.GetInt32(26),
        MinKabin = dr.GetInt32(27),
        SatilanBusiness = (int)dr.GetInt64(28),
        SatilanEkonomi = (int)dr.GetInt64(29),
        CheckInSayisi = (int)dr.GetInt64(30),
        BinenSayisi = (int)dr.GetInt64(31)
    };
}

public class HavalimaniRepository
{
    public List<Havalimani> Listele()
    {
        var liste = new List<Havalimani>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("SELECT id, kod, ad, sehir, ulke FROM havalimani ORDER BY ulke <> 'Türkiye', sehir", bag);
        using var dr = cmd.ExecuteReader();
        while (dr.Read())
            liste.Add(new Havalimani
            {
                Id = dr.GetInt32(0), Kod = dr.GetString(1).Trim(), Ad = dr.GetString(2),
                Sehir = dr.GetString(3), Ulke = dr.GetString(4)
            });
        return liste;
    }
}
