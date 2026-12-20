namespace proje;

// Olası bir rötarda: aktarmalı yolcu ve maliyet analizi, uçak değişimi (aircraft swap),
// ekip kaydırma ve yedek atama (crew swap & standby).
internal sealed class UcRotarYonetimi : UserControl, IYenilenen
{
    private readonly DateTimePicker gun = new() { Format = DateTimePickerFormat.Short, Width = 105 };
    private readonly CheckBox aktarmali = new() { Text = "Sadece aktarmalı yolcusu olan", AutoSize = true, Margin = new Padding(6, 9, 3, 3) };
    private readonly ComboBox sefer = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 370 };
    private readonly NumericUpDown dakika = new() { Minimum = 0, Maximum = 1440, Increment = 15, Value = 120, Width = 80 };
    private readonly TextBox neden = new() { Width = 200, PlaceholderText = "Rötar nedeni" };
    private readonly Label maliyet = new() { Dock = DockStyle.Bottom, Height = 46, ForeColor = EkranStili.Lacivert, Font = new Font("Segoe UI", 10F, FontStyle.Bold) };
    private readonly DataGridView yolcular = EkranStili.YeniTablo("PNR", "Yolcu", "Aktarma", "Aktarma kalkış", "Kalan süre", "Durum", "Alternatif", "Otel", "İkram", "Tazminat", "Yeni bilet");
    private readonly DataGridView ucaklar = EkranStili.YeniTablo("Kuyruk no", "Model", "Koltuk", "Tür", "Takas edilen sefer", "Açıklama");
    private readonly DataGridView ekip = EkranStili.YeniTablo("Ad soyad", "Görev", "Görev süresi (şimdi)", "Rötarla", "FTL durumu");
    private readonly DataGridView secenekler = EkranStili.YeniTablo("Aday", "Seçenek", "Açıklama");
    private readonly bool duzenleyebilir;

    private sealed record SeferSecimi(int Id, string Metin, int Aktarmali)
    {
        public override string ToString() => Metin;
    }

    public UcRotarYonetimi(bool duzenleyebilir)
    {
        this.duzenleyebilir = duzenleyebilir;
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);

        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(EkranStili.Etiket("Tarih"));
        ust.Controls.Add(gun);
        ust.Controls.Add(aktarmali);
        ust.Controls.Add(EkranStili.Etiket("Sefer"));
        ust.Controls.Add(sefer);
        ust.Controls.Add(new Label { Text = "Rötar (dk)", AutoSize = true, Margin = new Padding(10, 9, 3, 3) });
        ust.Controls.Add(dakika);
        ust.Controls.Add(EkranStili.YeniDugme("Analiz Et", Analiz));
        if (duzenleyebilir)
        {
            ust.Controls.Add(neden);
            ust.Controls.Add(EkranStili.YeniDugme("Rötarı Kaydet", () => { RotariKaydet(); Yenile(); }, anaIslem: false));
        }

        var duzen = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2 };
        duzen.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 55));
        duzen.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 45));
        duzen.RowStyles.Add(new RowStyle(SizeType.Percent, 42));
        duzen.RowStyles.Add(new RowStyle(SizeType.Percent, 58));

        var yolcuKutusu = Kutu("1) Bağlantılı yolcu (transfer) analizi", yolcular);
        yolcuKutusu.Controls.Add(maliyet);
        duzen.Controls.Add(yolcuKutusu, 0, 0);
        duzen.SetColumnSpan(yolcuKutusu, 2);

        var ucakKutusu = Kutu("2) Uçak değişimi (aircraft swap)", ucaklar);
        if (duzenleyebilir) DugmeEkle(ucakKutusu, "Seçili Uçağı Ata", UcakDegistir);
        duzen.Controls.Add(ucakKutusu, 0, 1);

        var ekipKutusu = new GroupBox { Text = "3) Ekip kaydırma ve yedek atama", Dock = DockStyle.Fill, ForeColor = EkranStili.Lacivert };
        var ekipBolme = new SplitContainer { Dock = DockStyle.Fill, Orientation = Orientation.Horizontal };
        ekipBolme.Panel1.Controls.Add(ekip);
        ekipBolme.Panel2.Controls.Add(secenekler);
        ekipKutusu.Controls.Add(ekipBolme);
        if (duzenleyebilir) DugmeEkle(ekipKutusu, "Seçeneği Uygula", EkipDegistir);
        duzen.Controls.Add(ekipKutusu, 1, 1);

        Controls.Add(duzen);
        Controls.Add(ust);

        ekip.SelectionChanged += (_, _) => SecenekleriGoster();
        gun.ValueChanged += (_, _) => Yenile();
        aktarmali.CheckedChanged += (_, _) => Yenile();
        sefer.SelectedIndexChanged += (_, _) => Analiz();
    }

    public void Yenile()
    {
        int? onceki = SeciliSefer;
        SeferleriYukle();
        // Seçim korunur; ilk açılışta aktarmalı yolcusu olan ilk sefer seçilir ve analiz kendiliğinden gelir
        sefer.SelectedItem = sefer.Items.Cast<SeferSecimi>().FirstOrDefault(s => s.Id == onceki)
            ?? sefer.Items.Cast<SeferSecimi>().FirstOrDefault(s => s.Aktarmali > 0) ?? sefer.Items.Cast<SeferSecimi>().FirstOrDefault();
        if (sefer.Items.Count == 0) Analiz();
    }

    private static GroupBox Kutu(string baslik, DataGridView tablo)
    {
        var kutu = new GroupBox { Text = baslik, Dock = DockStyle.Fill, ForeColor = EkranStili.Lacivert, Padding = new Padding(6) };
        kutu.Controls.Add(tablo);
        return kutu;
    }

    private static void DugmeEkle(GroupBox kutu, string metin, Action islem)
    {
        var alt = new FlowLayoutPanel { Dock = DockStyle.Bottom, AutoSize = true };
        alt.Controls.Add(EkranStili.YeniDugme(metin, islem));
        kutu.Controls.Add(alt);
    }

    private void SeferleriYukle()
    {
        sefer.Items.Clear();
        foreach (var s in Veritabani.Oku("""
            select s.id, to_char(s.kalkis_zamani, 'HH24:MI') || '  ' || s.sefer_no || '  ' || k.kod || '→' || v.kod
                         || '  ' || u.kuyruk_no || case when s.gecikme_dakika > 0 then '  (+' || s.gecikme_dakika || ' dk)' else '' end
                         || case when a.sayi > 0 then '  • ' || a.sayi || ' aktarmalı yolcu' else '' end, a.sayi
            from sefer s
            cross join lateral (select count(*)::int as sayi from rotar_etkisi(s.id, s.gecikme_dakika)) a
            join havalimani k on k.id = s.kalkis_id join havalimani v on v.id = s.varis_id
            join ucak u on u.id = s.ucak_id
            where s.durum = 'Planlandi' and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now() - interval '1 hour'
              and s.kalkis_zamani::date = @gun and (not @aktarmali or a.sayi > 0)
            order by s.kalkis_zamani
            """, ("gun", DateOnly.FromDateTime(gun.Value)), ("aktarmali", aktarmali.Checked)))
            sefer.Items.Add(new SeferSecimi((int)s[0], (string)s[1], (int)s[2]));
    }

    private int? SeciliSefer => (sefer.SelectedItem as SeferSecimi)?.Id;

    private void Analiz()
    {
        yolcular.Rows.Clear();
        ucaklar.Rows.Clear();
        ekip.Rows.Clear();
        secenekler.Rows.Clear();
        maliyet.Text = "Bu tarihte kalkmamış sefer yok. Başka bir tarih seçin.";
        if (SeciliSefer is not int id) return;
        int dk = (int)dakika.Value;

        decimal otel = 0, ikram = 0, tazminat = 0, bilet = 0;
        int kacan = 0;
        foreach (var s in Veritabani.Oku("""
            select pnr, yolcu, aktarma_sefer, to_char(aktarma_kalkis, 'DD.MM HH24:MI'), kalan_dk, kaciriyor, alternatif,
                   otel, ikram, tazminat, yeni_bilet
            from rotar_etkisi(@id, @dk) order by kaciriyor desc, aktarma_kalkis
            """, ("id", id), ("dk", dk)))
        {
            bool kaciriyor = (bool)s[5];
            int satir = yolcular.Rows.Add(s[0], s[1], s[2], s[3], EkranStili.SaatDakika(Math.Max(0, (int)s[4])) + (((int)s[4]) < 0 ? " (geç)" : ""),
                kaciriyor ? "Aktarmayı kaçırıyor" : "Yetişiyor", s[6], $"{s[7]:N0}", $"{s[8]:N0}", $"{s[9]:N0}", $"{s[10]:N0}");
            yolcular.Rows[satir].DefaultCellStyle.BackColor = kaciriyor ? EkranStili.Kirmizi : EkranStili.Yesil;
            if (!kaciriyor) continue;
            kacan++;
            otel += (decimal)s[7]; ikram += (decimal)s[8]; tazminat += (decimal)s[9]; bilet += (decimal)s[10];
        }
        maliyet.Text = yolcular.Rows.Count == 0
            ? "Bu seferde aktarmalı yolcu yok, bağlantı kaçıran olmaz. (Aktarmalı yolcular için soldaki kutuyu işaretleyin.)"
            : $"{yolcular.Rows.Count} aktarmalı yolcudan {kacan} kişi bağlantısını kaçırıyor.  Maliyet: otel {otel:N0} + ikram {ikram:N0} + tazminat {tazminat:N0} + yeni bilet {bilet:N0} = {otel + ikram + tazminat + bilet:N0} TL";

        foreach (var s in Veritabani.Oku("""
            select kuyruk_no, model, kapasite, tur, coalesce(diger_sefer_no || ' (' || diger_yolcu || ' yolcu)', '-'), aciklama,
                   ucak_id, diger_sefer
            from ucak_degisim_adaylari(@id) order by tur, kuyruk_no
            """, ("id", id)))
            ucaklar.Rows[ucaklar.Rows.Add(s[..6])].Tag = ((int)s[6], s[7] as int?);

        foreach (var s in Veritabani.Oku("""
            select ad_soyad, gorev, fdp_simdi, fdp_rotarli, coalesce(ihlal, 'Uygun'), calisan_id
            from rotar_ekip_riski(@id, @dk)
            """, ("id", id), ("dk", dk)))
        {
            int satir = ekip.Rows.Add(s[0], s[1], s[2] is int a ? EkranStili.SaatDakika(a) : "-",
                s[3] is int b ? EkranStili.SaatDakika(b) : "-", s[4]);
            ekip.Rows[satir].Tag = (int)s[5];
            if ((string)s[4] != "Uygun") ekip.Rows[satir].DefaultCellStyle.BackColor = EkranStili.Kirmizi;
        }
        ekip.ClearSelection();
        secenekler.Rows.Clear();
    }

    private void SecenekleriGoster()
    {
        secenekler.Rows.Clear();
        // SelectionChanged anında CurrentRow henüz eski satır olabilir; bu yüzden SelectedRows kullanılır
        if (SeciliSefer is not int id || ekip.SelectedRows.Count == 0 || ekip.SelectedRows[0].Tag is not int calisan) return;
        foreach (var s in Veritabani.Oku("""
            select ad_soyad, tur, aciklama, calisan_id, diger_sefer from ekip_kaydirma_adaylari(@id, @c)
            """, ("id", id), ("c", calisan)))
            secenekler.Rows[secenekler.Rows.Add(s[..3])].Tag = ((int)s[3], s[4] as int?);
    }

    // Uçak ya da ekip işlemi yapılmadan önce rötar veritabanına işlenir (FTL ve kapılar buna göre hesaplanır).
    private void RotariKaydet()
    {
        if (SeciliSefer is not int id) return;
        int etkilenen = Veritabani.Deger<int>("select rotar_kaydet(@id, @dk, @neden)",
            ("id", id), ("dk", (int)dakika.Value), ("neden", neden.Text.Trim()));
        MessageBox.Show(this, $"Rötar kaydedildi. Zincirleme etkilenen sefer: {etkilenen}. Kapılar yeniden atandı.");
    }

    private void UcakDegistir()
    {
        if (SeciliSefer is not int id || ucaklar.CurrentRow?.Tag is not ValueTuple<int, int?> ucakSecimi) return;
        var (ucak, diger) = ucakSecimi;
        string ozet = diger is null
            ? $"{ucaklar.CurrentRow.Cells[0].Value} uçağı bu sefere ve uçağın günün kalan seferlerine atansın mı?"
            : $"{ucaklar.CurrentRow.Cells[0].Value} ile takas yapılsın mı? {ucaklar.CurrentRow.Cells[4].Value} seferi gecikmeli uçağı alacak.";
        if (MessageBox.Show(this, ozet, "Uçak değişimi", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
        Veritabani.Dene(this, () =>
        {
            Veritabani.Calistir("select ucak_degistir(@id, @ucak, @diger)",
                ("id", id), ("ucak", ucak), ("diger", (object?)diger ?? DBNull.Value));
            MessageBox.Show(this, "Uçak değişimi yapıldı.");
        });
        Yenile();
    }

    private void EkipDegistir()
    {
        if (SeciliSefer is not int id || ekip.CurrentRow?.Tag is not int eski ||
            secenekler.CurrentRow?.Tag is not ValueTuple<int, int?> secim)
        {
            MessageBox.Show(this, "Üstteki tablodan bir ekip üyesi, alttakinden bir seçenek seçin.");
            return;
        }
        var (yeni, digerSefer) = secim;
        if (Veritabani.Deger<int>("select gecikme_dakika from sefer where id = @id", ("id", id)) != (int)dakika.Value &&
            MessageBox.Show(this, "Rötar henüz kaydedilmedi. Önce kaydedilsin mi?", "Rötar",
                MessageBoxButtons.YesNo) == DialogResult.Yes)
            RotariKaydet();
        Veritabani.Dene(this, () =>
        {
            if (digerSefer is int diger)
                Veritabani.Calistir("select ekip_takas(@id, @eski, @diger, @yeni)",
                    ("id", id), ("eski", eski), ("diger", diger), ("yeni", yeni));
            else if (Veritabani.Deger<string>("select standby_devreye_al(@id, @eski, 'Rötar: mesai dolmak üzere', @yeni)",
                         ("id", id), ("eski", eski), ("yeni", yeni)) is null)
            {
                MessageBox.Show(this, "Seçilen nöbetçi artık uygun değil. Analizi yenileyin.");
                return;
            }
            MessageBox.Show(this, "Ekip değişikliği yapıldı.");
        });
        Analiz();
    }
}
