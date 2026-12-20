namespace proje;

// Uçak içi arıza kayıtları ve teknisyen lisans yetkileri.
// Arızayı yalnızca o uçak modeli ve kategori (B1 mekanik / B2 avionik) için geçerli lisansı olan
// teknisyen kapatabilir; kontrol veritabanı tetikleyicisinde yapılır. Yetki listesini yalnızca bakım şefi görür.
internal sealed class UcArizaKayitlari : UserControl, IYenilenen
{
    private readonly Hesap hesap;
    private readonly bool yetkiGorur;
    private readonly DataGridView arizalar = EkranStili.YeniTablo("Tarih", "Uçak", "Sefer", "Bölüm", "Lisans", "Açıklama", "Uçuşa engel", "Bildiren", "Durum", "Kapatan / işlem");
    private readonly DataGridView yetkiler = EkranStili.YeniTablo("Teknisyen", "Lisans no", "Kategori", "Uçak modeli", "Geçerlilik");
    private readonly CheckBox kapalilar = new() { Text = "Kapanmışları da göster", AutoSize = true, Margin = new Padding(12, 9, 3, 3) };

    public UcArizaKayitlari(Hesap hesap)
    {
        this.hesap = hesap;
        yetkiGorur = hesap is { Departman: "Bakım", Sef: true };
        bool bakim = hesap.Departman == "Bakım";
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        arizalar.Columns[5].FillWeight = 220;

        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(EkranStili.YeniDugme("Yenile", Yenile, anaIslem: false));
        if (bakim) ust.Controls.Add(EkranStili.YeniDugme("Arızayı Kapat", Kapat));
        ust.Controls.Add(kapalilar);

        var yetkiUst = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        yetkiUst.Controls.Add(new Label
        {
            Text = "Teknisyen lisans yetkileri", AutoSize = true, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 11F, FontStyle.Bold), Margin = new Padding(3, 10, 12, 3)
        });
        yetkiUst.Controls.Add(EkranStili.YeniDugme("Yetki Ekle", YetkiEkle));

        var bolme = new SplitContainer { Dock = DockStyle.Fill, Orientation = Orientation.Horizontal, SplitterDistance = 280 };
        bolme.Panel1.Controls.Add(arizalar);
        bolme.Panel1.Controls.Add(ust);
        bolme.Panel2.Controls.Add(yetkiler);
        bolme.Panel2.Controls.Add(yetkiUst);
        bolme.Panel2Collapsed = !yetkiGorur;
        Controls.Add(bolme);
        kapalilar.CheckedChanged += (_, _) => Yenile();
    }

    public void Yenile()
    {
        arizalar.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select to_char(a.bildirim_zamani, 'DD.MM HH24:MI'), u.kuyruk_no || ' (' || m.ad || ')', coalesce(s.sefer_no, '-'),
                   a.bolum, a.kategori, a.aciklama, case when a.ucusa_engel then 'Evet' else 'Hayır' end, b.ad_soyad,
                   case a.durum when 'Acik' then 'Açık' else 'Kapandı' end,
                   coalesce(k.ad_soyad || ': ' || a.yapilan_islem, ''), a.id, a.ucusa_engel and a.durum = 'Acik'
            from ariza_kaydi a
            join ucak u on u.id = a.ucak_id join ucak_model m on m.id = u.model_id
            left join sefer s on s.id = a.sefer_id
            join calisan b on b.id = a.bildiren_id
            left join calisan k on k.id = a.kapatan_id
            where @hepsi or a.durum = 'Acik'
            order by a.durum, a.ucusa_engel desc, a.bildirim_zamani desc
            """, ("hepsi", kapalilar.Checked)))
        {
            int satir = arizalar.Rows.Add(s[..10]);
            arizalar.Rows[satir].Tag = (int)s[10];
            if ((bool)s[11]) arizalar.Rows[satir].DefaultCellStyle.BackColor = EkranStili.Kirmizi;
        }
        arizalar.ClearSelection();
        if (!yetkiGorur) return;

        yetkiler.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select c.ad_soyad, t.lisans_no, t.kategori, m.ad, to_char(t.gecerlilik, 'DD.MM.YYYY'), t.gecerlilik < current_date
            from teknisyen_yetkisi t join calisan c on c.id = t.calisan_id join ucak_model m on m.id = t.model_id
            order by c.ad_soyad, m.ad, t.kategori
            """))
        {
            int satir = yetkiler.Rows.Add(s[..5]);
            if ((bool)s[5]) yetkiler.Rows[satir].DefaultCellStyle.BackColor = EkranStili.Kirmizi;
        }
        yetkiler.ClearSelection();
    }

    private void Kapat()
    {
        if (arizalar.CurrentRow?.Tag is not int id || !Equals(arizalar.CurrentRow.Cells[8].Value, "Açık"))
        {
            MessageBox.Show(this, "Kapatmak için açık bir arıza kaydı seçin.");
            return;
        }
        var islem = EkranStili.SecimFormu(this, "Arızayı Kapat", ("Yapılan işlem", null, ""));
        if (islem is null) return;
        // Yetki kontrolü veritabanında: lisansı yoksa tetikleyici işlemi reddeder.
        if (Veritabani.Dene(this, () => Veritabani.Calistir("""
                update ariza_kaydi set durum = 'Kapandi', kapatan_id = @k, yapilan_islem = @islem where id = @id
                """, ("k", hesap.CalisanId), ("islem", islem[0]), ("id", id))))
            MessageBox.Show(this, "Arıza kaydı kapatıldı.");
        Yenile();
    }

    private void YetkiEkle()
    {
        var teknisyenler = Veritabani.Oku("""
            select c.id, c.ad_soyad from calisan c join departman d on d.id = c.departman_id
            where d.kod = 'BAKIM' and c.durum = 'Aktif' order by c.ad_soyad
            """);
        var modeller = Veritabani.Oku("select id, ad from ucak_model order by ad");
        var d = EkranStili.SecimFormu(this, "Teknisyen Yetkisi Ekle",
            ("Teknisyen", teknisyenler.Select(t => (string)t[1]).ToArray(), ""),
            ("Uçak modeli", modeller.Select(m => (string)m[1]).ToArray(), ""),
            ("Kategori", ["B1", "B2"], "B1"),
            ("Lisans no", null, "SHGM-66-"),
            ("Geçerlilik (gg.aa.yyyy)", null, DateTime.Today.AddYears(2).ToShortDateString()));
        if (d is null) return;
        if (!DateTime.TryParse(d[4], out var gecerlilik))
        {
            MessageBox.Show(this, "Geçerlilik tarihini kontrol edin.");
            return;
        }
        Veritabani.Calistir("""
            insert into teknisyen_yetkisi (calisan_id, model_id, kategori, lisans_no, gecerlilik)
            values (@c, @m, @k, @no, @g)
            on conflict (calisan_id, model_id, kategori) do update set lisans_no = excluded.lisans_no, gecerlilik = excluded.gecerlilik
            """, ("c", (int)teknisyenler.First(t => (string)t[1] == d[0])[0]), ("m", (int)modeller.First(m => (string)m[1] == d[1])[0]),
            ("k", d[2]), ("no", d[3]), ("g", DateOnly.FromDateTime(gecerlilik)));
        Yenile();
    }
}
