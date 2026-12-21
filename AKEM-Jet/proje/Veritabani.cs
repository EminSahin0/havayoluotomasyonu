using Npgsql;

namespace proje;

internal static class Veritabani
{
    // akem.anahtar: TC ve telefonu şifreleyen/çözen anahtar (13-kisisel-veri-sifreleme.sql).
    // Veritabanında saklanmaz, her bağlantıda programdan gönderilir.
    private const string Baglanti =
        "Host=localhost;Port=5432;Database=havayolu_ders;Username=postgres;Command Timeout=120;" +
        "Options=-c akem.anahtar=AKEM-Jet-2026-kisisel-veri";

    internal static NpgsqlConnection Ac()
    {
        var baglanti = new NpgsqlConnection(Baglanti);
        baglanti.Open();
        return baglanti;
    }

    // SELECT sorgusu çalıştırır, her satırı bir dizi olarak döndürür.
    internal static List<object[]> Oku(string sorgu, params (string Ad, object Deger)[] parametreler)
    {
        using var baglanti = Ac();
        using var komut = new NpgsqlCommand(sorgu, baglanti);
        foreach (var (ad, deger) in parametreler) komut.Parameters.AddWithValue(ad, deger);
        using var okuyucu = komut.ExecuteReader();
        var liste = new List<object[]>();
        while (okuyucu.Read())
        {
            var satir = new object[okuyucu.FieldCount];
            okuyucu.GetValues(satir);
            liste.Add(satir);
        }
        return liste;
    }

    // Tek bir değer döndüren sorgu (ör. select count(*) ...). Sonuç yoksa ya da null ise varsayılan döner.
    internal static T? Deger<T>(string sorgu, params (string Ad, object Deger)[] parametreler)
    {
        using var baglanti = Ac();
        using var komut = new NpgsqlCommand(sorgu, baglanti);
        foreach (var (ad, deger) in parametreler) komut.Parameters.AddWithValue(ad, deger);
        object? sonuc = komut.ExecuteScalar();
        return sonuc is null or DBNull ? default : (T)sonuc;
    }

    // INSERT / UPDATE / DELETE çalıştırır, etkilenen satır sayısını döndürür.
    internal static int Calistir(string sql, params (string Ad, object Deger)[] parametreler)
    {
        using var baglanti = Ac();
        using var komut = new NpgsqlCommand(sql, baglanti);
        foreach (var (ad, deger) in parametreler) komut.Parameters.AddWithValue(ad, deger);
        return komut.ExecuteNonQuery();
    }

    // Veritabanı kuralları (FTL ihlali, yetkisiz teknisyen vb.) bir işlemi reddederse
    // programı çökertmek yerine nedenini kullanıcıya gösterir.
    internal static bool Dene(IWin32Window sahip, Action islem)
    {
        try
        {
            Cursor.Current = Cursors.WaitCursor;
            islem();
            return true;
        }
        catch (PostgresException hata) when (hata.SqlState is "P0001" or "P0002" or "23505" or "23514")
        {
            MessageBox.Show(sahip, hata.MessageText, "İşlem reddedildi", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return false;
        }
        finally
        {
            Cursor.Current = Cursors.Default;
        }
    }
}
