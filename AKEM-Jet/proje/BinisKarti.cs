using System.Drawing.Drawing2D;
using System.Drawing.Text;
using QRCoder;

namespace proje;

// Bilet / biniş kartı görseli. Koltuk seçilmemişse "E-Bilet", check-in yapılmışsa "Biniş Kartı" olur.
internal static class BinisKarti
{
    private const int En = 920, Boy = 400, Kocan = 660;

    internal static void Goster(Control sahip, Bilet bilet)
    {
        using var resim = Ciz(bilet);
        using var pencere = new Form
        {
            Text = $"AKEM Jet • {(bilet.Koltuk is null ? "E-Bilet" : "Biniş Kartı")} {bilet.Pnr}", StartPosition = FormStartPosition.CenterParent,
            FormBorderStyle = FormBorderStyle.FixedDialog, MinimizeBox = false, MaximizeBox = false,
            ClientSize = new Size(En + 32, Boy + 84), BackColor = EkranStili.Krem
        };
        pencere.Controls.Add(new PictureBox { Image = resim, Location = new Point(16, 16), Size = resim.Size });
        var alt = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 52, Padding = new Padding(13, 4, 0, 0) };
        alt.Controls.Add(EkranStili.YeniDugme("Bileti Resim Olarak Kaydet", () =>
        {
            using var dosya = new SaveFileDialog { Filter = "PNG resmi|*.png", FileName = $"{bilet.Pnr}.png" };
            if (dosya.ShowDialog(pencere) != DialogResult.OK) return;
            try { resim.Save(dosya.FileName, System.Drawing.Imaging.ImageFormat.Png); }
            catch (Exception hata) when (hata is IOException or UnauthorizedAccessException or System.Runtime.InteropServices.ExternalException)
            { MessageBox.Show(pencere, hata.Message, "Kayıt hatası"); }
        }));
        alt.Controls.Add(EkranStili.YeniDugme("PNR'yi Kopyala", () => Clipboard.SetText(bilet.Pnr), anaIslem: false));
        pencere.Controls.Add(alt);
        pencere.ShowDialog(sahip);
    }

    internal static Bitmap Ciz(Bilet b)
    {
        var resim = new Bitmap(En, Boy);
        using var g = Graphics.FromImage(resim);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.TextRenderingHint = TextRenderingHint.AntiAliasGridFit;
        g.Clear(EkranStili.Krem);
        var gri = Color.FromArgb(110, 124, 142);

        using (var kart = Yuvarlak(new Rectangle(0, 0, En - 1, Boy - 1), 18))
        {
            g.FillPath(Brushes.White, kart);
            g.SetClip(kart);
            using (var bant = new SolidBrush(EkranStili.Lacivert)) g.FillRectangle(bant, 0, 0, En, 62);
            using (var cizgi = new SolidBrush(EkranStili.Turuncu)) g.FillRectangle(cizgi, 0, 62, En, 4);
            g.ResetClip();
        }
        Yaz("AKEM", 24, true, Color.White, 24, 14);
        Yaz("Jet", 24, true, EkranStili.Turuncu, 102, 14);
        Yaz(b.Koltuk is null ? "E-BİLET" : "BİNİŞ KARTI", 17, true, Color.White, 440, 20, 196, StringAlignment.Far);
        Yaz(b.Paket == "Business" ? "BUSINESS" : "EKONOMİ • " + b.Paket, 15, true, Color.White, Kocan + 20, 21, 220);

        // Rota: kod, şehir ve havalimanının tam adı
        Havalimani(24, StringAlignment.Near, b.KalkisKod, b.KalkisSehir, b.KalkisAd, b.Kalkis);
        Havalimani(386, StringAlignment.Far, b.VarisKod, b.VarisSehir, b.VarisAd, b.Inis);
        using (var kalem = new Pen(EkranStili.Turuncu, 2) { DashStyle = DashStyle.Dash })
        {
            g.DrawLine(kalem, 196, 112, 306, 112);
            g.DrawLine(kalem, 354, 112, 462, 112);
        }
        Yaz("✈", 30, false, EkranStili.Turuncu, 300, 91, 60, StringAlignment.Center, "Segoe UI Symbol");
        var sure = b.Inis - b.Kalkis;
        Yaz($"{(int)sure.TotalHours} sa {sure.Minutes} dk", 13, false, gri, 270, 130, 120, StringAlignment.Center);

        using (var ince = new Pen(Color.FromArgb(222, 227, 233))) g.DrawLine(ince, 24, 240, Kocan - 24, 240);
        Alan("YOLCU", b.Yolcu, 24, 252, 300);
        Alan("SEFER", b.SeferNo, 334, 252, 100);
        Alan("TARİH", b.Kalkis.ToString("dd.MM.yyyy"), 444, 252, 130);
        Alan("UÇAK", b.Ucak, 570, 252, 84);
        Alan("KAPI", b.Kapi, 24, 318, 70, EkranStili.Turuncu);
        Alan("BİNİŞ", b.Kalkis.AddMinutes(-40).ToString("HH:mm"), 110, 318, 90, EkranStili.Turuncu);
        Alan("KOLTUK", b.Koltuk ?? "Seçilmedi", 214, 318, 120, EkranStili.Turuncu);
        Alan("BAGAJ", b.BagajHakki == 0 ? "Kabin" : $"{b.BagajHakki} kg", 344, 318, 110);
        Alan("DURUM", b.DurumMetni, 470, 318, 184);

        // Koparma çizgisi ve koçan
        using (var kesik = new Pen(Color.FromArgb(170, 180, 192), 2) { DashStyle = DashStyle.Dot })
            g.DrawLine(kesik, Kocan, 78, Kocan, Boy - 12);
        using (var zemin = new SolidBrush(EkranStili.Krem))
        {
            g.FillEllipse(zemin, Kocan - 11, 56, 22, 22);
            g.FillEllipse(zemin, Kocan - 11, Boy - 12, 22, 22);
        }
        using (var veri = QRCodeGenerator.GenerateQrCode(b.Pnr, QRCodeGenerator.ECCLevel.Q))
        using (var qr = new PngByteQRCode(veri))
        using (var akis = new MemoryStream(qr.GetGraphic(8)))
        using (var kod = Image.FromStream(akis))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawImage(kod, Kocan + 46, 78, 168, 168);
        }
        Yaz("PNR", 12, false, gri, Kocan, 246, 260, StringAlignment.Center);
        Yaz(b.Pnr, 22, true, EkranStili.Lacivert, Kocan, 261, 260, StringAlignment.Center);
        Yaz($"{b.KalkisKod} → {b.VarisKod}", 18, true, EkranStili.Lacivert, Kocan, 300, 260, StringAlignment.Center);
        Yaz($"{b.SeferNo}  •  {b.Kalkis:dd.MM.yyyy HH:mm}", 14, false, gri, Kocan, 328, 260, StringAlignment.Center);
        Yaz($"Koltuk {b.Koltuk ?? "–"}   Kapı {b.Kapi}", 15, true, EkranStili.Turuncu, Kocan, 352, 260, StringAlignment.Center);
        return resim;

        void Havalimani(int x, StringAlignment hiza, string kod, string sehir, string ad, DateTime zaman)
        {
            Yaz(kod, 50, true, EkranStili.Lacivert, hiza == StringAlignment.Near ? x - 5 : x + 5, 78, 250, hiza);
            Yaz(sehir, 18, true, EkranStili.Lacivert, x, 142, 250, hiza);
            Yaz(ad, 13, false, gri, x, 167, 250, hiza);
            Yaz(zaman.ToString("HH:mm"), 24, true, EkranStili.Turuncu, x, 188, 250, hiza);
        }

        void Alan(string baslik, string deger, int x, int y, int genislik, Color? renk = null)
        {
            Yaz(baslik, 11, false, gri, x, y, genislik);
            Yaz(deger, 19, true, renk ?? EkranStili.Lacivert, x, y + 16, genislik);
        }

        void Yaz(string metin, float boyut, bool kalin, Color renk, int x, int y, int genislik = 300,
            StringAlignment hiza = StringAlignment.Near, string yaziTipi = "Segoe UI")
        {
            using var f = new Font(yaziTipi, boyut, kalin ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Pixel);
            using var firca = new SolidBrush(renk);
            using var bicim = new StringFormat(StringFormatFlags.NoWrap) { Alignment = hiza, Trimming = StringTrimming.EllipsisCharacter };
            g.DrawString(metin, f, firca, new RectangleF(x, y, genislik, boyut * 1.6f), bicim);
        }
    }

    private static GraphicsPath Yuvarlak(Rectangle r, int c)
    {
        var yol = new GraphicsPath();
        yol.AddArc(r.X, r.Y, c * 2, c * 2, 180, 90);
        yol.AddArc(r.Right - c * 2, r.Y, c * 2, c * 2, 270, 90);
        yol.AddArc(r.Right - c * 2, r.Bottom - c * 2, c * 2, c * 2, 0, 90);
        yol.AddArc(r.X, r.Bottom - c * 2, c * 2, c * 2, 90, 90);
        yol.CloseFigure();
        return yol;
    }
}
