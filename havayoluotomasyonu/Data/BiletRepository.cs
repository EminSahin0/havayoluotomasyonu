using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using Npgsql;

namespace havayoluotomasyonu.Data;

public class BiletRepository
{
    private const string DetaySorgusu = @"
        SELECT b.id, b.pnr, b.sinif, b.paket, b.fiyat, b.bagaj_hakki, b.koltuk_no, b.kabin_bagaji, b.durum,
               b.iade_tutari, b.check_in_yapildi, b.bindi, g.agirlik, COALESCE(g.ucret, 0), g.etiket_no,
               y.id, y.tc, y.ad_soyad, y.telefon, y.kara_liste,
               s.id, s.sefer_no, s.kalkis_zamani, s.kapi, s.durum,
               k.kod, k.sehir, v.kod, v.sehir, m.business_koltuk, m.ekonomi_koltuk
        FROM bilet b
        JOIN yolcu y ON y.id = b.yolcu_id
        JOIN sefer s ON s.id = b.sefer_id
        JOIN havalimani k ON k.id = s.kalkis_id
        JOIN havalimani v ON v.id = s.varis_id
        JOIN ucak u ON u.id = s.ucak_id
        JOIN ucak_model m ON m.id = u.model_id
        LEFT JOIN bagaj g ON g.bilet_id = b.id";

    // Bilet satışı tek transaction'da: sefer satırı kilitlenir, kapasite ve fiyat oradan okunur,
    // yolcu yoksa oluşturulur, bilet yazılır. Ya hepsi olur ya hiçbiri;
    // böylece aynı anda iki satış temsilcisi son koltuğu satamaz.
    public string Sat(int seferId, PaketTanim paket, string tc, string adSoyad, string telefon)
    {
        using var bag = Veritabani.BaglantiAc();
        using var tx = bag.BeginTransaction();

        // 1) Sefer satırını kilitle (FOR UPDATE: başka satış bu transaction bitene kadar bekler)
        decimal fiyat;
        using (var cmd = new NpgsqlCommand(
            @"SELECT CASE WHEN @sinif = 'Business' THEN m.business_koltuk ELSE m.ekonomi_koltuk END,
                     (SELECT COUNT(*) FROM bilet b WHERE b.sefer_id = s.id AND b.durum = 'Aktif' AND b.sinif = @sinif),
                     CASE WHEN @sinif = 'Business' THEN s.business_fiyat ELSE round(s.fiyat * @katsayi, 2) END,
                     s.durum
              FROM sefer s
              JOIN ucak u ON u.id = s.ucak_id
              JOIN ucak_model m ON m.id = u.model_id
              WHERE s.id = @sefer
              FOR UPDATE OF s", bag, tx))
        {
            cmd.Parameters.AddWithValue("sefer", seferId);
            cmd.Parameters.AddWithValue("sinif", paket.Sinif);
            cmd.Parameters.AddWithValue("katsayi", paket.Katsayi);
            using var dr = cmd.ExecuteReader();
            dr.Read();
            if (dr.GetString(3) != SeferDurum.Planlandi)
                throw new IsKuraliHatasi("Bu sefer satışa kapalı (boarding başlamış, kalkmış veya iptal edilmiş).");
            if (dr.GetInt64(1) >= dr.GetInt32(0))
                throw new IsKuraliHatasi($"Bu seferde boş {paket.Sinif.ToLower()} koltuk kalmadı.");
            fiyat = dr.GetDecimal(2);
        }

        // 2) Yolcu varsa onu kullan, yoksa yeni yolcu oluştur (TC tekildir)
        int yolcuId;
        using (var cmd = new NpgsqlCommand("SELECT id FROM yolcu WHERE tc = @tc", bag, tx))
        {
            cmd.Parameters.AddWithValue("tc", tc);
            var sonuc = cmd.ExecuteScalar();
            if (sonuc != null) yolcuId = (int)sonuc;
            else
            {
                using var ekle = new NpgsqlCommand(
                    "INSERT INTO yolcu (tc, ad_soyad, telefon) VALUES (@tc, @ad, @tel) RETURNING id", bag, tx);
                ekle.Parameters.AddWithValue("tc", tc);
                ekle.Parameters.AddWithValue("ad", adSoyad);
                ekle.Parameters.AddWithValue("tel", telefon);
                yolcuId = (int)ekle.ExecuteScalar();
            }
        }

        // 3) Aynı yolcunun bu seferde aktif bileti var mı?
        using (var cmd = new NpgsqlCommand(
            "SELECT pnr FROM bilet WHERE sefer_id = @s AND yolcu_id = @y AND durum = 'Aktif'", bag, tx))
        {
            cmd.Parameters.AddWithValue("s", seferId);
            cmd.Parameters.AddWithValue("y", yolcuId);
            if (cmd.ExecuteScalar() is string mevcutPnr)
                throw new IsKuraliHatasi($"Bu yolcunun bu seferde zaten aktif bileti var (PNR: {mevcutPnr}).");
        }

        // 4) Bileti oluştur. PNR veritabanında üretilir (AKEM + sayaç).
        string pnr;
        using (var cmd = new NpgsqlCommand(
            @"INSERT INTO bilet (sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki)
              VALUES (@s, @y, @sinif, @paket, @fiyat, @bagaj) RETURNING pnr", bag, tx))
        {
            cmd.Parameters.AddWithValue("s", seferId);
            cmd.Parameters.AddWithValue("y", yolcuId);
            cmd.Parameters.AddWithValue("sinif", paket.Sinif);
            cmd.Parameters.AddWithValue("paket", paket.Ad);
            cmd.Parameters.AddWithValue("fiyat", fiyat);
            cmd.Parameters.AddWithValue("bagaj", paket.BagajKg);
            pnr = (string)cmd.ExecuteScalar();
        }

        tx.Commit();
        return pnr;
    }

    // pnrFiltre boşsa son 300 bilet, doluysa PNR'ı veya TC'si filtreyle başlayanlar
    public List<BiletDetay> Listele(string filtre)
    {
        var liste = new List<BiletDetay>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            DetaySorgusu + " WHERE b.pnr ILIKE @desen OR y.tc LIKE @desen ORDER BY b.id DESC LIMIT 300", bag);
        cmd.Parameters.AddWithValue("desen", (filtre ?? "").Trim() + "%");
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) liste.Add(Oku(dr));
        return liste;
    }

    public BiletDetay PnrIleGetir(string pnr)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(DetaySorgusu + " WHERE UPPER(b.pnr) = UPPER(@pnr)", bag);
        cmd.Parameters.AddWithValue("pnr", (pnr ?? "").Trim());
        using var dr = cmd.ExecuteReader();
        return dr.Read() ? Oku(dr) : null;
    }

    public void Iptal(int biletId, decimal iadeTutari)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            "UPDATE bilet SET durum = 'Iptal', iade_tutari = @iade, iptal_zamani = now() WHERE id = @id", bag);
        cmd.Parameters.AddWithValue("iade", iadeTutari);
        cmd.Parameters.AddWithValue("id", biletId);
        cmd.ExecuteNonQuery();
    }

    public HashSet<string> DoluKoltuklar(int seferId, int haricBiletId)
    {
        var dolu = new HashSet<string>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT koltuk_no FROM bilet
              WHERE sefer_id = @s AND durum = 'Aktif' AND koltuk_no IS NOT NULL AND id <> @haric", bag);
        cmd.Parameters.AddWithValue("s", seferId);
        cmd.Parameters.AddWithValue("haric", haricBiletId);
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) dolu.Add(dr.GetString(0));
        return dolu;
    }

    // Check-in: koltuk + kabin bagajı + (varsa) bagaj kaydı tek transaction'da
    public void CheckIn(int biletId, string koltukNo, string kabinBagaji, decimal bagajKg, decimal bagajUcret)
    {
        using var bag = Veritabani.BaglantiAc();
        using var tx = bag.BeginTransaction();
        using (var cmd = new NpgsqlCommand(
            @"UPDATE bilet SET koltuk_no = @k, kabin_bagaji = @kb, check_in_yapildi = TRUE WHERE id = @id", bag, tx))
        {
            cmd.Parameters.AddWithValue("k", koltukNo);
            cmd.Parameters.AddWithValue("kb", kabinBagaji);
            cmd.Parameters.AddWithValue("id", biletId);
            try { cmd.ExecuteNonQuery(); }
            catch (PostgresException ex) when (ex.SqlState == PostgresErrorCodes.UniqueViolation)
            {
                // Koltuğu bu arada başka biri aldıysa veritabanındaki UNIQUE index yakalar
                throw new IsKuraliHatasi($"{koltukNo} numaralı koltuk az önce başka bir yolcuya verildi. Başka koltuk seçin.");
            }
        }
        using (var cmd = new NpgsqlCommand("DELETE FROM bagaj WHERE bilet_id = @id", bag, tx))
        {
            cmd.Parameters.AddWithValue("id", biletId);
            cmd.ExecuteNonQuery();
        }
        if (bagajKg > 0)
        {
            using var cmd = new NpgsqlCommand(
                "INSERT INTO bagaj (bilet_id, agirlik, ucret) VALUES (@id, @kg, @ucret)", bag, tx);
            cmd.Parameters.AddWithValue("id", biletId);
            cmd.Parameters.AddWithValue("kg", bagajKg);
            cmd.Parameters.AddWithValue("ucret", bagajUcret);
            cmd.ExecuteNonQuery();
        }
        tx.Commit();
    }

    private static BiletDetay Oku(NpgsqlDataReader dr) => new BiletDetay
    {
        BiletId = dr.GetInt32(0),
        Pnr = dr.GetString(1),
        Sinif = dr.GetString(2),
        Paket = dr.GetString(3),
        Fiyat = dr.GetDecimal(4),
        BagajHakki = dr.GetInt32(5),
        KoltukNo = dr.IsDBNull(6) ? null : dr.GetString(6),
        KabinBagaji = dr.GetString(7),
        Durum = dr.GetString(8),
        IadeTutari = dr.GetDecimal(9),
        CheckInYapildi = dr.GetBoolean(10),
        Bindi = dr.GetBoolean(11),
        BagajKg = dr.IsDBNull(12) ? null : dr.GetDecimal(12),
        BagajUcret = dr.GetDecimal(13),
        BagajEtiket = dr.IsDBNull(14) ? null : dr.GetString(14),
        YolcuId = dr.GetInt32(15),
        Tc = dr.GetString(16),
        AdSoyad = dr.GetString(17),
        Telefon = dr.GetString(18),
        KaraListe = dr.GetBoolean(19),
        SeferId = dr.GetInt32(20),
        SeferNo = dr.GetString(21),
        KalkisZamani = dr.GetDateTime(22),
        Kapi = dr.GetString(23),
        SeferDurumu = dr.GetString(24),
        KalkisKod = dr.GetString(25).Trim(),
        KalkisSehir = dr.GetString(26),
        VarisKod = dr.GetString(27).Trim(),
        VarisSehir = dr.GetString(28),
        BusinessKoltuk = dr.GetInt32(29),
        EkonomiKoltuk = dr.GetInt32(30)
    };
}
