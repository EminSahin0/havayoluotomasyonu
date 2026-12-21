namespace proje;

// Sefer listesi. Admin ve operasyon bütün seferleri görür; satış ve müşteri ekranında
// yalnızca kalkmamış (bilet alınabilir) seferler listelenir.
public partial class UcUcuslar : UserControl, IYenilenen
{
    private readonly TextBox seferNo = new() { Width = 90, PlaceholderText = "AK101" };
    private readonly ComboBox tarih = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 150 };
    private readonly ComboBox kalkis = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 130 };
    private readonly ComboBox varis = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 130 };
    private readonly Label secim = new() { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft, ForeColor = EkranStili.Lacivert };
    private List<object[]> seferler = new();
    private string? musteriAdi;
    private bool satisAcik;
    private bool dolduruluyor;

    public UcUcuslar()
    {
        InitializeComponent();
        // Visual Studio tasarım ekranında veritabanına bağlanma
        if (System.ComponentModel.LicenseManager.UsageMode == System.ComponentModel.LicenseUsageMode.Designtime) return;
        EkranStili.TabloyuHazirla(dgvUcuslar, "Sefer No", "Tarih", "Nereden", "Nereye", "Kalkış", "Varış", "Uçak", "Ekonomi", "Business", "Durum");
        dgvUcuslar.Columns[2].FillWeight = dgvUcuslar.Columns[3].FillWeight = 150;
        BackColor = EkranStili.Krem;
        Padding = new Padding(16);

        var filtre = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        foreach (var (baslik, kutu) in new (string, Control)[] { ("Sefer no", seferNo), ("Tarih", tarih), ("Nereden", kalkis), ("Nereye", varis) })
        {
            filtre.Controls.Add(EkranStili.Etiket(baslik));
            filtre.Controls.Add(kutu);
        }
        filtre.Controls.Add(EkranStili.YeniDugme("Filtreyi Temizle", () =>
        {
            seferNo.Clear();
            tarih.SelectedIndex = kalkis.SelectedIndex = varis.SelectedIndex = 0;
        }, anaIslem: false));

        var alt = new Panel { Dock = DockStyle.Bottom, Height = 56, Padding = new Padding(4, 10, 0, 6) };
        btnBiletAl.Dock = DockStyle.Right;
        btnBiletAl.Width = 170;
        btnBiletAl.Text = "Seçili Uçuşa Bilet Al";
        EkranStili.Dugme(btnBiletAl);
        alt.Controls.Add(secim);
        alt.Controls.Add(btnBiletAl);
        Controls.Add(alt);
        Controls.Add(filtre);
        dgvUcuslar.BringToFront();

        seferNo.TextChanged += (_, _) => Filtrele();
        tarih.SelectedIndexChanged += (_, _) => Filtrele();
        kalkis.SelectedIndexChanged += (_, _) => Filtrele();
        varis.SelectedIndexChanged += (_, _) => Filtrele();
        dgvUcuslar.SelectionChanged += (_, _) => SecimiGoster();
    }

    internal void SatisiAyarla(bool acik, string? musteri = null)
    {
        satisAcik = acik;
        musteriAdi = musteri;
        btnBiletAl.Visible = acik;
        Yenile();
    }

    public void Yenile()
    {
        seferler = Veritabani.Oku("""
            select s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM.YYYY'), k.sehir || ' (' || k.kod || ')', v.sehir || ' (' || v.kod || ')',
                   to_char(s.kalkis_zamani, 'HH24:MI'), to_char(s.kalkis_zamani + make_interval(mins => s.sure_dakika), 'HH24:MI'),
                   u.kuyruk_no, s.fiyat::int || ' TL', s.business_fiyat::int || ' TL',
                   s.durum, s.gecikme_dakika, s.id,
                   s.durum = 'Planlandi' and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
            from sefer s
            join havalimani k on k.id = s.kalkis_id join havalimani v on v.id = s.varis_id
            join ucak u on u.id = s.ucak_id
            where s.kalkis_zamani >= current_date and s.kalkis_zamani < current_date + 7
              and (not @satis or s.durum = 'Planlandi' and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now())
            order by s.kalkis_zamani, s.sefer_no
            """, ("satis", satisAcik));
        dolduruluyor = true;
        Doldur(tarih, 1, sirala: false);
        Doldur(kalkis, 2);
        Doldur(varis, 3);
        dolduruluyor = false;
        Filtrele();

        // Açılır kutuyu yeniler, kullanıcının seçimini korur
        void Doldur(ComboBox kutu, int sutun, bool sirala = true)
        {
            string secili = kutu.Text;
            var degerler = seferler.Select(s => (string)s[sutun]).Distinct();
            kutu.Items.Clear();
            kutu.Items.Add("Tümü");
            kutu.Items.AddRange((sirala ? degerler.Order(StringComparer.CurrentCulture) : degerler).ToArray<object>());
            kutu.SelectedItem = secili;
            if (kutu.SelectedIndex < 0) kutu.SelectedIndex = 0;
        }
    }

    private void Filtrele()
    {
        if (dolduruluyor) return;
        dgvUcuslar.Rows.Clear();
        foreach (var s in seferler)
        {
            if (!((string)s[0]).Contains(seferNo.Text.Trim(), StringComparison.OrdinalIgnoreCase) ||
                tarih.SelectedIndex > 0 && !Equals(s[1], tarih.SelectedItem) ||
                kalkis.SelectedIndex > 0 && !Equals(s[2], kalkis.SelectedItem) ||
                varis.SelectedIndex > 0 && !Equals(s[3], varis.SelectedItem)) continue;
            int i = dgvUcuslar.Rows.Add([.. s[..9], UcOperasyon.DurumMetni((string)s[9], (int)s[10])]);
            dgvUcuslar.Rows[i].Tag = s;
            if ((int)s[10] > 0) dgvUcuslar.Rows[i].Cells[9].Style.BackColor = EkranStili.Sari;
        }
        dgvUcuslar.ClearSelection();
        SecimiGoster();
    }

    private object[]? Secili => dgvUcuslar.SelectedRows.Count > 0 ? dgvUcuslar.SelectedRows[0].Tag as object[] : null;

    private void SecimiGoster()
    {
        btnBiletAl.Enabled = satisAcik && Secili is { } secili && (bool)secili[12];
        secim.Text = Secili is { } s
            ? $"{s[0]}  •  {s[1]}  •  {s[2]} → {s[3]}  •  {s[4]} – {s[5]}"
            : dgvUcuslar.Rows.Count > 0
                ? $"{dgvUcuslar.Rows.Count} uçuş listeleniyor. Detay için bir uçuş seçin."
                : "Bu filtrelere uyan uçuş bulunamadı.";
    }

    private void btnBiletAl_Click(object sender, EventArgs e)
    {
        if (!satisAcik || Secili is not { } s) return;
        using var biletFormu = new FrmBiletAl { Text = $"{s[0]} • {s[1]} {s[4]} • {s[2]} → {s[3]}" };
        if (biletFormu.ShowDialog(this) != DialogResult.OK) return;
        // Müşteri kendi alırken göstermelik ödeme ekranı açılır; satış ofisinde (musteriAdi null) açılmaz
        if (musteriAdi is not null && !FrmOdeme.Goster(this, $"{s[0]} • {s[1]} {s[4]} • {biletFormu.Paket}",
                biletFormu.Paket == "Business" ? (string)s[8] : (string)s[7])) return;

        Bilet bilet;
        try
        {
            bilet = Bilet.Olustur((int)s[11], biletFormu.YolcuAdi, musteriAdi,
                biletFormu.KimlikNo, biletFormu.Telefon, biletFormu.Paket);
        }
        catch (Npgsql.PostgresException hata) when (hata.SqlState is "23505" or "P0001")
        {
            // 23505: aynı yolcu aynı sefer • P0001: bilet_satis_kontrol tetikleyicisi (kalkmış / kapalı sefer)
            MessageBox.Show(this, hata.SqlState == "23505" ? "Bu yolcunun bu sefer için zaten aktif bir bileti var." : hata.MessageText,
                "Bilet kesilemedi", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            Yenile();
            return;
        }
        BinisKarti.Goster(this, bilet);
    }
}
