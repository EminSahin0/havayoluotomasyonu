namespace proje;

// Gelir biriminin istediği değişiklikler. Admin ilk sayfasında onaylar / reddeder (kararVerebilir);
// Gelir ve Network ekranında yalnızca isteklerin durumu görünür.
// Değişikliği uygulayan veritabanı fonksiyonu: gelir_karar().
internal sealed class UcGelirOnay : UserControl, IYenilenen
{
    private readonly Hesap hesap;
    private readonly bool kararVerebilir;
    private readonly Label baslik;
    private readonly FlowLayoutPanel ust = new() { Dock = DockStyle.Top, AutoSize = true };
    private readonly List<Button> dugmeler = [];
    private readonly DataGridView tablo = EkranStili.YeniTablo("İstek", "İsteyen", "Değişiklik", "Şimdi", "İstenen", "Durum");

    public UcGelirOnay(Hesap hesap, bool kararVerebilir)
    {
        this.hesap = hesap;
        this.kararVerebilir = kararVerebilir;
        BackColor = EkranStili.Krem;
        tablo.Columns[2].FillWeight = 170;
        tablo.Columns[4].FillWeight = 190;
        tablo.Columns[1].Visible = tablo.Columns[3].Visible = kararVerebilir;
        tablo.Columns[5].Visible = !kararVerebilir;
        baslik = new Label
        {
            Text = "Admin onayına gidenler", AutoSize = true, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 11F, FontStyle.Bold), Margin = new Padding(3, 9, 12, 3)
        };
        ust.Controls.Add(baslik);
        if (kararVerebilir)
        {
            dugmeler.Add(EkranStili.YeniDugme("Onayla", () => Karar(true)));
            dugmeler.Add(EkranStili.YeniDugme("Reddet", () => Karar(false), anaIslem: false));
            ust.Controls.AddRange(dugmeler.ToArray());
        }
        Controls.Add(tablo);
        Controls.Add(ust);
    }

    public void Yenile()
    {
        tablo.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select to_char(o.istek_zamani, 'DD.MM HH24:MI'), c.ad_soyad, o.konu, o.eski, o.yeni,
                   case o.durum when 'Onaylandi' then 'Onaylandı' else o.durum end, o.id
            from gelir_onay o join calisan c on c.id = o.isteyen_id
            where not @bekleyen or o.durum = 'Bekliyor'
            order by o.durum <> 'Bekliyor', o.istek_zamani desc limit 50
            """, ("bekleyen", kararVerebilir)))
        {
            int satir = tablo.Rows.Add(s[..6]);
            tablo.Rows[satir].Tag = (int)s[6];
            foreach (DataGridViewCell hucre in tablo.Rows[satir].Cells) hucre.ToolTipText = hucre.Value?.ToString() ?? "";
            tablo.Rows[satir].Cells[5].Style.BackColor = (string)s[5] switch
            {
                "Bekliyor" => EkranStili.Sari, "Onaylandı" => EkranStili.Yesil, _ => EkranStili.Kirmizi
            };
        }
        if (!kararVerebilir)
        {
            tablo.ClearSelection();
            return;
        }
        // Admin sayfası: bekleyen varsa dikkat çeker, yoksa tek satıra iner
        bool varMi = tablo.Rows.Count > 0;
        baslik.Text = varMi ? $"⚠ Onayını bekleyen {tablo.Rows.Count} gelir değişikliği" : "Onay bekleyen gelir değişikliği yok.";
        ust.BackColor = varMi ? EkranStili.Sari : EkranStili.Krem;
        tablo.Visible = varMi;
        foreach (var d in dugmeler) d.Visible = varMi;
        Height = varMi ? Math.Min(260, 100 + 25 * tablo.Rows.Count) : 42;
    }

    private void Karar(bool onay)
    {
        if (tablo.SelectedRows.Count == 0 || tablo.SelectedRows[0].Tag is not int id)
        {
            MessageBox.Show(this, "Tablodan bir istek seçin.");
            return;
        }
        string? sonuc = null;
        if (Veritabani.Dene(this, () => sonuc = Veritabani.Deger<string>("select gelir_karar(@id, @onay, @ben)",
                ("id", id), ("onay", onay), ("ben", hesap.CalisanId))))
            MessageBox.Show(this, sonuc);
        Yenile();
    }
}
