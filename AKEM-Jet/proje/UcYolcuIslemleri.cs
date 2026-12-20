namespace proje;

internal sealed class UcYolcuIslemleri : UserControl
{
    public UcYolcuIslemleri()
    {
        var pnr = new TextBox { Width = 240, PlaceholderText = "PNR" };
        var bul = new Button { Text = "Bileti Bul", Width = 110, Height = 32 };
        var ad = new TextBox { Width = 300, AccessibleName = "Ad soyad" };
        var telefon = new TextBox { Width = 300, AccessibleName = "Telefon" };
        var kaydet = new Button { Text = "Bilgileri Güncelle", Width = 150, Height = 36, Enabled = false };
        var iptal = new Button { Text = "Bileti İptal Et", Width = 150, Height = 36, Enabled = false };
        EkranStili.Dugme(iptal, anaIslem: false);
        var sonuc = new Label { AutoSize = true, Text = "Biletin PNR kodunu girin." };
        EkranStili.Dugme(bul);
        EkranStili.Dugme(kaydet);
        var alan = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, AutoScroll = true, Padding = new Padding(18),
            FlowDirection = FlowDirection.TopDown, WrapContents = false, BackColor = EkranStili.Krem
        };
        alan.Controls.Add(pnr);
        alan.Controls.Add(bul);
        alan.Controls.Add(sonuc);
        alan.Controls.Add(new Label { Text = "Ad soyad", AutoSize = true });
        alan.Controls.Add(ad);
        alan.Controls.Add(new Label { Text = "Telefon", AutoSize = true });
        alan.Controls.Add(telefon);
        alan.Controls.Add(kaydet);
        alan.Controls.Add(iptal);
        var talep = new Button { Text = "Özel Talep Ekle", Width = 150, Height = 36 };
        EkranStili.Dugme(talep, anaIslem: false);
        alan.Controls.Add(talep);
        var goruntule = new Button { Text = "Bileti Görüntüle", Width = 150, Height = 36 };
        EkranStili.Dugme(goruntule, anaIslem: false);
        alan.Controls.Add(goruntule);
        Controls.Add(alan);

        Bilet? aktif = null;
        goruntule.Click += (_, _) =>
        {
            if (aktif is null) sonuc.Text = "Önce PNR ile bileti bulun.";
            else BinisKarti.Goster(this, aktif);
        };
        // Tekerlekli sandalye, özel yemek vb. talepler; kayıt sahibi olarak satış hesabı yazılır
        talep.Click += (_, _) =>
        {
            if (aktif is not { IptalEdildi: false })
            {
                sonuc.Text = "Önce aktif bir bileti bulun.";
                return;
            }
            UcYolcuTalepleri.TalepEkle(this, new Hesap("satis", "Satış", HesapTuru.Calisan, "Satış"), aktif.Pnr);
        };
        pnr.TextChanged += (_, _) =>
        {
            aktif = null;
            kaydet.Enabled = false;
            iptal.Enabled = false;
            ad.Clear();
            telefon.Clear();
            sonuc.Text = "Biletin PNR kodunu girin.";
        };
        bul.Click += (_, _) =>
        {
            aktif = Bilet.Bul(pnr.Text);
            kaydet.Enabled = aktif is { IptalEdildi: false };
            iptal.Enabled = aktif is { IptalEdildi: false, Bindi: false, IslemeKapali: false };
            ad.Text = aktif?.Yolcu ?? string.Empty;
            telefon.Text = aktif?.Telefon ?? string.Empty;
            sonuc.Text = aktif is null ? "Bilet bulunamadı." : $"{aktif.Sefer} • {aktif.Paket}" + (aktif.IptalEdildi ? " • İptal" : "");
        };
        iptal.Click += (_, _) =>
        {
            if (aktif is not { IptalEdildi: false, Bindi: false, IslemeKapali: false }) return;
            if (MessageBox.Show(this, $"{aktif.Pnr} numaralı bilet iptal edilsin mi?",
                "Bilet iptali", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
            aktif.IptalEt();
            iptal.Enabled = false;
            kaydet.Enabled = false;
            sonuc.Text = $"{aktif.Pnr} • Bilet iptal edildi.";
        };
        kaydet.Click += (_, _) =>
        {
            if (aktif is null) return;
            string numara = telefon.Text.Trim();
            int rakamSayisi = numara.Count(char.IsAsciiDigit);
            if (string.IsNullOrWhiteSpace(ad.Text) || rakamSayisi is < 10 or > 15 ||
                numara.Any(x => !char.IsAsciiDigit(x) && !"+()- ".Contains(x)))
            {
                sonuc.Text = "Ad soyadı ve telefon numarasını kontrol edin.";
                return;
            }
            aktif = aktif.YolcuGuncelle(ad.Text.Trim(), numara);
            sonuc.Text = $"{aktif.Pnr} • Yolcu bilgileri güncellendi.";
        };
    }
}
