using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using Npgsql;

namespace havayoluotomasyonu.Data;

// Data katmanı: SQL sadece burada yazılır. Her sorgu parametrelidir (@ad gibi),
// böylece kullanıcının yazdığı metin SQL'e karışamaz (SQL injection önlenir).

// ---------------- Departman ----------------
public class DepartmanRepository
{
    public List<Departman> Listele()
    {
        var liste = new List<Departman>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT d.id, d.kod, d.ad, d.sef_id, c.ad_soyad
              FROM departman d LEFT JOIN calisan c ON c.id = d.sef_id
              ORDER BY d.id", bag);
        using var dr = cmd.ExecuteReader();
        while (dr.Read())
            liste.Add(new Departman
            {
                Id = dr.GetInt32(0),
                Kod = dr.GetString(1),
                Ad = dr.GetString(2),
                SefId = dr.IsDBNull(3) ? null : dr.GetInt32(3),
                SefAdSoyad = dr.IsDBNull(4) ? null : dr.GetString(4)
            });
        return liste;
    }

    public int KodIleId(string kod)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("SELECT id FROM departman WHERE kod = @kod", bag);
        cmd.Parameters.AddWithValue("kod", kod);
        return (int)cmd.ExecuteScalar();
    }

    public void SefAta(int departmanId, int calisanId)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand("UPDATE departman SET sef_id = @c WHERE id = @d", bag);
        cmd.Parameters.AddWithValue("c", calisanId);
        cmd.Parameters.AddWithValue("d", departmanId);
        cmd.ExecuteNonQuery();
    }
}

// ---------------- Çalışan (+ giriş hesabı) ----------------
public class CalisanRepository
{
    // Çalışan + departman + şef mi + giriş hesabı tek sorguda
    private const string Sorgu = @"
        SELECT c.id, c.ad_soyad, c.departman_id, c.unvan, c.ise_giris_tarihi, c.durum,
               d.kod, d.ad, (d.sef_id = c.id) AS sef, k.kullanici_adi, COALESCE(k.aktif, FALSE)
        FROM calisan c
        JOIN departman d ON d.id = c.departman_id
        LEFT JOIN kullanici k ON k.calisan_id = c.id";

    // departmanId null ise tüm departmanlar
    public List<Calisan> Listele(int? departmanId, bool ayrilanlarDahil)
    {
        var liste = new List<Calisan>();
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(Sorgu + @"
            WHERE (@dep::int IS NULL OR c.departman_id = @dep)
              AND (@ayrilan OR c.durum <> 'Ayrildi')
            ORDER BY d.id, sef DESC, c.ad_soyad", bag);
        cmd.Parameters.AddWithValue("dep", (object)departmanId ?? DBNull.Value);
        cmd.Parameters.AddWithValue("ayrilan", ayrilanlarDahil);
        using var dr = cmd.ExecuteReader();
        while (dr.Read()) liste.Add(Oku(dr));
        return liste;
    }

    public Calisan Getir(int id)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(Sorgu + " WHERE c.id = @id", bag);
        cmd.Parameters.AddWithValue("id", id);
        using var dr = cmd.ExecuteReader();
        return dr.Read() ? Oku(dr) : null;
    }

    public bool KullaniciAdiVarMi(string kullaniciAdi, int haricCalisanId)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            "SELECT COUNT(*) FROM kullanici WHERE kullanici_adi = @ad AND calisan_id <> @id", bag);
        cmd.Parameters.AddWithValue("ad", kullaniciAdi);
        cmd.Parameters.AddWithValue("id", haricCalisanId);
        return (long)cmd.ExecuteScalar() > 0;
    }

    // Çalışanı ve (istenirse) giriş hesabını tek transaction'da kaydeder. Çalışan id'si döner.
    //   hesapOlsun = false ise varsa hesap silinir (çalışan kaydı kalır)
    //   sifreHash null ise mevcut şifre değişmez
    public int Kaydet(Calisan c, bool hesapOlsun, string kullaniciAdi, string sifreHash, bool hesapAktif)
    {
        using var bag = Veritabani.BaglantiAc();
        using var tx = bag.BeginTransaction();
        int id = CalisanYaz(bag, tx, c);

        if (!hesapOlsun)
        {
            using var sil = new NpgsqlCommand("DELETE FROM kullanici WHERE calisan_id = @id", bag, tx);
            sil.Parameters.AddWithValue("id", id);
            sil.ExecuteNonQuery();
        }
        else
        {
            // Hesap varsa güncelle, yoksa ekle (ON CONFLICT: calisan_id tekil olduğu için)
            using var cmd = new NpgsqlCommand(
                @"INSERT INTO kullanici (calisan_id, kullanici_adi, sifre_hash, aktif)
                  VALUES (@id, @ad, @hash, @aktif)
                  ON CONFLICT (calisan_id) DO UPDATE
                  SET kullanici_adi = EXCLUDED.kullanici_adi,
                      aktif = EXCLUDED.aktif,
                      sifre_hash = COALESCE(@yeniHash, kullanici.sifre_hash)", bag, tx);
            cmd.Parameters.AddWithValue("id", id);
            cmd.Parameters.AddWithValue("ad", kullaniciAdi);
            cmd.Parameters.AddWithValue("hash", (object)sifreHash ?? "");   // yeni hesapta servis şifreyi zorunlu tutar
            // NULL gönderildiğinde PostgreSQL türü tahmin edemez, bu yüzden türü açıkça veriyoruz
            cmd.Parameters.Add(new NpgsqlParameter("yeniHash", NpgsqlTypes.NpgsqlDbType.Varchar)
            {
                Value = (object)sifreHash ?? DBNull.Value
            });
            cmd.Parameters.AddWithValue("aktif", hesapAktif);
            cmd.ExecuteNonQuery();
        }

        tx.Commit();
        return id;
    }

    // Çalışan satırını yazar. Hesap bilgileri aynı transaction içinde kaydedilir.
    internal static int CalisanYaz(NpgsqlConnection bag, NpgsqlTransaction tx, Calisan c)
    {
        NpgsqlCommand cmd;
        if (c.Id == 0)
            cmd = new NpgsqlCommand(
                @"INSERT INTO calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi, durum)
                  VALUES (@ad, @dep, @unvan, @tarih, @durum) RETURNING id", bag, tx);
        else
        {
            cmd = new NpgsqlCommand(
                @"UPDATE calisan SET ad_soyad = @ad, departman_id = @dep, unvan = @unvan,
                         ise_giris_tarihi = @tarih, durum = @durum
                  WHERE id = @id RETURNING id", bag, tx);
            cmd.Parameters.AddWithValue("id", c.Id);
        }
        using (cmd)
        {
            cmd.Parameters.AddWithValue("ad", c.AdSoyad);
            cmd.Parameters.AddWithValue("dep", c.DepartmanId);
            cmd.Parameters.AddWithValue("unvan", c.Unvan);
            cmd.Parameters.AddWithValue("tarih", DateOnly.FromDateTime(c.IseGirisTarihi));
            cmd.Parameters.AddWithValue("durum", c.Durum);
            return (int)cmd.ExecuteScalar();
        }
    }

    internal static Calisan Oku(NpgsqlDataReader dr) => new Calisan
    {
        Id = dr.GetInt32(0),
        AdSoyad = dr.GetString(1),
        DepartmanId = dr.GetInt32(2),
        Unvan = dr.GetString(3),
        IseGirisTarihi = dr.GetDateTime(4),
        Durum = dr.GetString(5),
        DepartmanKod = dr.GetString(6),
        DepartmanAd = dr.GetString(7),
        SefMi = !dr.IsDBNull(8) && dr.GetBoolean(8),
        KullaniciAdi = dr.IsDBNull(9) ? null : dr.GetString(9),
        HesapAktif = dr.GetBoolean(10)
    };
}

// ---------------- Giriş ----------------
public class KullaniciRepository
{
    public Kullanici KullaniciAdiIleGetir(string kullaniciAdi)
    {
        using var bag = Veritabani.BaglantiAc();
        using var cmd = new NpgsqlCommand(
            @"SELECT k.id, k.calisan_id, k.kullanici_adi, k.sifre_hash, k.aktif,
                     c.ad_soyad, c.unvan, c.ise_giris_tarihi, c.durum,
                     d.id, d.kod, d.ad, (d.sef_id = c.id)
              FROM kullanici k
              JOIN calisan c ON c.id = k.calisan_id
              JOIN departman d ON d.id = c.departman_id
              WHERE k.kullanici_adi = @ad", bag);
        cmd.Parameters.AddWithValue("ad", kullaniciAdi);
        using var dr = cmd.ExecuteReader();
        if (!dr.Read()) return null;
        return new Kullanici
        {
            Id = dr.GetInt32(0),
            CalisanId = dr.GetInt32(1),
            KullaniciAdi = dr.GetString(2),
            SifreHash = dr.GetString(3),
            Aktif = dr.GetBoolean(4),
            AdSoyad = dr.GetString(5),
            Unvan = dr.GetString(6),
            IseGirisTarihi = dr.GetDateTime(7),
            CalisanDurumu = dr.GetString(8),
            DepartmanId = dr.GetInt32(9),
            DepartmanKod = dr.GetString(10),
            DepartmanAd = dr.GetString(11),
            SefMi = !dr.IsDBNull(12) && dr.GetBoolean(12)
        };
    }
}
