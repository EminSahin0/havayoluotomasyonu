namespace proje;

// Vardiya planı (Bakım, Satış ve Havalimanı şefleri). Kayıtlar vardiya tablosunda tutulur.
// Kurallar (izin, 11 saat ara, haftada en fazla 6 vardiya) vardiya_kural tetikleyicisindedir.
internal sealed class UcVardiya : UserControl, IYenilenen
{
    private static readonly (string Kod, string Ad)[] Turler =
        [("Sabah", "Sabah  05:00 – 13:00"), ("Aksam", "Akşam  13:00 – 21:00"), ("Gece", "Gece  21:00 – 05:00")];

    private readonly int departman;
    private readonly List<(int Id, string Ad)> calisanlar;
    private readonly DateTimePicker ilk = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly DateTimePicker son = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly ComboBox kisi = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 180 };
    private readonly ComboBox tur = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 160 };
    private readonly Label ozet = new() { Dock = DockStyle.Bottom, Height = 28, ForeColor = EkranStili.Lacivert, TextAlign = ContentAlignment.MiddleLeft };
    private readonly DataGridView tablo = EkranStili.YeniTablo("Tarih", "Gün", "Çalışan", "Vardiya", "Başlangıç", "Bitiş", "Süre", "Haftalık toplam");

    public UcVardiya(Hesap sef)
    {
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        departman = Veritabani.Deger<int>("select departman_id from calisan where id = @id", ("id", sef.CalisanId));
        calisanlar = Veritabani.Oku("select id, ad_soyad from calisan where departman_id = @d and durum = 'Aktif' order by ad_soyad", ("d", departman))
            .Select(s => ((int)s[0], (string)s[1])).ToList();
        son.Value = DateTime.Today.AddDays(6);
        kisi.Items.Add("Tüm çalışanlar");
        kisi.Items.AddRange(calisanlar.Select(c => (object)c.Ad).ToArray());
        kisi.SelectedIndex = 0;
        tur.Items.Add("Tüm vardiyalar");
        tur.Items.AddRange(Turler.Select(t => (object)t.Ad).ToArray());
        tur.SelectedIndex = 0;

        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        foreach (var (etiket, kutu) in new (string, Control)[] { ("Tarih", ilk), ("–", son), ("Çalışan", kisi), ("Vardiya", tur) })
        {
            ust.Controls.Add(EkranStili.Etiket(etiket));
            ust.Controls.Add(kutu);
        }
        var islem = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        islem.Controls.Add(EkranStili.YeniDugme("Vardiya Ekle", () => Duzenle(null)));
        islem.Controls.Add(EkranStili.YeniDugme("Seçiliyi Düzenle", () => { if (Secili() is int id) Duzenle(id); }, anaIslem: false));
        islem.Controls.Add(EkranStili.YeniDugme("Seçiliyi Sil", () =>
        {
            if (Secili() is not int id) return;
            Veritabani.Calistir("delete from vardiya where id = @id", ("id", id));
            Yenile();
        }, anaIslem: false));
        islem.Controls.Add(EkranStili.YeniDugme("Seçili Aralığı Otomatik Planla", () =>
        {
            int n = Veritabani.Deger<int>("select vardiya_planla(@d, @ilk, @son)", ("d", departman),
                ("ilk", DateOnly.FromDateTime(ilk.Value)), ("son", DateOnly.FromDateTime(son.Value)));
            MessageBox.Show(this, $"{n} vardiya eklendi. Dolu günlere, izinlilere ve dinlenme süresi yetmeyenlere dokunulmadı.");
            Yenile();
        }));
        Controls.Add(tablo);
        Controls.Add(ozet);
        Controls.Add(islem);
        Controls.Add(ust);
        ilk.ValueChanged += (_, _) => { if (son.Value.Date < ilk.Value.Date) son.Value = ilk.Value; else Yenile(); };
        son.ValueChanged += (_, _) => Yenile();
        kisi.SelectedIndexChanged += (_, _) => Yenile();
        tur.SelectedIndexChanged += (_, _) => Yenile();
    }

    private int? Secili()
    {
        if (tablo.SelectedRows.Count > 0 && tablo.SelectedRows[0].Tag is int id) return id;
        MessageBox.Show(this, "Tablodan bir vardiya seçin.");
        return null;
    }

    public void Yenile()
    {
        tablo.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select v.tarih, c.ad_soyad, v.tur,
                   (select count(*) from vardiya w where w.calisan_id = v.calisan_id
                      and date_trunc('week', w.tarih) = date_trunc('week', v.tarih))::int * 8, v.id
            from vardiya v join calisan c on c.id = v.calisan_id
            where c.departman_id = @d and v.tarih between @ilk and @son and (@kisi = 0 or c.id = @kisi) and (@tur = '' or v.tur = @tur)
            order by v.tarih, array_position(array['Sabah', 'Aksam', 'Gece'], v.tur::text), c.ad_soyad
            """, ("d", departman), ("ilk", DateOnly.FromDateTime(ilk.Value)), ("son", DateOnly.FromDateTime(son.Value)),
            ("kisi", kisi.SelectedIndex > 0 ? calisanlar[kisi.SelectedIndex - 1].Id : 0),
            ("tur", tur.SelectedIndex > 0 ? Turler[tur.SelectedIndex - 1].Kod : "")))
        {
            var tarih = (DateOnly)s[0];
            var (ad, bas, bit) = (string)s[2] switch
            {
                "Sabah" => ("Sabah", "05:00", "13:00"), "Aksam" => ("Akşam", "13:00", "21:00"), _ => ("Gece", "21:00", "05:00 (ertesi gün)")
            };
            int i = tablo.Rows.Add($"{tarih:dd.MM.yyyy}", $"{tarih:dddd}", s[1], ad, bas, bit, "8 saat", $"{s[3]} saat");
            tablo.Rows[i].Tag = (int)s[4];
            tablo.Rows[i].Cells[3].Style.BackColor = ad switch
            {
                "Sabah" => EkranStili.Sari, "Akşam" => EkranStili.Mavi, _ => Color.FromArgb(205, 205, 225)
            };
        }
        tablo.ClearSelection();
        ozet.Text = $"{tablo.Rows.Count} vardiya • Kurallar: izinliye vardiya yazılmaz, iki vardiya arası en az 11 saat, haftada en fazla 6 vardiya (48 saat).";
    }

    private void Duzenle(int? id)
    {
        var mevcut = id is int x
            ? Veritabani.Oku("select c.ad_soyad, v.tarih, v.tur from vardiya v join calisan c on c.id = v.calisan_id where v.id = @id", ("id", x))[0]
            : null;
        var d = EkranStili.SecimFormu(this, id is null ? "Vardiya Ekle" : "Vardiyayı Düzenle",
            ("Çalışan", calisanlar.Select(c => c.Ad).ToArray(), (string?)mevcut?[0] ?? (kisi.SelectedIndex > 0 ? kisi.Text : "")),
            ("Tarih", null, mevcut is null ? ilk.Value.ToShortDateString() : ((DateOnly)mevcut[1]).ToShortDateString()),
            ("Vardiya ve saati", Turler.Select(t => t.Ad).ToArray(), Turler.FirstOrDefault(t => t.Kod == (string?)mevcut?[2]).Ad ?? Turler[0].Ad));
        if (d is null) return;
        if (!DateTime.TryParse(d[1], out var tarih))
        {
            MessageBox.Show(this, "Geçerli bir tarih girin.");
            return;
        }
        var p = new (string, object)[]
        {
            ("c", calisanlar.First(c => c.Ad == d[0]).Id), ("t", DateOnly.FromDateTime(tarih)),
            ("tur", Turler.First(t => t.Ad == d[2]).Kod), ("id", id ?? 0)
        };
        Veritabani.Dene(this, () => Veritabani.Calistir(id is null
            ? "insert into vardiya (calisan_id, tarih, tur) values (@c, @t, @tur)"
            : "update vardiya set calisan_id = @c, tarih = @t, tur = @tur where id = @id", p));
        Yenile();
    }
}
