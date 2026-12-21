using System.Text.Json;

namespace proje;

// Gelir Yönetimi ve Network Planlama: hangi hatta hangi kapasitede uçak uçacağı,
// bilet fiyatı ve sezonluk tarifeler talep tahminine göre belirlenir. Analiz seçilen sezona göre süzülür;
// her değişiklik admin onayından geçer.
internal sealed class UcGelirYonetimi : UserControl, IYenilenen
{
    private readonly Hesap hesap;
    private readonly DataGridView hatlar = EkranStili.YeniTablo("Sefer", "Rota", "Model", "Koltuk", "Baz talep", "14 gün ort. satış",
        "Tahmini talep", "Talep / koltuk %", "Önerilen model", "Fiyat", "Sezon fiyatı", "Önerilen fiyat", "Satılan bilet", "Satış geliri (TL)");
    private readonly ComboBox sezonFiltre = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 270, Margin = new Padding(3, 7, 8, 3) };
    private readonly List<int?> sezonIdleri = [];
    private readonly List<Button> oneriDugmeleri = [];
    private readonly UcGelirOnay istekler;
    private bool doluyor;
    private readonly DataGridView sezonlar = EkranStili.YeniTablo("Sezon", "Başlangıç", "Bitiş", "Fiyat çarpanı", "Talep çarpanı");
    private readonly Label ozet = new() { Dock = DockStyle.Bottom, Height = 38, ForeColor = EkranStili.Lacivert, TextAlign = ContentAlignment.MiddleLeft };

    public UcGelirYonetimi(Hesap hesap, bool duzenleyebilir)
    {
        this.hesap = hesap;
        istekler = new UcGelirOnay(hesap, kararVerebilir: false) { Dock = DockStyle.Fill };
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        var hatUst = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        hatUst.Controls.Add(new Label
        {
            Text = "Hat analizi ve talep tahmini", AutoSize = true, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 11F, FontStyle.Bold), Margin = new Padding(3, 9, 12, 3)
        });
        hatUst.Controls.Add(EkranStili.Etiket("Sezon"));
        hatUst.Controls.Add(sezonFiltre);
        sezonFiltre.SelectedIndexChanged += (_, _) => { if (!doluyor) HatlariGoster(); };
        if (duzenleyebilir)
        {
            oneriDugmeleri.Add(EkranStili.YeniDugme("Önerilen Fiyatı Onaya Gönder", FiyatIste));
            oneriDugmeleri.Add(EkranStili.YeniDugme("Önerilen Uçağı Onaya Gönder", ModelIste));
            hatUst.Controls.AddRange(oneriDugmeleri.ToArray());
            hatUst.Controls.Add(EkranStili.YeniDugme("Baz Talebi Düzenle", TalepDuzenle, anaIslem: false));
        }
        var sezonUst = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        sezonUst.Controls.Add(new Label
        {
            Text = "Sezonluk tarifeler", AutoSize = true, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 11F, FontStyle.Bold), Margin = new Padding(3, 9, 12, 3)
        });
        if (duzenleyebilir)
        {
            sezonUst.Controls.Add(EkranStili.YeniDugme("Sezon Ekle", () => SezonDuzenle(null)));
            sezonUst.Controls.Add(EkranStili.YeniDugme("Düzenle", () =>
            {
                if (sezonlar.SelectedRows.Count > 0 && sezonlar.SelectedRows[0].Tag is int id) SezonDuzenle(id);
                else MessageBox.Show(this, "Tablodan bir sezon seçin.");
            }, anaIslem: false));
            sezonUst.Controls.Add(EkranStili.YeniDugme("Sil", SezonSil, anaIslem: false));
            sezonUst.Controls.Add(EkranStili.YeniDugme("Seferlere Uygula", () => Iste("Tarife", null, new { }), anaIslem: false));
        }
        // Hat analizi tablosu alanın üçte ikisini kullanır; satırlar ve yazılar da büyütüldü
        hatlar.Font = sezonlar.Font = new Font("Segoe UI", 10F);
        hatlar.RowTemplate.Height = 30;
        hatlar.ColumnHeadersHeight = 46;
        // Rota sütunu havalimanı adı ve koduyla uzun olduğundan geniş, sayı sütunları dar tutulur
        float[] genislik = [60, 285, 85, 60, 65, 70, 70, 75, 85, 65, 70, 75, 65, 90];
        for (int i = 0; i < genislik.Length; i++) hatlar.Columns[i].FillWeight = genislik[i];
        var bolme = new SplitContainer { Dock = DockStyle.Fill, Orientation = Orientation.Horizontal, Size = new Size(800, 600), SplitterDistance = 400 };
        bolme.Panel1.Controls.Add(hatlar);
        bolme.Panel1.Controls.Add(ozet);
        bolme.Panel1.Controls.Add(hatUst);
        // Altta solda sezonlar, sağda onay istekleri
        var alt = new SplitContainer { Dock = DockStyle.Fill, Size = new Size(800, 150), SplitterDistance = 430 };
        alt.Panel1.Controls.Add(sezonlar);
        alt.Panel1.Controls.Add(sezonUst);
        alt.Panel2.Controls.Add(istekler);
        bolme.Panel2.Controls.Add(alt);
        Controls.Add(bolme);
    }

    public void Yenile()
    {
        // Seçili sezon korunarak filtre listesi yeniden doldurulur
        int? secili = sezonFiltre.SelectedIndex > 0 ? sezonIdleri[sezonFiltre.SelectedIndex] : null;
        doluyor = true;
        sezonFiltre.Items.Clear();
        sezonIdleri.Clear();
        sezonFiltre.Items.Add("Güncel (önümüzdeki hafta)");
        sezonIdleri.Add(null);
        foreach (var s in Veritabani.Oku("""
            select ad || ' (' || to_char(baslangic, 'DD.MM.YY') || ' – ' || to_char(bitis, 'DD.MM.YY') || ')', id
            from sezon_tarifesi order by baslangic
            """))
        {
            sezonFiltre.Items.Add(s[0]);
            sezonIdleri.Add((int)s[1]);
        }
        sezonFiltre.SelectedIndex = Math.Max(0, sezonIdleri.IndexOf(secili));
        doluyor = false;

        HatlariGoster();
        SezonlariGoster();
        istekler.Yenile();
    }

    private void HatlariGoster()
    {
        int? secim = sezonIdleri[sezonFiltre.SelectedIndex];
        hatlar.Rows.Clear();
        decimal gelir = 0;
        int satilan = 0;
        string sezon = "";
        foreach (var s in Veritabani.Oku("""
            select sefer_no, rota_uzun, model, kapasite, gunluk_talep, gecmis_ort, tahmin, doluluk, onerilen_model,
                   fiyat::int, sezon_fiyati::int, onerilen_fiyat::int, satilan, satis_geliri, id, sezon, sezon_carpani
            from gelir_analizi(@sezon::int) order by sefer_no
            """, ("sezon", (object?)secim ?? DBNull.Value)))
        {
            satilan += (int)s[12];
            gelir += (decimal)s[13];
            s[13] = $"{s[13]:N0}";
            int satir = hatlar.Rows.Add(s[..14]);
            hatlar.Rows[satir].Tag = (int)s[14];
            decimal doluluk = Convert.ToDecimal(s[7]);
            if (doluluk >= 95 || doluluk < 50)
                hatlar.Rows[satir].Cells[7].Style.BackColor = doluluk >= 95 ? EkranStili.Kirmizi : EkranStili.Sari;
            if (!Equals(s[2], s[8])) hatlar.Rows[satir].Cells[8].Style.BackColor = EkranStili.Sari;
            if ((int)s[9] != (int)s[11]) hatlar.Rows[satir].Cells[11].Style.BackColor = EkranStili.Sari;
            sezon = $"{s[15]} (fiyat ×{s[16]})";
        }
        hatlar.ClearSelection();
        // Öneri güncel sezona göre verilir; başka sezon seçiliyken ekran yalnızca inceleme içindir
        foreach (var d in oneriDugmeleri) d.Enabled = secim is null;
        ozet.Text = $"Sezon: {sezon}. {(secim is null ? "Önümüzdeki 14 günde" : "Sezon boyunca")} satılan {satilan} bilet, gelir {gelir:N0} TL." +
                    (secim is null ? "" : " Fiyat / uçak önerisi göndermek için sezonu \"Güncel\" yapın.") +
                    "\nTalep / koltuk = tahmini günlük talep ÷ uçağın koltuğu; %100'ü geçmesi koltuktan fazla yolcu talebi var demektir. ≥%95 fiyat +%15, ≥%85 +%8, <%65 −%5, <%50 −%12.";
    }

    private void SezonlariGoster()
    {
        sezonlar.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select ad, to_char(baslangic, 'DD.MM.YYYY'), to_char(bitis, 'DD.MM.YYYY'), carpan, talep_carpani, id,
                   current_date between baslangic and bitis
            from sezon_tarifesi order by baslangic
            """))
        {
            int satir = sezonlar.Rows.Add(s[..5]);
            sezonlar.Rows[satir].Tag = (int)s[5];
            if ((bool)s[6]) sezonlar.Rows[satir].DefaultCellStyle.BackColor = EkranStili.Yesil;
        }
        sezonlar.ClearSelection();
    }

    private int? SeciliHat()
    {
        if (hatlar.SelectedRows.Count > 0 && hatlar.SelectedRows[0].Tag is int id) return id;
        MessageBox.Show(this, "Tablodan bir hat seçin.");
        return null;
    }

    // Değişiklikler doğrudan uygulanmaz: gelir_istek() kaydeder, admin onaylayınca gelir_karar() uygular.
    private void Iste(string tur, int? hedef, object veri)
    {
        if (Veritabani.Dene(this, () => Veritabani.Calistir("select gelir_istek(@tur, @hedef::int, @veri::jsonb, @ben)",
                ("tur", tur), ("hedef", (object?)hedef ?? DBNull.Value), ("veri", JsonSerializer.Serialize(veri)), ("ben", hesap.CalisanId))))
            MessageBox.Show(this, "İstek admin onayına gönderildi. Onaylanınca uygulanır.");
        Yenile();
    }

    private void FiyatIste()
    {
        if (SeciliHat() is not int id) return;
        var satir = hatlar.SelectedRows[0];
        if (MessageBox.Show(this, $"{satir.Cells[0].Value} hattının fiyatı {satir.Cells[9].Value} TL yerine {satir.Cells[11].Value} TL olsun mu? " +
                "Admin onaylarsa business fiyatı aynı oranda değişir, gelecek seferlere sezon çarpanıyla yansır.", "Fiyat",
                MessageBoxButtons.YesNo) == DialogResult.Yes) Iste("Fiyat", id, new { });
    }

    private void ModelIste()
    {
        if (SeciliHat() is not int id) return;
        var satir = hatlar.SelectedRows[0];
        if (Equals(satir.Cells[2].Value, satir.Cells[8].Value))
        {
            MessageBox.Show(this, "Bu hatta zaten önerilen model uçuyor.");
            return;
        }
        if (MessageBox.Show(this, $"{satir.Cells[0].Value} hattının tarifedeki uçak modeli {satir.Cells[8].Value} olsun mu? " +
                "Admin onaylarsa yeni oluşturulacak seferlere uygulanır; filo ataması operasyon tarafından yapılır.", "Kapasite",
                MessageBoxButtons.YesNo) == DialogResult.Yes) Iste("Ucak", id, new { });
    }

    private void TalepDuzenle()
    {
        if (SeciliHat() is not int id) return;
        var d = EkranStili.SecimFormu(this, "Baz Talep", ("Günlük beklenen yolcu", null, hatlar.SelectedRows[0].Cells[4].Value?.ToString() ?? "0"));
        if (d is null) return;
        if (!int.TryParse(d[0], out int talep) || talep < 0)
        {
            MessageBox.Show(this, "Geçerli bir sayı girin.");
            return;
        }
        Iste("Talep", id, new { talep });
    }

    // Silme de doğrudan yapılmaz: admin onaylayınca gelir_karar() sezonu siler
    private void SezonSil()
    {
        if (sezonlar.SelectedRows.Count == 0 || sezonlar.SelectedRows[0].Tag is not int id)
        {
            MessageBox.Show(this, "Tablodan bir sezon seçin.");
            return;
        }
        if (MessageBox.Show(this, $"\"{sezonlar.SelectedRows[0].Cells[0].Value}\" sezonu silinsin mi?\n" +
                "İstek admin onayına gider. Onaylanınca sezon silinir; sefer fiyatları \"Seferlere Uygula\" ile güncellenir.",
                "Sezonu Sil", MessageBoxButtons.YesNo) == DialogResult.Yes)
            Iste("SezonSil", id, new { });
    }

    private void SezonDuzenle(int? id)
    {
        var mevcut = id is int i ? Veritabani.Oku("select ad, baslangic, bitis, carpan, talep_carpani from sezon_tarifesi where id = @id", ("id", i))[0] : null;
        var d = EkranStili.SecimFormu(this, id is null ? "Yeni Sezon" : "Sezonu Düzenle",
            ("Sezon adı", null, (string?)mevcut?[0] ?? ""),
            ("Başlangıç", null, mevcut is null ? DateTime.Today.ToShortDateString() : ((DateOnly)mevcut[1]).ToShortDateString()),
            ("Bitiş", null, mevcut is null ? DateTime.Today.AddMonths(1).ToShortDateString() : ((DateOnly)mevcut[2]).ToShortDateString()),
            ("Fiyat çarpanı (ör. 1,25)", null, mevcut?[3].ToString() ?? "1,00"),
            ("Talep çarpanı (ör. 1,20)", null, mevcut?[4].ToString() ?? "1,00"));
        if (d is null) return;
        if (!DateTime.TryParse(d[1], out var bas) || !DateTime.TryParse(d[2], out var bit) || bit < bas ||
            !decimal.TryParse(d[3], out var carpan) || !decimal.TryParse(d[4], out var talep) ||
            carpan is < 0.5m or > 3m || talep <= 0)
        {
            MessageBox.Show(this, "Tarihleri ve çarpanları kontrol edin (fiyat çarpanı 0,5 – 3 arası).");
            return;
        }
        Iste("Sezon", id, new { ad = d[0], bas = bas.ToString("yyyy-MM-dd"), bit = bit.ToString("yyyy-MM-dd"), carpan, talep });
    }
}
