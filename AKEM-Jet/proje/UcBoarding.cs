namespace proje;

internal sealed class UcBoarding : UserControl
{
    public UcBoarding()
    {
        var pnr = new TextBox { Width = 140, PlaceholderText = "PNR" };
        var bindir = new Button { Text = "Bindir", Width = 120, Height = 36 };
        EkranStili.Dugme(bindir);
        var sonuc = new Label { AutoSize = true, Text = "Check-in yapılmış biletin PNR kodunu girin." };
        var alan = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill,
            Padding = new Padding(16),
            FlowDirection = FlowDirection.TopDown,
            WrapContents = false,
            BackColor = Color.FromArgb(242, 237, 230)
        };
        alan.Controls.Add(new Label { Text = "Biniş kartı PNR kodu", AutoSize = true, ForeColor = EkranStili.Lacivert });
        pnr.Width = 240;
        pnr.Margin = new Padding(3, 6, 3, 8);
        sonuc.ForeColor = EkranStili.Lacivert;
        sonuc.Margin = new Padding(3, 12, 3, 3);
        alan.Controls.Add(pnr);
        alan.Controls.Add(bindir);
        alan.Controls.Add(sonuc);
        Controls.Add(alan);

        bindir.Click += (_, _) =>
        {
            var bilet = Bilet.Kayitlar.FirstOrDefault(b =>
                string.Equals(b.Pnr, pnr.Text.Trim(), StringComparison.OrdinalIgnoreCase));
            if (bilet is null)
            {
                sonuc.Text = "Bilet bulunamadı.";
                return;
            }

            if (bilet.IptalEdildi || EkEkranlar.KaraListe.Contains(bilet.KimlikNo))
            {
                sonuc.Text = "Bu bilet biniş için geçerli değil.";
                return;
            }

            if (bilet.Koltuk is null)
            {
                sonuc.Text = "Önce check-in yapılmalı.";
                return;
            }

            if (EkEkranlar.KalkanSeferler.Contains(bilet.Sefer))
            {
                sonuc.Text = "Bu sefer tamamlandı.";
                return;
            }
            if (!bilet.BoardingBasladi)
            {
                sonuc.Text = "Sefer için boarding henüz başlamadı.";
                return;
            }

            bilet.Bindi = true;
            sonuc.Text = $"{bilet.Yolcu} | {bilet.Sefer} | {bilet.Koltuk} | Bindi";
        };
    }
}
