namespace proje;

public partial class FrmMusteri : Form
{
    public bool CikisYapildi { get; private set; }

    public FrmMusteri()
    {
        InitializeComponent();
    }

    internal FrmMusteri(Hesap hesap) : this()
    {
        MinimumSize = new Size(740, 460);
        karsilama.Text = $"Hoş geldiniz, {hesap.AdSoyad}";
        ucuslar.SatisiAyarla(true, hesap.Ad);

        var benimSayfam = new TabPage("Benim Sayfam")
        {
            Padding = new Padding(20), BackColor = EkranStili.Krem
        };
        var profil = new Label
        {
            Dock = DockStyle.Top, Height = 86, Padding = new Padding(18, 0, 0, 0),
            Text = hesap.AdSoyad, Font = new Font("Segoe UI", 17F, FontStyle.Bold),
            TextAlign = ContentAlignment.MiddleLeft, BackColor = EkranStili.Lacivert,
            ForeColor = Color.White
        };
        benimSayfam.Controls.Add(profil);
        sekmeler.TabPages.Insert(0, benimSayfam);
        sekmeler.SelectedTab = benimSayfam;

        PanelGezinme.Uygula(this, ustBant, sekmeler, sayfa =>
        {
            if (sayfa != biletlerim) return;
            biletTablosu.DataSource = Bilet.Kayitlar
                .Where(b => b.Musteri == hesap.Ad)
                .Select(b => new { b.Pnr, b.Sefer, b.Yolcu, b.Paket, Durum = b.IptalEdildi ? "İptal" : b.Bindi ? "Bindi" : b.Koltuk ?? "Check-in bekliyor" })
                .ToList();
            biletTablosu.ClearSelection();
        });
    }

    private void Cikis_Click(object? sender, EventArgs e)
    {
        CikisYapildi = true;
        Close();
    }
}
