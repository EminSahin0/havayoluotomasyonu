namespace proje;

// Uçuş Görev Süresi (FTL) takibi: seçilen gün görevli her uçucunun görev süresi,
// dinlenme süresi ve kümülatif limitleri. Kırmızı: ihlal, sarı: limitin %90'ına yakın.
internal sealed class UcFtlTakip : UserControl, IYenilenen
{
    private readonly DateTimePicker gun = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly CheckBox riskli = new() { Text = "Sadece riskli olanlar", AutoSize = true, Margin = new Padding(12, 9, 3, 3) };
    private readonly ComboBox grup = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 130 };
    private readonly Label ozet = new() { Dock = DockStyle.Bottom, Height = 52, ForeColor = EkranStili.Lacivert };
    private readonly DataGridView tablo = EkranStili.YeniTablo("Ad soyad", "Rütbe", "Görev başı", "Görev sonu", "Sefer",
        "Görev süresi", "Önceki dinlenme", "Gereken dinlenme", "En erken yeni görev", "7 günde görev (kalan)", "28 günde uçuş (kalan)", "Durum");

    public UcFtlTakip(string kapsam)
    {
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        tablo.ColumnHeadersHeight = 58;
        tablo.Columns[0].FillWeight = 130;
        tablo.Columns[11].FillWeight = 220;
        grup.Items.AddRange(["Tüm ekip", "Pilotlar", "Kabin ekibi"]);
        grup.SelectedIndex = kapsam switch { "Uçuş Ekibi" => 1, "Kabin Ekibi" => 2, _ => 0 };
        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(new Label { Text = "Gün", AutoSize = true, Margin = new Padding(3, 9, 3, 3) });
        ust.Controls.Add(gun);
        ust.Controls.Add(grup);
        grup.Enabled = kapsam is not ("Uçuş Ekibi" or "Kabin Ekibi"); // şefler yalnızca kendi ekibini görür
        ust.Controls.Add(riskli);
        ozet.Text = "Kurallar (basitleştirilmiş EASA ORO.FTL): rapor saati ilk kalkıştan 60 dk önce, görev sonu son inişten 30 dk sonra. " +
                    "Görev en fazla 13 saat; dinlenme en az 12 saat ya da önceki görev kadar; 7 günde 60 görev saati; 28 günde 100 uçuş saati.";
        Controls.Add(tablo);
        Controls.Add(ozet);
        Controls.Add(ust);
        gun.ValueChanged += (_, _) => Yenile();
        grup.SelectedIndexChanged += (_, _) => Yenile();
        riskli.CheckedChanged += (_, _) => Yenile();
    }

    public void Yenile()
    {
        tablo.Rows.Clear();
        int ihlal = 0, uyari = 0;
        foreach (var s in Veritabani.Oku("""
            select ad_soyad, rutbe, to_char(gorev_bas, 'HH24:MI'), to_char(gorev_bit, 'HH24:MI'), sektor,
                   fdp_dk, dinlenme_dk, gorev_7g_dk, ucus_28g_dk, ihlal,
                   gerekli_dinlenme_dk, to_char(gorev_bit + make_interval(mins => greatest(720, fdp_dk)), 'DD.MM HH24:MI')
            from ftl_durumu
            where gun = @gun and (@grup = 0 or (@grup = 1) = (rutbe in ('Kaptan', 'Birinci Subay')))
            order by ihlal is null, fdp_dk desc
            """, ("gun", DateOnly.FromDateTime(gun.Value)), ("grup", grup.SelectedIndex)))
        {
            int fdp = (int)s[5], g7 = (int)s[7], u28 = (int)s[8];
            int? dinlenme = s[6] as int?;
            bool kirmizi = s[9] is string;
            // "Limite yakın": sınırın %90'ı aşıldı ya da dinlenme süresinde 1 saatten az pay kaldı
            string yakin = string.Join(", ", new[]
            {
                fdp >= 702 ? "görev süresi" : null, g7 >= 3240 ? "7 gün" : null, u28 >= 5400 ? "28 gün" : null,
                dinlenme is int pay && pay < (s[10] as int? ?? 720) + 60 ? "dinlenme" : null
            }.OfType<string>());
            bool sari = !kirmizi && yakin != "";
            if (kirmizi) ihlal++; else if (sari) uyari++;
            if (riskli.Checked && !kirmizi && !sari) continue;
            int satir = tablo.Rows.Add(s[0], s[1], s[2], s[3], s[4], EkranStili.SaatDakika(fdp),
                dinlenme is int d ? (d >= 2880 ? "48+ sa" : EkranStili.SaatDakika(d)) : "-",
                EkranStili.SaatDakika(s[10] as int? ?? 720), s[11],
                $"{EkranStili.SaatDakika(g7)} ({EkranStili.SaatDakika(Math.Max(0, 3600 - g7))})",
                $"{EkranStili.SaatDakika(u28)} ({EkranStili.SaatDakika(Math.Max(0, 6000 - u28))})",
                kirmizi ? (string)s[9] : sari ? "Limite yakın: " + yakin : "Uygun");
            if (kirmizi || sari)
                tablo.Rows[satir].DefaultCellStyle.BackColor = kirmizi ? EkranStili.Kirmizi : EkranStili.Sari;
        }
        tablo.ClearSelection();
        ozet.Tag ??= ozet.Text;
        ozet.Text = $"{gun.Value:dd.MM.yyyy}: {ihlal} ihlal, {uyari} limite yakın personel.\n{ozet.Tag}";
    }
}
