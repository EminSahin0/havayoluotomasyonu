namespace proje;

public partial class UcUcuslar : UserControl
{
    private static readonly Color Lacivert = Color.FromArgb(27, 46, 75);
    private static readonly Color Turuncu = Color.FromArgb(230, 126, 34);
    private static readonly Color Krem = Color.FromArgb(242, 237, 230);
    private static readonly Color AcikMavi = Color.FromArgb(183, 199, 217);
    private readonly ComboBox kalkis = new();
    private readonly ComboBox varis = new();
    private readonly Label secim = new();
    private DataGridViewRow? seciliSatir;
    private string? musteriAdi;
    private bool satisAcik;

    public UcUcuslar()
    {
        InitializeComponent();
        dgvUcuslar.ReadOnly = true;
        dgvUcuslar.AllowUserToAddRows = false;
        dgvUcuslar.RowHeadersVisible = false;
        dgvUcuslar.MultiSelect = false;
        dgvUcuslar.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        dgvUcuslar.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        dgvUcuslar.BackgroundColor = Color.White;
        dgvUcuslar.BorderStyle = BorderStyle.None;
        dgvUcuslar.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
        dgvUcuslar.GridColor = Krem;
        dgvUcuslar.EnableHeadersVisualStyles = false;
        dgvUcuslar.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;
        dgvUcuslar.ColumnHeadersHeight = 36;
        dgvUcuslar.ColumnHeadersDefaultCellStyle.BackColor = Lacivert;
        dgvUcuslar.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        dgvUcuslar.ColumnHeadersDefaultCellStyle.SelectionBackColor = Lacivert;
        dgvUcuslar.DefaultCellStyle.SelectionBackColor = AcikMavi;
        dgvUcuslar.DefaultCellStyle.SelectionForeColor = Lacivert;
        dgvUcuslar.AllowUserToResizeRows = false;
        dgvUcuslar.AllowUserToResizeColumns = false;
        dgvUcuslar.RowTemplate.Height = 26;

        dgvUcuslar.Columns.Add("SeferNo", "Sefer No");
        dgvUcuslar.Columns.Add("Kalkis", "Nereden");
        dgvUcuslar.Columns.Add("Varis", "Nereye");
        dgvUcuslar.Columns.Add("Saat", "Kalkış Saati");
        dgvUcuslar.Columns.Add("Durum", "Durum");
        foreach (var ucus in EkEkranlar.Seferler)
            dgvUcuslar.Rows.Add(ucus.No, ucus.Kalkis, ucus.Varis, ucus.Saat, EkEkranlar.SeferDurumu(ucus.No));
    }

    internal void SatisiAyarla(bool acik, string? musteri = null)
    {
        satisAcik = acik;
        musteriAdi = musteri;
        btnBiletAl.Visible = acik;
        AramayiAc();
    }

    private void AramayiAc()
    {
        SuspendLayout();
        BackColor = Krem;
        Padding = new Padding(16);

        var filtre = new FlowLayoutPanel
        {
            Dock = DockStyle.Top,
            Height = 76,
            WrapContents = false,
            BackColor = Krem
        };
        foreach (var (baslik, kutu, kolon) in new[]
        {
            ("Nereden", kalkis, "Kalkis"),
            ("Nereye", varis, "Varis")
        })
        {
            var alan = new FlowLayoutPanel
            {
                Width = 172,
                Height = 64,
                FlowDirection = FlowDirection.TopDown,
                WrapContents = false
            };
            alan.Controls.Add(new Label { Text = baslik, AutoSize = true, ForeColor = Lacivert });
            kutu.Width = 156;
            kutu.DropDownStyle = ComboBoxStyle.DropDownList;
            kutu.Items.Add("Tümü");
            kutu.Items.AddRange(dgvUcuslar.Rows.Cast<DataGridViewRow>()
                .Select(satir => satir.Cells[kolon].Value).OfType<string>()
                .Distinct().Cast<object>().ToArray());
            kutu.SelectedIndex = 0;
            kutu.SelectedIndexChanged += (_, _) => Filtrele();
            alan.Controls.Add(kutu);
            filtre.Controls.Add(alan);
        }

        var alt = new Panel { Dock = DockStyle.Bottom, Height = 64, Padding = new Padding(10) };
        secim.Dock = DockStyle.Fill;
        secim.TextAlign = ContentAlignment.MiddleLeft;
        secim.ForeColor = Lacivert;
        btnBiletAl.Dock = DockStyle.Right;
        btnBiletAl.Width = 155;
        btnBiletAl.Text = "Seçili Uçuşa Bilet Al";
        btnBiletAl.UseVisualStyleBackColor = false;
        btnBiletAl.FlatStyle = FlatStyle.Flat;
        btnBiletAl.FlatAppearance.BorderSize = 0;
        btnBiletAl.BackColor = Turuncu;
        btnBiletAl.ForeColor = Lacivert;
        alt.Controls.Add(secim);
        alt.Controls.Add(btnBiletAl);
        Controls.Add(alt);
        Controls.Add(filtre);
        dgvUcuslar.BringToFront();
        dgvUcuslar.SelectionChanged += (_, _) => SecimiGoster();
        Filtrele();
        ResumeLayout(true);
    }

    private void Filtrele()
    {
        dgvUcuslar.CurrentCell = null;
        foreach (DataGridViewRow satir in dgvUcuslar.Rows)
        {
            satir.Visible =
                (kalkis.SelectedIndex == 0 || Equals(satir.Cells["Kalkis"].Value, kalkis.SelectedItem)) &&
                (varis.SelectedIndex == 0 || Equals(satir.Cells["Varis"].Value, varis.SelectedItem));
        }

        dgvUcuslar.ClearSelection();
        SecimiGoster();
    }

    private void SecimiGoster()
    {
        seciliSatir = dgvUcuslar.SelectedRows.Cast<DataGridViewRow>().FirstOrDefault(satir => satir.Visible);
        btnBiletAl.Enabled = satisAcik && seciliSatir?.Cells["SeferNo"].Value is string sefer &&
            EkEkranlar.SatisaAcik(sefer);

        secim.Text = seciliSatir is not null
            ? $"{seciliSatir.Cells["SeferNo"].Value}    {seciliSatir.Cells["Kalkis"].Value} → {seciliSatir.Cells["Varis"].Value}    {seciliSatir.Cells["Saat"].Value}"
            : dgvUcuslar.Rows.Cast<DataGridViewRow>().Any(satir => satir.Visible)
                ? "Detayları görmek için bir uçuş seçin."
                : "Bu güzergâhta uçuş bulunamadı.";
    }

    private void btnBiletAl_Click(object sender, EventArgs e)
    {
        if (!satisAcik || seciliSatir?.Cells["SeferNo"].Value is not string sefer ||
            !EkEkranlar.SatisaAcik(sefer))
            return;

        using var biletFormu = new FrmBiletAl
        {
            Text = $"{sefer} | {seciliSatir.Cells["Kalkis"].Value} → {seciliSatir.Cells["Varis"].Value}"
        };
        if (biletFormu.ShowDialog(this) == DialogResult.OK)
        {
            var bilet = Bilet.Olustur(sefer, biletFormu.YolcuAdi, musteriAdi,
                biletFormu.KimlikNo, biletFormu.Telefon, biletFormu.Eposta, biletFormu.Paket);
            DialogResult cevap = MessageBox.Show(this,
                $"PNR: {bilet.Pnr}\n\nPNR kodunu kopyalamak ister misiniz?",
                "Bilet oluşturuldu", MessageBoxButtons.YesNo, MessageBoxIcon.Information);
            if (cevap == DialogResult.Yes)
                Clipboard.SetText(bilet.Pnr);
        }
    }
}
