using QRCoder;

namespace proje;

internal static class BinisKarti
{
    internal static void Goster(Control sahip, Bilet bilet)
    {
        using var qrVerisi = QRCodeGenerator.GenerateQrCode(bilet.Pnr, QRCodeGenerator.ECCLevel.Q);
        using var qr = new PngByteQRCode(qrVerisi);
        var png = qr.GetGraphic(6);
        using var akis = new MemoryStream(png);
        using var resim = Image.FromStream(akis);
        using var pencere = new Form
        {
            Text = "AKEM Jet • Biniş Kartı", StartPosition = FormStartPosition.CenterParent,
            FormBorderStyle = FormBorderStyle.FixedDialog, MinimizeBox = false, MaximizeBox = false,
            ClientSize = new Size(420, 360), BackColor = EkranStili.Krem
        };
        var bilgi = new Label
        {
            Dock = DockStyle.Top, Height = 82, Padding = new Padding(18, 12, 18, 0),
            Text = $"{bilet.Yolcu}\nSefer {bilet.Sefer}  •  Koltuk {bilet.Koltuk}  •  {bilet.Paket}\nPNR {bilet.Pnr}",
            ForeColor = EkranStili.Lacivert
        };
        var goruntu = new PictureBox { Dock = DockStyle.Fill, Image = resim, SizeMode = PictureBoxSizeMode.CenterImage };
        var kaydet = new Button { Text = "QR Kodunu Kaydet", Dock = DockStyle.Bottom, Height = 38 };
        EkranStili.Dugme(kaydet);
        kaydet.Click += (_, _) =>
        {
            using var dosya = new SaveFileDialog { Filter = "PNG resmi|*.png", FileName = $"{bilet.Pnr}.png" };
            if (dosya.ShowDialog(pencere) != DialogResult.OK) return;
            try { File.WriteAllBytes(dosya.FileName, png); }
            catch (IOException hata) { MessageBox.Show(pencere, hata.Message, "Kayıt hatası"); }
            catch (UnauthorizedAccessException hata) { MessageBox.Show(pencere, hata.Message, "Kayıt hatası"); }
        };
        pencere.Controls.Add(goruntu);
        pencere.Controls.Add(kaydet);
        pencere.Controls.Add(bilgi);
        pencere.ShowDialog(sahip);
    }
}
