namespace proje;

// Özel yolcu talepleri (tekerlekli sandalye, özel yemek, refakatsiz çocuk...).
// Müşteri ve satış talep girer / günceller; havalimanı ve kabin şefi karşılandığını işaretler.
// Bekleyen talep: kalkışa 24 saat kala IOCC alarmı olur, kalkışta hâlâ bekliyorsa "Reddedildi" yapılır.
internal sealed class UcYolcuTalepleri : UserControl, IYenilenen
{
    internal static readonly string[] Turler =
        ["Tekerlekli sandalye", "Özel yemek", "Refakatsiz çocuk", "Evcil hayvan", "Görme/işitme engelli", "Medikal ekipman", "Diğer"];

    private readonly DataGridView tablo = EkranStili.YeniTablo("Kalkış", "Sefer", "PNR", "Yolcu", "Koltuk", "Talep", "Açıklama", "Giren", "Durum");
    private readonly DateTimePicker gun = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly CheckBox tumHafta = new() { Text = "7 gün", AutoSize = true, Checked = true, Margin = new Padding(8, 9, 3, 3) };
    private readonly ComboBox durumFiltre = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 120 };
    private readonly TextBox pnrAra = new() { Width = 120, PlaceholderText = "PNR ara", Margin = new Padding(8, 7, 8, 3) };
    private readonly Label ozet = new() { Dock = DockStyle.Bottom, Height = 28, ForeColor = EkranStili.Lacivert, TextAlign = ContentAlignment.MiddleLeft };

    public UcYolcuTalepleri(Hesap hesap, bool ekleyebilir, bool karsilayabilir)
    {
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        tablo.Columns[6].FillWeight = 170;
        durumFiltre.Items.AddRange(["Tüm durumlar", "Bekliyor", "Karşılandı", "Reddedildi"]);
        durumFiltre.SelectedIndex = 0;
        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(EkranStili.Etiket("Tarih"));
        ust.Controls.Add(gun);
        ust.Controls.Add(tumHafta);
        ust.Controls.Add(durumFiltre);
        ust.Controls.Add(pnrAra);
        if (ekleyebilir)
        {
            ust.Controls.Add(EkranStili.YeniDugme("PNR ile Talep Ekle", () => { if (TalepEkle(this, hesap, null)) Yenile(); }));
            ust.Controls.Add(EkranStili.YeniDugme("Talebi Güncelle", Guncelle, anaIslem: false));
        }
        if (karsilayabilir)
        {
            ust.Controls.Add(EkranStili.YeniDugme("Karşılandı", () => Durum("Karsilandi")));
            ust.Controls.Add(EkranStili.YeniDugme("Reddet", () => Durum("Reddedildi"), anaIslem: false));
        }
        Controls.Add(tablo);
        Controls.Add(ozet);
        Controls.Add(ust);
        gun.ValueChanged += (_, _) => Yenile();
        pnrAra.TextChanged += (_, _) => Yenile();
        tumHafta.CheckedChanged += (_, _) => Yenile();
        durumFiltre.SelectedIndexChanged += (_, _) => Yenile();
    }

    public void Yenile()
    {
        tablo.Rows.Clear();
        int bekleyen = 0;
        foreach (var s in Veritabani.Oku("""
            select to_char(s.kalkis_zamani, 'DD.MM.YYYY HH24:MI'), s.sefer_no, b.pnr, y.ad_soyad, coalesce(b.koltuk_no, '-'),
                   t.tur, t.aciklama, coalesce(t.olusturan, '-'),
                   case t.durum when 'Karsilandi' then 'Karşılandı' else t.durum end, t.id
            from yolcu_talebi t
            join bilet b on b.id = t.bilet_id join yolcu y on y.id = b.yolcu_id join sefer s on s.id = b.sefer_id
            where b.durum = 'Aktif'
              -- PNR yazılınca tarih filtresi uygulanmaz, bütün tarihlerde aranır
              and case when @pnr = '' then s.kalkis_zamani >= @ilk and s.kalkis_zamani < @ilk + @gun
                       else b.pnr ilike '%' || @pnr || '%' end
            order by s.kalkis_zamani, s.sefer_no
            """, ("ilk", DateOnly.FromDateTime(gun.Value)), ("gun", tumHafta.Checked ? 7 : 1), ("pnr", pnrAra.Text.Trim())))
        {
            string durum = (string)s[8];
            if (durum == "Bekliyor") bekleyen++;
            if (durumFiltre.SelectedIndex > 0 && durum != durumFiltre.Text) continue;
            int satir = tablo.Rows.Add(s[..9]);
            tablo.Rows[satir].Tag = (int)s[9];
            tablo.Rows[satir].Cells[8].Style.BackColor = durum switch
            {
                "Bekliyor" => EkranStili.Sari, "Karşılandı" => EkranStili.Yesil, _ => EkranStili.Kirmizi
            };
        }
        tablo.ClearSelection();
        ozet.Text = $"{bekleyen} talep bekliyor. Bekleyenler kalkışa 24 saat kala IOCC'de alarm olur; kalkışa kadar karşılanmazsa kendiliğinden reddedilir.";
    }

    private int? Secili()
    {
        if (tablo.SelectedRows.Count > 0 && tablo.SelectedRows[0].Tag is int id) return id;
        MessageBox.Show(this, "Önce tablodan bir talep seçin.");
        return null;
    }

    private void Durum(string durum)
    {
        if (Secili() is not int id) return;
        Veritabani.Calistir("update yolcu_talebi set durum = @d where id = @id", ("d", durum), ("id", id));
        Yenile();
    }

    private void Guncelle()
    {
        if (Secili() is not int id) return;
        var satir = tablo.SelectedRows[0];
        if (Equals(satir.Cells[8].Value, "Karşılandı"))
        {
            MessageBox.Show(this, "Karşılanmış talep değiştirilemez. Gerekirse yeni talep ekleyin.");
            return;
        }
        string aciklama = satir.Cells[6].Value?.ToString() ?? "";
        var d = EkranStili.SecimFormu(this, $"Talebi Güncelle • {satir.Cells[2].Value}",
            ("Talep türü", Turler, satir.Cells[5].Value?.ToString() ?? Turler[0]), ("Açıklama", null, aciklama == "" ? "-" : aciklama));
        if (d is null) return;
        // Reddedilen talep güncellenince yeniden değerlendirilmek üzere "Bekliyor" olur
        int n = Veritabani.Calistir("""
            update yolcu_talebi t set tur = @tur, aciklama = left(@aciklama, 200), durum = 'Bekliyor'
            from bilet b join sefer s on s.id = b.sefer_id
            where t.id = @id and b.id = t.bilet_id and t.durum <> 'Karsilandi'
              and s.durum in ('Planlandi', 'Boarding') and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
            """, ("tur", d[0]), ("aciklama", d[1] == "-" ? "" : d[1]), ("id", id));
        if (n == 0) MessageBox.Show(this, "Talep güncellenemedi: karşılanmış ya da seferi kalkmış.");
        Yenile();
    }

    // Müşteri ve Yolcu İşlemleri ekranlarından da kullanılır. pnr null ise sorulur.
    internal static bool TalepEkle(Control sahip, Hesap hesap, string? pnr)
    {
        var alanlar = new List<(string, string[]?, string)> { ("Talep türü", Turler, Turler[0]), ("Açıklama", null, "-") };
        if (pnr is null) alanlar.Add(("PNR", null, ""));
        var d = EkranStili.SecimFormu(sahip, "Özel Yolcu Talebi" + (pnr is null ? "" : " • " + pnr), alanlar.ToArray());
        if (d is null) return false;
        int eklenen = Veritabani.Calistir("""
            insert into yolcu_talebi (bilet_id, tur, aciklama, olusturan)
            select b.id, @tur, left(@aciklama, 200), @kim from bilet b join sefer s on s.id = b.sefer_id
            where upper(b.pnr) = upper(@pnr) and b.durum = 'Aktif'
              and s.durum in ('Planlandi', 'Boarding') and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
            """, ("tur", d[0]), ("aciklama", d[1] == "-" ? "" : d[1]), ("kim", hesap.Ad), ("pnr", pnr ?? d[2]));
        MessageBox.Show(sahip, eklenen > 0 ? "Talep kaydedildi. Durumu: Bekliyor." : "Kalkmamış bir uçuşa ait aktif bilet bulunamadı.");
        return eklenen > 0;
    }
}
