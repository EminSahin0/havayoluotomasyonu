namespace proje;

// Ekip planlama: günün ekipleri, filtreler, otomatik planlama ve kişi değiştirme.
// Uygunluk ve takas kuralları veritabanındadır: ekip_degisim_adaylari(), ekip_degistir().
internal sealed class UcEkipPlanlama : UserControl, IYenilenen
{
    private readonly DateTimePicker gun = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly TextBox seferNo = new() { Width = 90, PlaceholderText = "AK101" };
    private readonly TextBox kisi = new() { Width = 130, PlaceholderText = "Çalışan adı" };
    private readonly ComboBox gorev = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 120 };
    private readonly ComboBox seferSayisi = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 100 };
    private readonly Label ozet = new() { Dock = DockStyle.Bottom, Height = 26, ForeColor = EkranStili.Lacivert, TextAlign = ContentAlignment.MiddleLeft };
    private readonly DataGridView tablo = EkranStili.YeniTablo("Kalkış", "Sefer", "Rota", "Uçak", "Çalışan", "Görev", "O gün kaç sefer");

    private sealed record Secim(int Sefer, int? Calisan);

    public UcEkipPlanlama(bool yazabilir)
    {
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        gorev.Items.AddRange(["Tüm görevler", "Kaptan", "Birinci Subay", "Kabin Amiri", "Kabin Memuru"]);
        gorev.SelectedIndex = 0;
        seferSayisi.Items.AddRange(["Tümü", "1 sefer", "2 sefer", "3 sefer", "4+ sefer"]);
        seferSayisi.SelectedIndex = 0;

        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        foreach (var (etiket, kutu) in new (string, Control)[]
                 { ("Tarih", gun), ("Sefer no", seferNo), ("Çalışan", kisi), ("Görev", gorev), ("Sefer sayısı", seferSayisi) })
        {
            ust.Controls.Add(EkranStili.Etiket(etiket));
            ust.Controls.Add(kutu);
        }
        if (yazabilir)
        {
            ust.Controls.Add(EkranStili.YeniDugme("Seçili Kişiyi Değiştir", KisiyiDegistir));
            ust.Controls.Add(EkranStili.YeniDugme("Otomatik Planla", OtomatikPlanla, anaIslem: false));
            tablo.CellDoubleClick += (_, e) => { if (e.RowIndex >= 0) KisiyiDegistir(); };
        }
        Controls.Add(tablo);
        Controls.Add(ozet);
        Controls.Add(ust);
        gun.ValueChanged += (_, _) => Yenile();
        seferNo.TextChanged += (_, _) => Yenile();
        kisi.TextChanged += (_, _) => Yenile();
        gorev.SelectedIndexChanged += (_, _) => Yenile();
        seferSayisi.SelectedIndexChanged += (_, _) => Yenile();
    }

    public void Yenile()
    {
        tablo.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select * from (
                select to_char(s.kalkis_zamani, 'DD.MM.YYYY HH24:MI') as kalkis, s.sefer_no, k.kod || ' → ' || v.kod, u.kuyruk_no,
                       coalesce(c.ad_soyad, '(ekip atanmamış)') as ad, coalesce(se.gorev, '-') as gorev,
                       count(*) over (partition by se.calisan_id)::int as sayi, s.id, se.calisan_id, s.kalkis_zamani
                from sefer s
                join havalimani k on k.id = s.kalkis_id join havalimani v on v.id = s.varis_id join ucak u on u.id = s.ucak_id
                left join sefer_ekibi se on se.sefer_id = s.id
                left join calisan c on c.id = se.calisan_id
                where s.kalkis_zamani::date = @gun and s.durum <> 'Iptal') x
            where sefer_no ilike '%' || @sefer || '%' and ad ilike '%' || @kisi || '%' and (@gorev = '' or gorev = @gorev)
              and (@sayi = 0 or calisan_id is not null and (sayi = @sayi or @sayi = 4 and sayi > 4))
            order by kalkis_zamani, sefer_no, array_position(array['Kaptan', 'Birinci Subay', 'Kabin Amiri', 'Kabin Memuru'], gorev::text), ad
            """, ("gun", DateOnly.FromDateTime(gun.Value)), ("sefer", seferNo.Text.Trim()), ("kisi", kisi.Text.Trim()),
            ("gorev", gorev.SelectedIndex > 0 ? gorev.Text : ""), ("sayi", seferSayisi.SelectedIndex)))
        {
            bool bos = s[8] is not int;
            int i = tablo.Rows.Add([.. s[..6], bos ? "-" : s[6]]);
            tablo.Rows[i].Tag = new Secim((int)s[7], s[8] as int?);
            if (bos) tablo.Rows[i].DefaultCellStyle.BackColor = EkranStili.Kirmizi;
        }
        tablo.ClearSelection();
        var secimler = tablo.Rows.Cast<DataGridViewRow>().Select(r => (Secim)r.Tag!).ToList();
        int kisiSayisi = secimler.Where(s => s.Calisan is not null).Select(s => s.Calisan).Distinct().Count();
        ozet.Text = $"{secimler.Select(s => s.Sefer).Distinct().Count()} sefer, {kisiSayisi} kişi, " +
                    $"{secimler.Count(s => s.Calisan is null)} ekipsiz sefer listeleniyor.";
    }

    private void KisiyiDegistir()
    {
        if (tablo.SelectedRows.Count == 0 || tablo.SelectedRows[0].Tag is not Secim secim)
        {
            MessageBox.Show(this, "Önce tablodan değiştirmek istediğiniz kişinin satırını seçin.");
            return;
        }
        if (secim.Calisan is not int eski)
        {
            MessageBox.Show(this, "Bu seferin ekibi yok. Önce \"Otomatik Planla\" ile ekip atayın.");
            return;
        }
        // Kalkmış ya da boarding'e geçmiş seferin ekibi değişmez; aday listesi açılmadan söylenir
        if (Veritabani.Deger<bool>("""
                select not (s.id = any (gunluk_gorev(@c, s.kalkis_zamani::date))) from sefer s where s.id = @s
                """, ("s", secim.Sefer), ("c", eski)))
        {
            MessageBox.Show(this, "Bu seferin kalkış saati geçmiş ya da boarding başlamış; ekibi değiştirilemez.");
            return;
        }
        var satir = tablo.SelectedRows[0];
        Cursor.Current = Cursors.WaitCursor;
        var adaylar = Veritabani.Oku("select ad_soyad, secenek, aciklama, calisan_id from ekip_degisim_adaylari(@s, @c)",
            ("s", secim.Sefer), ("c", eski));
        Cursor.Current = Cursors.Default;

        using var form = new Form
        {
            Text = "Ekip Değişikliği", StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.Sizable,
            MinimizeBox = false, MaximizeBox = false, ClientSize = new Size(760, 480), BackColor = EkranStili.Krem, Padding = new Padding(14)
        };
        var liste = EkranStili.YeniTablo("Aday", "Seçenek", "Açıklama");
        liste.Columns[0].FillWeight = 60;
        liste.Columns[1].FillWeight = 40;
        liste.Columns[2].FillWeight = 170;
        // Uygun aday yoksa liste boş görünmesin, nedenler doğrudan gösterilsin
        var hepsi = new CheckBox
        {
            Text = "Uygun olmayanları da nedeniyle göster", AutoSize = true, Dock = DockStyle.Bottom, Padding = new Padding(0, 6, 0, 6),
            Checked = adaylar.All(a => (string)a[1] == "Uygun değil")
        };
        var uygula = EkranStili.YeniDugme("Seçili Adayla Değiştir", () =>
        {
            if (liste.SelectedRows.Count == 0 || liste.SelectedRows[0].Tag is not int yeni) return;
            if (Veritabani.Dene(form, () => MessageBox.Show(form,
                    Veritabani.Deger<string>("select ekip_degistir(@s, @e, @y)", ("s", secim.Sefer), ("e", eski), ("y", yeni)),
                    "Ekip değiştirildi")))
                form.DialogResult = DialogResult.OK;
        });
        uygula.Dock = DockStyle.Bottom;
        form.Controls.Add(liste);
        form.Controls.Add(hepsi);
        form.Controls.Add(uygula);
        form.Controls.Add(new Label
        {
            Dock = DockStyle.Top, Height = 62, ForeColor = EkranStili.Lacivert,
            Text = $"{satir.Cells[0].Value}  •  {satir.Cells[1].Value}  {satir.Cells[2].Value}\n" +
                   $"Değişecek kişi: {satir.Cells[4].Value} ({satir.Cells[5].Value})\n" +
                   "Değişiklik, kişinin o günkü bütün seferlerine uygulanır."
        });
        hepsi.CheckedChanged += (_, _) => Doldur();
        liste.SelectionChanged += (_, _) => uygula.Enabled =
            liste.SelectedRows.Count > 0 && !Equals(liste.SelectedRows[0].Cells[1].Value, "Uygun değil");
        Doldur();
        if (form.ShowDialog(this) == DialogResult.OK) Yenile();

        void Doldur()
        {
            liste.Rows.Clear();
            foreach (var a in adaylar.Where(a => hepsi.Checked || (string)a[1] != "Uygun değil"))
            {
                int i = liste.Rows.Add(a[..3]);
                liste.Rows[i].Tag = (int)a[3];
                liste.Rows[i].DefaultCellStyle.BackColor = (string)a[1] switch
                {
                    "Uygun" => EkranStili.Yesil, "Takas" => EkranStili.Sari, _ => Color.FromArgb(235, 235, 235)
                };
            }
        }
    }

    // Planlama veritabanında yapılır: blok başına tam ekip, tip yetkisi, izin, sağlık raporu
    // ve FTL (görev / dinlenme süresi) kuralları kontrol edilir. Ardından nöbetçi ekip ayrılır.
    private void OtomatikPlanla()
    {
        var aralik = EkEkranlar.FormAc(this, "Planlama tarih aralığı", ["Başlangıç", "Bitiş"],
            [DateTime.Today.ToShortDateString(), DateTime.Today.AddDays(6).ToShortDateString()]);
        if (aralik is null) return;
        if (!DateTime.TryParse(aralik[0], out var ilk) || !DateTime.TryParse(aralik[1], out var son) ||
            son < ilk || (son - ilk).TotalDays > 30)
        {
            MessageBox.Show(this, "En fazla 31 günlük geçerli bir tarih aralığı girin.");
            return;
        }
        var p = new (string, object)[] { ("ilk", DateOnly.FromDateTime(ilk)), ("son", DateOnly.FromDateTime(son)) };
        Veritabani.Dene(this, () =>
        {
            var sonuc = Veritabani.Oku("select eklenen, eksik from ekip_planla(@ilk, @son)", p)[0];
            int nobetci = Veritabani.Deger<int>("select standby_planla(@ilk, @son)", p);
            MessageBox.Show(this, $"{sonuc[0]} görev ataması yapıldı, {nobetci} nöbetçi (standby) ayrıldı." +
                ((int)sonuc[1] > 0 ? $"\n{sonuc[1]} sefer için FTL kurallarına uygun yeterli personel bulunamadı." : ""));
        });
        Yenile();
    }
}
