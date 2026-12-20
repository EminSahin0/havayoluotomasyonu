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
        ClientSize = new Size(1100, 680);
        karsilama.Text = $"Hoş geldiniz, {hesap.AdSoyad}";
        ucuslar.SatisiAyarla(true, hesap.Ad);

        // Benim Sayfam: profil + biletlerim (ayrı "Biletlerim" sekmesi yok)
        var benimSayfam = new TabPage("Benim Sayfam") { Padding = new Padding(16), BackColor = EkranStili.Krem };
        var profil = new Label
        {
            Dock = DockStyle.Top, Height = 72, Padding = new Padding(18, 0, 0, 0),
            Text = hesap.AdSoyad, Font = new Font("Segoe UI", 17F, FontStyle.Bold),
            TextAlign = ContentAlignment.MiddleLeft, BackColor = EkranStili.Lacivert, ForeColor = Color.White
        };
        EkranStili.TabloyuHazirla(biletTablosu, "PNR", "Sefer", "Tarih", "Saat", "Nereden", "Nereye", "Kapı", "Koltuk", "Paket", "Durum", "Özel talep");
        biletTablosu.Columns[4].FillWeight = biletTablosu.Columns[5].FillWeight = 130;
        biletTablosu.Columns[10].FillWeight = 160;
        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true, Padding = new Padding(0, 10, 0, 4) };
        ust.Controls.Add(new Label
        {
            Text = "Biletlerim", AutoSize = true, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 13F, FontStyle.Bold), Margin = new Padding(0, 6, 16, 3)
        });
        ust.Controls.Add(EkranStili.YeniDugme("Bileti Görüntüle", () => { if (Secili() is { } b) BinisKarti.Goster(this, b); }));
        ust.Controls.Add(EkranStili.YeniDugme("Özel Talep Ekle", () =>
        {
            if (Secili() is not { } b) return;
            if (b.IptalEdildi || b.IslemeKapali)
                MessageBox.Show(this, "Yalnızca kalkmamış ve iptal edilmemiş uçuşlar için talep eklenebilir.");
            else if (UcYolcuTalepleri.TalepEkle(this, hesap, b.Pnr))
                BiletleriYenile();
        }, anaIslem: false));
        benimSayfam.Controls.Add(biletTablosu);
        benimSayfam.Controls.Add(ust);
        benimSayfam.Controls.Add(profil);
        benimSayfam.Tag = (Action)BiletleriYenile;
        sekmeler.TabPages.Insert(0, benimSayfam);
        sekmeler.SelectedTab = benimSayfam;
        biletTablosu.CellDoubleClick += (_, e) => { if (e.RowIndex >= 0 && Secili() is { } b) BinisKarti.Goster(this, b); };

        PanelGezinme.Uygula(this, ustBant, sekmeler);

        void BiletleriYenile()
        {
            var talepler = Veritabani.Oku("""
                select b.pnr, string_agg(t.tur || ' (' || case t.durum when 'Karsilandi' then 'Karşılandı' else t.durum end || ')', ', ' order by t.id)
                from yolcu_talebi t join bilet b on b.id = t.bilet_id where b.satin_alan = @ad group by b.pnr
                """, ("ad", hesap.Ad)).ToDictionary(s => (string)s[0], s => (string)s[1]);
            biletTablosu.Rows.Clear();
            foreach (var b in Bilet.MusteriBiletleri(hesap.Ad))
            {
                int i = biletTablosu.Rows.Add(b.Pnr, b.SeferNo, b.Kalkis.ToString("dd.MM.yyyy"), b.Kalkis.ToString("HH:mm"),
                    $"{b.KalkisSehir} ({b.KalkisKod})", $"{b.VarisSehir} ({b.VarisKod})", b.Kapi, b.Koltuk ?? "-", b.Paket,
                    b.DurumMetni, talepler.GetValueOrDefault(b.Pnr, "-"));
                biletTablosu.Rows[i].Tag = b;
                if (b.IptalEdildi) biletTablosu.Rows[i].DefaultCellStyle.BackColor = EkranStili.Kirmizi;
                else if (!b.IslemeKapali) biletTablosu.Rows[i].DefaultCellStyle.BackColor = EkranStili.Yesil;
            }
            biletTablosu.ClearSelection();
        }

        Bilet? Secili()
        {
            if (biletTablosu.SelectedRows.Count > 0 && biletTablosu.SelectedRows[0].Tag is Bilet b) return b;
            MessageBox.Show(this, "Önce listeden bir bilet seçin.");
            return null;
        }
    }

    private void Cikis_Click(object? sender, EventArgs e)
    {
        CikisYapildi = true;
        Close();
    }
}
