using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using Npgsql;

namespace havayoluotomasyonu.Data;

public class YolcuRepository
{
    // arama boşsa tüm yolcular, doluysa TC veya ad soyadında geçenler
    public List<Yolcu> Listele(string arama)
    {
        var liste = new List<Yolcu>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT id, tc, ad_soyad, telefon, kara_liste FROM yolcu
              WHERE @ara = '' OR tc LIKE @desen OR ad_soyad ILIKE @desen
              ORDER BY kara_liste DESC, ad_soyad
              LIMIT 500", bag);
        arama = (arama ?? "").Trim();
        cmd.Parameters.AddWithValue("ara", arama);
        cmd.Parameters.AddWithValue("desen", "%" + arama + "%");
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) liste.Add(Oku(dr));
        return liste;
    }

    public Yolcu TcIleGetir(string tc)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            "SELECT id, tc, ad_soyad, telefon, kara_liste FROM yolcu WHERE tc = @tc", bag);
        cmd.Parameters.AddWithValue("tc", tc);
        using var dr = cmd.ExecuteReader();
        return dr.Read() ? Oku(dr) : null;
    }

    public void KaraListeAyarla(int id, bool karaListe)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("UPDATE yolcu SET kara_liste = @kl WHERE id = @id", bag);
        cmd.Parameters.AddWithValue("kl", karaListe);
        cmd.Parameters.AddWithValue("id", id);
        cmd.ExecuteNonQuery();
    }

    public void BilgiGuncelle(int id, string adSoyad, string telefon)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            "UPDATE yolcu SET ad_soyad = @ad, telefon = @tel WHERE id = @id", bag);
        cmd.Parameters.AddWithValue("ad", adSoyad);
        cmd.Parameters.AddWithValue("tel", telefon);
        cmd.Parameters.AddWithValue("id", id);
        cmd.ExecuteNonQuery();
    }

    private static Yolcu Oku(NpgsqlDataReader dr) => new Yolcu
    {
        Id = dr.GetInt32(0),
        Tc = dr.GetString(1),
        AdSoyad = dr.GetString(2),
        Telefon = dr.GetString(3),
        KaraListe = dr.GetBoolean(4)
    };
}
