using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using QRCoder;

namespace havayoluotomasyonu.Forms;

// Üye 4: Biniş kartı. Kart bir resim (Bitmap) olarak çizilir,
// böylece hem ekranda gösterilir hem de PNG olarak kaydedilebilir.
// QR sabit bir görseldir, canlı doğrulama yapılmaz.
public partial class FrmBinisKarti : Form
{
    private readonly BiletDetay _bilet;

    public FrmBinisKarti(BiletDetay bilet)
    {
        InitializeComponent();
        _bilet = bilet;
        picKart.Image = KartCiz(bilet);
    }

    private static Image QrOlustur(string metin)
    {
        using var uretici = new QRCodeGenerator();
        using var veri = uretici.CreateQrCode(metin, QRCodeGenerator.ECCLevel.Q);
        byte[] png = new PngByteQRCode(veri).GetGraphic(8);
        using var ms = new MemoryStream(png);
        return new Bitmap(Image.FromStream(ms));
    }

    public static Bitmap KartCiz(BiletDetay b)
    {
        const int G = 900, Y = 340, KOCAN = 640;   // kocan: sağdaki koparılan kısım
        var bmp = new Bitmap(G, Y);
        using var g = Graphics.FromImage(bmp);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        g.Clear(Color.White);

        // Üst lacivert bant + logo
        using (var lacivert = new SolidBrush(Tema.Lacivert))
            g.FillRectangle(lacivert, 0, 0, G, 70);
        Tema.LogoCiz(g, new Point(20, 13), 1f, Color.White);
        using var baslikFont = new Font("Segoe UI", 13, FontStyle.Bold);
        g.DrawString("BİNİŞ KARTI  /  BOARDING PASS", baslikFont, Brushes.White, 300, 22);

        using var etiket = new Font("Segoe UI", 8.5f);
        using var deger = new Font("Segoe UI", 13, FontStyle.Bold);
        using var buyuk = new Font("Segoe UI", 30, FontStyle.Bold);
        using var gri = new SolidBrush(Color.FromArgb(120, 130, 140));
        using var koyu = new SolidBrush(Tema.Lacivert);
        using var turuncu = new SolidBrush(Tema.Turuncu);

        void Alan(string baslik, string icerik, float x, float y, Font f = null)
        {
            g.DrawString(baslik, etiket, gri, x, y);
            g.DrawString(icerik, f ?? deger, koyu, x, y + 15);
        }

        // Kalkış → varış
        g.DrawString(b.KalkisKod, buyuk, koyu, 24, 82);
        g.DrawString(b.KalkisSehir, etiket, gri, 28, 132);
        g.DrawString("✈", new Font("Segoe UI Symbol", 22), turuncu, 140, 88);
        g.DrawString(b.VarisKod, buyuk, koyu, 200, 82);
        g.DrawString(b.VarisSehir, etiket, gri, 204, 132);

        Alan("YOLCU", b.AdSoyad.ToUpper(new System.Globalization.CultureInfo("tr-TR")), 340, 86);
        Alan("PNR", b.Pnr, 340, 136);
        Alan("SEFER", b.SeferNo, 490, 136);

        Alan("TARİH", b.KalkisZamani.ToString("dd.MM.yyyy"), 24, 180);
        Alan("KALKIŞ", b.KalkisZamani.ToString("HH:mm"), 150, 180);
        Alan("KAPI", b.Kapi, 250, 180);
        Alan("KAPI KAPANIŞ", b.KapiKapanis.ToString("HH:mm"), 340, 180);
        Alan("KABİN BAGAJI", b.KabinBagaji, 490, 180);

        // Koltuk büyük ve turuncu
        g.DrawString("KOLTUK", etiket, gri, 24, 236);
        g.DrawString(b.KoltukNo, buyuk, turuncu, 18, 250);
        g.DrawString("SINIF / PAKET", etiket, gri, 150, 236);
        g.DrawString(b.BusinessMi ? "BUSINESS" : $"EKONOMİ · {b.Paket.ToUpperInvariant()}", deger,   // İngilizce paket adı: BUSİNESS değil BUSINESS
                     b.BusinessMi ? turuncu : koyu, 150, 251);
        Alan("BAGAJ", b.BagajKg.HasValue ? $"{b.BagajKg} kg  {b.BagajEtiket}" : "Sadece kabin", 400, 236);
        g.DrawString("Kapı kalkıştan 20 dakika önce kapanır. İyi uçuşlar!", etiket, gri, 150, 300);

        // Koparma çizgisi
        using (var kesik = new Pen(Color.FromArgb(190, 195, 200), 2) { DashStyle = DashStyle.Dash })
            g.DrawLine(kesik, KOCAN, 80, KOCAN, Y - 10);

        // Koçan: QR + özet
        string qrMetin = $"AKEMJET|{b.Pnr}|{b.SeferNo}|{b.KalkisKod}-{b.VarisKod}|{b.KalkisZamani:yyyyMMddHHmm}|{b.KoltukNo}|{b.Sinif}";
        using (var qr = QrOlustur(qrMetin))
            g.DrawImage(qr, KOCAN + 20, 84, 140, 140);
        Alan("PNR", b.Pnr, KOCAN + 175, 86);
        Alan("SEFER", b.SeferNo, KOCAN + 175, 130);
        Alan("KOLTUK", b.KoltukNo, KOCAN + 175, 174);
        Alan("YOLCU", b.AdSoyad, KOCAN + 20, 236, new Font("Segoe UI", 10, FontStyle.Bold));
        Alan("GÜZERGÂH", $"{b.KalkisKod} → {b.VarisKod}  {b.KalkisZamani:dd.MM HH:mm}", KOCAN + 20, 276,
             new Font("Segoe UI", 10, FontStyle.Bold));

        // Çerçeve
        using (var cerceve = new Pen(Tema.Lacivert, 2))
            g.DrawRectangle(cerceve, 1, 1, G - 3, Y - 3);
        return bmp;
    }

    private void btnKaydet_Click(object sender, EventArgs e)
    {
        using var dlg = new SaveFileDialog
        {
            Filter = "PNG resmi|*.png",
            FileName = $"BinisKarti_{_bilet.Pnr}.png"
        };
        if (dlg.ShowDialog(this) != DialogResult.OK) return;
        try
        {
            picKart.Image.Save(dlg.FileName, ImageFormat.Png);
            Mesaj.Bilgi("Biniş kartı kaydedildi.");
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void btnKapat_Click(object sender, EventArgs e) => Close();
}
