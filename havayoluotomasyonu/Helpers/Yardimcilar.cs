using havayoluotomasyonu.Models;
using Npgsql;

namespace havayoluotomasyonu.Helpers;

// Veritabanı bağlantısı tek bir yerde tanımlanır.
// Kendi bilgisayarında şifren farklıysa sadece burayı değiştir.
public static class Veritabani
{
    public const string BaglantiCumlesi =
        "Host=localhost;Port=5432;Database=havayolu;Username=postgres;Password=postgres";

    public static NpgsqlConnection BaglantiAc()
    {
        var baglanti = new NpgsqlConnection(BaglantiCumlesi);
        baglanti.Open();
        return baglanti;
    }
}

// Giriş yapan kullanıcıyı ve yetkilerini uygulama boyunca hatırlar.
public static class Oturum
{
    public static Kullanici AktifKullanici { get; set; }
    public static Yetki Yetki => new(AktifKullanici);
}

// İş kuralı ihlali (ör. kara listedeki yolcu). Formlar bunu yakalayıp
// kullanıcıya mesaj olarak gösterir; beklenmeyen hatalardan ayrılır.
public class IsKuraliHatasi : Exception
{
    public IsKuraliHatasi(string mesaj) : base(mesaj) { }
}

// Formlarda tekrar tekrar yazılan mesaj kutuları
public static class Mesaj
{
    public static bool Onayla(string soru) =>
        MessageBox.Show(soru, "Emin misiniz?", MessageBoxButtons.YesNo, MessageBoxIcon.Question)
            == DialogResult.Yes;

    public static void Bilgi(string metin) =>
        MessageBox.Show(metin, "Bilgi", MessageBoxButtons.OK, MessageBoxIcon.Information);

    public static void Uyari(string metin) =>
        MessageBox.Show(metin, "Uyarı", MessageBoxButtons.OK, MessageBoxIcon.Warning);

    // İş kuralı hatası ise mesajını, değilse genel bir hata gösterir.
    public static void Hata(Exception ex)
    {
        if (ex is IsKuraliHatasi)
            Uyari(ex.Message);
        else if (ex is NpgsqlException)
            MessageBox.Show("Veritabanı hatası:\n" + ex.Message, "Hata", MessageBoxButtons.OK, MessageBoxIcon.Error);
        else
            MessageBox.Show("Beklenmeyen hata:\n" + ex.Message, "Hata", MessageBoxButtons.OK, MessageBoxIcon.Error);
    }
}

public static class Dogrulama
{
    public static bool TcGecerliMi(string tc) =>
        tc != null && tc.Length == 11 && tc.All(char.IsDigit) && tc[0] != '0';

    public static bool TelefonGecerliMi(string tel) =>
        tel != null && tel.Length >= 10 && tel.Length <= 15 && tel.All(char.IsDigit);
}
