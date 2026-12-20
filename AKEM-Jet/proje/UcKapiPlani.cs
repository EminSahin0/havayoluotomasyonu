namespace proje;

// Uçakların iniş-kalkış saatlerine göre kapı planı. Her satır bir kapı, yatay eksen günün saatleri.
// Turuncu: kalkış, lacivert: aynı kapıda iniş + kalkış (turnaround), mavi: sadece iniş, kırmızı: çakışma.
internal sealed class UcKapiPlani : UserControl, IYenilenen
{
    private sealed record Kullanim(string Kapi, DateTime Bas, DateTime Bit, string Etiket, string Detay, int Tur, bool Cakisma);
    private sealed record Havalimani(int Id, string Ad)
    {
        public override string ToString() => Ad;
    }

    private readonly DateTimePicker gun = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly ComboBox havalimani = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 190 };
    private readonly Label bilgi = new() { Dock = DockStyle.Bottom, Height = 30, ForeColor = EkranStili.Lacivert, TextAlign = ContentAlignment.MiddleLeft };
    private readonly Panel cizim = new CiftTamponluPanel { BackColor = Color.White };
    private readonly Panel kaydirma = new() { Dock = DockStyle.Fill, AutoScroll = true, BackColor = Color.White };
    private List<Kullanim> kullanimlar = new();
    private List<string> kapilar = new();
    private const int SolBosluk = 60, SatirYuksekligi = 26, UstBosluk = 26;

    private sealed class CiftTamponluPanel : Panel
    {
        public CiftTamponluPanel() => DoubleBuffered = true;
    }

    public UcKapiPlani(bool duzenleyebilir)
    {
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(new Label { Text = "Tarih", AutoSize = true, Margin = new Padding(3, 9, 3, 3) });
        ust.Controls.Add(gun);
        ust.Controls.Add(new Label { Text = "Havalimanı", AutoSize = true, Margin = new Padding(10, 9, 3, 3) });
        ust.Controls.Add(havalimani);
        if (duzenleyebilir)
            ust.Controls.Add(EkranStili.YeniDugme("Otomatik Kapı Ata", () =>
            {
                var d = DateOnly.FromDateTime(gun.Value);
                var sonuc = Veritabani.Oku("select atanan, cakisan from kapi_ata(@g, @g)", ("g", d))[0];
                MessageBox.Show(this, $"{sonuc[0]} kapı ihtiyacı yeniden planlandı. Çakışma: {sonuc[1]}");
                Yenile();
            }));
        ust.Controls.Add(Lejant("Kalkış", EkranStili.Turuncu));
        ust.Controls.Add(Lejant("İniş + kalkış", EkranStili.Lacivert));
        ust.Controls.Add(Lejant("İniş", Color.FromArgb(120, 160, 210)));
        ust.Controls.Add(Lejant("Çakışma", Color.Firebrick));

        foreach (var s in Veritabani.Oku("select id, kod || ' - ' || sehir from havalimani where id in (select havalimani_id from kapi) order by kod <> 'IST', kod"))
            havalimani.Items.Add(new Havalimani((int)s[0], (string)s[1]));
        havalimani.SelectedIndex = 0;

        kaydirma.Controls.Add(cizim);
        Controls.Add(kaydirma);
        Controls.Add(bilgi);
        Controls.Add(ust);
        gun.ValueChanged += (_, _) => Yenile();
        havalimani.SelectedIndexChanged += (_, _) => Yenile();
        cizim.Paint += Ciz;
        cizim.MouseMove += (_, e) => bilgi.Text = Bul(e.Location)?.Detay ?? "Ayrıntı için bir çubuğun üzerine gelin.";
        kaydirma.Resize += (_, _) => Boyutla();
    }

    private static Label Lejant(string metin, Color renk) => new()
    {
        Text = "■ " + metin, AutoSize = true, ForeColor = renk, Margin = new Padding(10, 9, 3, 3),
        Font = new Font("Segoe UI", 9F, FontStyle.Bold)
    };

    public void Yenile()
    {
        if (havalimani.SelectedItem is not Havalimani h) return;
        var d = DateOnly.FromDateTime(gun.Value);
        var cakisanlar = Veritabani.Oku("""
            select coalesce(kalkis_sefer, 0), coalesce(inis_sefer, 0) from kapi_cakismasi where havalimani_id = @h and bas::date = @g
            union select coalesce(diger_kalkis, 0), coalesce(diger_inis, 0) from kapi_cakismasi where havalimani_id = @h and bas::date = @g
            """, ("h", h.Id), ("g", d)).Select(s => ((int)s[0], (int)s[1])).ToHashSet();
        kullanimlar = Veritabani.Oku("""
            select i.mevcut, i.bas, i.bit,
                   coalesce(k.sefer_no, n.sefer_no),
                   concat_ws('   ', i.mevcut,
                       case when n.id is not null then 'İniş: ' || n.sefer_no || ' (' || hn.kod || '→) ' || to_char(i.bas, 'HH24:MI') end,
                       case when k.id is not null then 'Kalkış: ' || k.sefer_no || ' (→' || hk.kod || ') ' ||
                            to_char(k.kalkis_zamani + make_interval(mins => k.gecikme_dakika), 'HH24:MI')
                            || case when k.gecikme_dakika > 0 then ' (+' || k.gecikme_dakika || ' dk rötar)' else '' end end,
                       coalesce(uk.kuyruk_no, un.kuyruk_no), case when i.dis_hat then 'Dış hat' else 'İç hat' end),
                   case when k.id is null then 2 when n.id is null then 0 else 1 end,
                   coalesce(i.kalkis_sefer, 0), coalesce(i.inis_sefer, 0)
            from kapi_ihtiyaci i
            left join sefer k on k.id = i.kalkis_sefer left join havalimani hk on hk.id = k.varis_id left join ucak uk on uk.id = k.ucak_id
            left join sefer n on n.id = i.inis_sefer left join havalimani hn on hn.id = n.kalkis_id left join ucak un on un.id = n.ucak_id
            where i.havalimani_id = @h and i.mevcut is not null and i.bas < @g::date + 1 and i.bit > @g::date
            """, ("h", h.Id), ("g", d))
            .Select(s => new Kullanim((string)s[0], (DateTime)s[1], (DateTime)s[2], (string)s[3], (string)s[4], (int)s[5],
                cakisanlar.Contains(((int)s[6], (int)s[7]))))
            .ToList();
        kapilar = kullanimlar.Select(k => k.Kapi).Distinct()
            .OrderBy(k => k[0]).ThenBy(k => int.TryParse(k[1..], out int n) ? n : 0).ToList();
        bilgi.Text = $"{kapilar.Count} kapıda {kullanimlar.Count} kullanım" +
            (cakisanlar.Count > 0 ? $" • {cakisanlar.Count} çakışma var" : " • çakışma yok");
        Boyutla();
        cizim.Invalidate();
    }

    private void Boyutla() =>
        cizim.Size = new Size(Math.Max(kaydirma.ClientSize.Width - 2, 900), UstBosluk + kapilar.Count * SatirYuksekligi + 10);

    private float SaatX(DateTime zaman)
    {
        double saat = (zaman - gun.Value.Date).TotalHours;
        saat = Math.Clamp(saat, 0, 24);
        return SolBosluk + (float)(saat / 24 * (cizim.Width - SolBosluk - 10));
    }

    private void Ciz(object? sender, PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        using var yazi = new Font("Segoe UI", 8F);
        using var kalin = new Font("Segoe UI", 8F, FontStyle.Bold);
        using var cizgi = new Pen(Color.FromArgb(225, 230, 236));
        for (int saat = 0; saat <= 24; saat += 2)
        {
            float x = SaatX(gun.Value.Date.AddHours(saat));
            g.DrawLine(cizgi, x, UstBosluk - 4, x, cizim.Height);
            TextRenderer.DrawText(g, $"{saat:00}:00", yazi, new Point((int)x - 14, 4), Color.DimGray);
        }
        float simdi = SaatX(DateTime.Now);
        if (gun.Value.Date == DateTime.Today)
            using (var kalem = new Pen(Color.Firebrick, 2) { DashStyle = System.Drawing.Drawing2D.DashStyle.Dash })
                g.DrawLine(kalem, simdi, UstBosluk - 4, simdi, cizim.Height);

        for (int i = 0; i < kapilar.Count; i++)
        {
            int y = UstBosluk + i * SatirYuksekligi;
            if (i % 2 == 0)
                using (var zemin = new SolidBrush(Color.FromArgb(246, 248, 250)))
                    g.FillRectangle(zemin, 0, y, cizim.Width, SatirYuksekligi);
            TextRenderer.DrawText(g, kapilar[i], kalin, new Point(10, y + 6), EkranStili.Lacivert);
        }
        foreach (var k in kullanimlar)
        {
            var alan = Dikdortgen(k);
            Color renk = k.Cakisma ? Color.Firebrick : k.Tur switch
            {
                0 => EkranStili.Turuncu, 1 => EkranStili.Lacivert, _ => Color.FromArgb(120, 160, 210)
            };
            using var firca = new SolidBrush(renk);
            g.FillRectangle(firca, alan);
            if (alan.Width > 34)
                TextRenderer.DrawText(g, k.Etiket, yazi, Rectangle.Round(alan), k.Tur == 0 && !k.Cakisma ? EkranStili.Lacivert : Color.White,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
        }
    }

    private RectangleF Dikdortgen(Kullanim k)
    {
        int satir = kapilar.IndexOf(k.Kapi);
        float x1 = SaatX(k.Bas), x2 = SaatX(k.Bit);
        return new RectangleF(x1, UstBosluk + satir * SatirYuksekligi + 4, Math.Max(3, x2 - x1), SatirYuksekligi - 8);
    }

    private Kullanim? Bul(Point nokta) => kullanimlar.LastOrDefault(k => Dikdortgen(k).Contains(nokta));
}
