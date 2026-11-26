using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using Npgsql;

namespace havayoluotomasyonu.Data;

// ---------------- Uçak markası ----------------
public class MarkaRepository
{
    public List<UcakMarka> Listele()
    {
        var liste = new List<UcakMarka>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("SELECT id, ad FROM ucak_marka ORDER BY ad", bag);
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) liste.Add(new UcakMarka { Id = dr.GetInt32(0), Ad = dr.GetString(1) });
        return liste;
    }

    public bool VarMi(string ad)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("SELECT COUNT(*) FROM ucak_marka WHERE LOWER(ad) = LOWER(@ad)", bag);
        cmd.Parameters.AddWithValue("ad", ad);
        return (long)cmd.ExecuteScalar() > 0;
    }

    public void Ekle(string ad)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("INSERT INTO ucak_marka (ad) VALUES (@ad)", bag);
        cmd.Parameters.AddWithValue("ad", ad);
        cmd.ExecuteNonQuery();
    }
}

// ---------------- Uçak modeli ----------------
public class ModelRepository
{
    public List<UcakModel> Listele()
    {
        var liste = new List<UcakModel>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT m.id, m.marka_id, mk.ad, m.ad, m.business_koltuk, m.ekonomi_koltuk,
                     m.menzil_km, m.min_kabin_memuru,
                     (SELECT COUNT(*) FROM ucak u WHERE u.model_id = m.id)
              FROM ucak_model m JOIN ucak_marka mk ON mk.id = m.marka_id
              ORDER BY mk.ad, m.ad", bag);
        using var dr = cmd.ExecuteReader();
        while (dr.Read())
            liste.Add(new UcakModel
            {
                Id = dr.GetInt32(0),
                MarkaId = dr.GetInt32(1),
                MarkaAd = dr.GetString(2),
                Ad = dr.GetString(3),
                BusinessKoltuk = dr.GetInt32(4),
                EkonomiKoltuk = dr.GetInt32(5),
                MenzilKm = dr.GetInt32(6),
                MinKabinMemuru = dr.GetInt32(7),
                UcakSayisi = (int)dr.GetInt64(8)
            });
        return liste;
    }

    public bool VarMi(int markaId, string ad)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            "SELECT COUNT(*) FROM ucak_model WHERE marka_id = @m AND LOWER(ad) = LOWER(@ad)", bag);
        cmd.Parameters.AddWithValue("m", markaId);
        cmd.Parameters.AddWithValue("ad", ad);
        return (long)cmd.ExecuteScalar() > 0;
    }

    public void Ekle(UcakModel m)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"INSERT INTO ucak_model (marka_id, ad, business_koltuk, ekonomi_koltuk, menzil_km, min_kabin_memuru)
              VALUES (@marka, @ad, @bus, @eko, @menzil, @minKabin)", bag);
        cmd.Parameters.AddWithValue("marka", m.MarkaId);
        cmd.Parameters.AddWithValue("ad", m.Ad);
        cmd.Parameters.AddWithValue("bus", m.BusinessKoltuk);
        cmd.Parameters.AddWithValue("eko", m.EkonomiKoltuk);
        cmd.Parameters.AddWithValue("menzil", m.MenzilKm);
        cmd.Parameters.AddWithValue("minKabin", m.MinKabinMemuru);
        cmd.ExecuteNonQuery();
    }
}

// ---------------- Uçak ----------------
public class UcakRepository
{
    private const string Sorgu = @"
        SELECT u.id, u.kuyruk_no, u.model_id, u.uretim_yili, u.toplam_ucus_saati, u.son_bakim_tarihi, u.durum,
               mk.ad || ' ' || m.ad, m.business_koltuk, m.ekonomi_koltuk, u.son_acheck_saati
        FROM ucak u
        JOIN ucak_model m ON m.id = u.model_id
        JOIN ucak_marka mk ON mk.id = m.marka_id";

    public List<Ucak> Listele()
    {
        var liste = new List<Ucak>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(Sorgu + " ORDER BY u.kuyruk_no", bag);
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) liste.Add(Oku(dr));
        return liste;
    }

    public Ucak Getir(int id)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(Sorgu + " WHERE u.id = @id", bag);
        cmd.Parameters.AddWithValue("id", id);
        using var dr = cmd.ExecuteReader();
        return dr.Read() ? Oku(dr) : null;
    }

    public bool KuyrukNoVarMi(string kuyrukNo, int haricId)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("SELECT COUNT(*) FROM ucak WHERE kuyruk_no = @no AND id <> @id", bag);
        cmd.Parameters.AddWithValue("no", kuyrukNo);
        cmd.Parameters.AddWithValue("id", haricId);
        return (long)cmd.ExecuteScalar() > 0;
    }

    // Uçağın kalkışı geçmemiş, iptal edilmemiş sefer sayısı (bakıma alırken uyarı için)
    public int GelecekSeferSayisi(int ucakId)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT COUNT(*) FROM sefer
              WHERE ucak_id = @id AND kalkis_zamani > LOCALTIMESTAMP AND durum <> 'Iptal'", bag);
        cmd.Parameters.AddWithValue("id", ucakId);
        return (int)(long)cmd.ExecuteScalar();
    }

    public void Ekle(Ucak u)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"INSERT INTO ucak (kuyruk_no, model_id, uretim_yili, toplam_ucus_saati, son_acheck_saati, son_bakim_tarihi, durum)
              VALUES (@no, @model, @yil, @saat, @saat, @bakim, @durum)", bag);   // yeni uçak A-check sayacı sıfırdan başlar
        Parametreler(cmd, u);
        cmd.ExecuteNonQuery();
    }

    // Model değiştirilmez: satılmış biletlerin koltuk düzeni modele bağlıdır.
    public void Guncelle(Ucak u)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"UPDATE ucak SET kuyruk_no = @no, uretim_yili = @yil, toplam_ucus_saati = @saat,
                     son_bakim_tarihi = @bakim, durum = @durum
              WHERE id = @id", bag);
        Parametreler(cmd, u);
        cmd.Parameters.AddWithValue("id", u.Id);
        cmd.ExecuteNonQuery();
    }

    public void DurumGuncelle(int id, string durum)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("UPDATE ucak SET durum = @durum WHERE id = @id", bag);
        cmd.Parameters.AddWithValue("durum", durum);
        cmd.Parameters.AddWithValue("id", id);
        cmd.ExecuteNonQuery();
    }

    private static void Parametreler(NpgsqlCommand cmd, Ucak u)
    {
        cmd.Parameters.AddWithValue("no", u.KuyrukNo);
        cmd.Parameters.AddWithValue("model", u.ModelId);
        cmd.Parameters.AddWithValue("yil", u.UretimYili);
        cmd.Parameters.AddWithValue("saat", u.ToplamUcusSaati);
        cmd.Parameters.AddWithValue("bakim",
            u.SonBakimTarihi.HasValue ? DateOnly.FromDateTime(u.SonBakimTarihi.Value) : DBNull.Value);
        cmd.Parameters.AddWithValue("durum", u.Durum);
    }

    private static Ucak Oku(NpgsqlDataReader dr) => new Ucak
    {
        Id = dr.GetInt32(0),
        KuyrukNo = dr.GetString(1),
        ModelId = dr.GetInt32(2),
        UretimYili = dr.GetInt32(3),
        ToplamUcusSaati = dr.GetDecimal(4),
        SonBakimTarihi = dr.IsDBNull(5) ? null : dr.GetDateTime(5),
        Durum = dr.GetString(6),
        ModelAd = dr.GetString(7),
        BusinessKoltuk = dr.GetInt32(8),
        EkonomiKoltuk = dr.GetInt32(9),
        SonACheckSaati = dr.GetDecimal(10)
    };
}
