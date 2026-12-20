namespace proje;

// Operasyon Kontrol: seçilen günün bütün seferleri tek tabloda. Admin izler, operasyon seferi yönetir
// (boarding → kalkış → iniş, rötar, iptal). Sefer durumu sefer tablosunda tutulur; akış kuralları
// veritabanındaki sefer_durum_degistir() fonksiyonundadır.
internal sealed class UcOperasyon : UserControl, IYenilenen
{
    private readonly DateTimePicker gun = new() { Format = DateTimePickerFormat.Short, Width = 110 };
    private readonly ComboBox durumFiltre = new() { DropDownStyle = ComboBoxStyle.DropDownList, Width = 150 };
    private readonly TextBox arama = new() { Width = 170, PlaceholderText = "Sefer no, şehir veya uçak" };
    private readonly FlowLayoutPanel kartlar = new() { Dock = DockStyle.Top, Height = 74, WrapContents = false };
    private readonly Label ayrinti = new() { Dock = DockStyle.Bottom, Height = 62, ForeColor = EkranStili.Lacivert, Padding = new Padding(4, 6, 4, 0) };
    private readonly DataGridView tablo = EkranStili.YeniTablo("Sefer", "Tarih", "Rota", "Uçak", "Kapı", "Planlanan", "Tahmini",
        "Yolcu", "Check-in", "Binen", "Ekip", "Durum");
    private readonly NumericUpDown dakika = new() { Maximum = 1440, Increment = 5, Width = 70, Margin = new Padding(3, 7, 3, 3) };
    private readonly Dictionary<string, Button> dugmeler = new();

    private sealed record Satir(int Id, string Durum, int Gecikme);

    public UcOperasyon(bool duzenleyebilir)
    {
        BackColor = EkranStili.Krem;
        Padding = new Padding(12);
        tablo.Columns[2].FillWeight = 170;
        tablo.Columns[11].FillWeight = 130;
        durumFiltre.Items.AddRange(["Tüm durumlar", "Planlandı", "Rötarlı", "Boarding", "Kalktı", "İndi", "İptal"]);
        durumFiltre.SelectedIndex = 0;

        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(EkranStili.Etiket("Tarih"));
        ust.Controls.Add(gun);
        ust.Controls.Add(EkranStili.Etiket("Durum"));
        ust.Controls.Add(durumFiltre);
        ust.Controls.Add(EkranStili.Etiket("Ara"));
        ust.Controls.Add(arama);
        ust.Controls.Add(EkranStili.YeniDugme("Yenile", Yenile, anaIslem: false));

        Controls.Add(tablo);
        Controls.Add(ayrinti);
        if (duzenleyebilir)
        {
            var alt = new FlowLayoutPanel { Dock = DockStyle.Bottom, AutoSize = true };
            Ekle("Boarding Başlat", id => DurumDegistir(id, "Boarding"));
            Ekle("Kalkışı Kaydet", id => DurumDegistir(id, "Kalkti"));
            Ekle("İnişi Kaydet", id => DurumDegistir(id, "Indi"));
            alt.Controls.Add(EkranStili.Etiket("Rötar (dk)"));
            alt.Controls.Add(dakika);
            Ekle("Rötarı Kaydet", id => Veritabani.Dene(this, () =>
            {
                int etkilenen = Veritabani.Deger<int>("select rotar_kaydet(@id, @dk, 'Operasyon Kontrol')",
                    ("id", id), ("dk", (int)dakika.Value));
                MessageBox.Show(this, $"Rötar kaydedildi. Aynı uçağın etkilenen sonraki seferi: {etkilenen}. Kapılar yeniden atandı.");
            }), anaIslem: false);
            Ekle("Seferi İptal Et", id =>
            {
                if (MessageBox.Show(this, $"{tablo.SelectedRows[0].Cells[0].Value} seferi ve biletleri iptal edilsin mi?", "Sefer iptali",
                        MessageBoxButtons.YesNo) != DialogResult.Yes) return;
                Veritabani.Dene(this, () => Veritabani.Calistir("select sefer_iptal_et(@id)", ("id", id)));
            }, anaIslem: false);
            Controls.Add(alt);

            void Ekle(string metin, Action<int> islem, bool anaIslem = true)
            {
                var dugme = EkranStili.YeniDugme(metin, () =>
                {
                    if (Secili is not { } s) return;
                    islem(s.Id);
                    Yenile();
                }, anaIslem);
                dugmeler[metin] = dugme;
                alt.Controls.Add(dugme);
            }
        }
        Controls.Add(kartlar);
        Controls.Add(ust);

        gun.ValueChanged += (_, _) => Yenile();
        durumFiltre.SelectedIndexChanged += (_, _) => Yenile();
        arama.TextChanged += (_, _) => Yenile();
        tablo.SelectionChanged += (_, _) => SecimiGoster();
    }

    // SelectionChanged anında CurrentRow henüz eski satır olabilir; bu yüzden SelectedRows kullanılır
    private Satir? Secili => tablo.SelectedRows.Count > 0 ? tablo.SelectedRows[0].Tag as Satir : null;

    private void DurumDegistir(int id, string durum) => Veritabani.Dene(this, () =>
        MessageBox.Show(this, Veritabani.Deger<string>("select sefer_durum_degistir(@id, @d)", ("id", id), ("d", durum)), "Operasyon Kontrol"));

    internal static string DurumMetni(string durum, int gecikme) => durum switch
    {
        "Boarding" => "Boarding", "Kalkti" => "Kalktı", "Indi" => "İndi", "Iptal" => "İptal",
        _ => gecikme > 0 ? $"Rötarlı (+{gecikme} dk)" : "Planlandı"
    };

    public void Yenile()
    {
        int? secili = Secili?.Id;
        var satirlar = Veritabani.Oku("""
            select s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM.YYYY'), k.sehir || ' → ' || v.sehir, u.kuyruk_no, s.kapi,
                   to_char(s.kalkis_zamani, 'HH24:MI'),
                   to_char(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika), 'HH24:MI'),
                   b.yolcu || ' / ' || m.toplam_koltuk, b.checkin, b.binen,
                   (select count(*) from sefer_ekibi se where se.sefer_id = s.id)::int,
                   s.id, s.durum, s.gecikme_dakika,
                   s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
            from sefer s
            join havalimani k on k.id = s.kalkis_id join havalimani v on v.id = s.varis_id
            join ucak u on u.id = s.ucak_id join ucak_model m on m.id = u.model_id
            cross join lateral (select count(*)::int as yolcu, count(*) filter (where check_in_yapildi)::int as checkin,
                                       count(*) filter (where bindi)::int as binen
                                from bilet where sefer_id = s.id and durum = 'Aktif') b
            where s.kalkis_zamani::date = @gun order by s.kalkis_zamani, s.sefer_no
            """, ("gun", DateOnly.FromDateTime(gun.Value)));

        kartlar.SuspendLayout();
        foreach (Control c in kartlar.Controls.Cast<Control>().ToArray()) c.Dispose();
        Kart("Toplam sefer", satirlar.Count, Color.White);
        Kart("Rötarlı", satirlar.Count(s => (int)s[13] > 0 && (string)s[12] == "Planlandi"), EkranStili.Sari);
        Kart("Boarding", satirlar.Count(s => (string)s[12] == "Boarding"), EkranStili.Sari);
        Kart("Havada", satirlar.Count(s => (string)s[12] == "Kalkti"), EkranStili.Mavi);
        Kart("İndi", satirlar.Count(s => (string)s[12] == "Indi"), EkranStili.Yesil);
        Kart("İptal", satirlar.Count(s => (string)s[12] == "Iptal"), EkranStili.Kirmizi);
        Kart("Ekipsiz sefer", satirlar.Count(s => (int)s[10] == 0 && (string)s[12] != "Iptal"), EkranStili.Kirmizi);
        kartlar.ResumeLayout();

        string ara = arama.Text.Trim();
        tablo.Rows.Clear();
        foreach (var s in satirlar)
        {
            string durum = DurumMetni((string)s[12], (int)s[13]);
            if (durumFiltre.SelectedIndex > 0 && !durum.StartsWith(durumFiltre.Text)) continue;
            if (ara.Length > 0 && !$"{s[0]} {s[2]} {s[3]}".Contains(ara, StringComparison.CurrentCultureIgnoreCase)) continue;
            int i = tablo.Rows.Add([.. s[..11], durum]);
            tablo.Rows[i].Tag = new Satir((int)s[11], (string)s[12], (int)s[13]);
            tablo.Rows[i].Cells[11].Style.BackColor = (string)s[12] switch
            {
                "Boarding" => EkranStili.Sari, "Kalkti" => EkranStili.Mavi, "Indi" => EkranStili.Yesil,
                "Iptal" => EkranStili.Kirmizi, _ => (int)s[13] > 0 ? EkranStili.Sari : Color.White
            };
            if ((int)s[10] == 0) tablo.Rows[i].Cells[10].Style.BackColor = EkranStili.Kirmizi;
            // Seçim korunur; ilk açılışta sıradaki (henüz kalkmamış) sefere gelinir
            if (secili is null ? (bool)s[14] : secili == (int)s[11])
            {
                tablo.CurrentCell = tablo.Rows[i].Cells[0];
                secili ??= (int)s[11];
            }
        }
        SecimiGoster();

        void Kart(string baslik, int sayi, Color renk) => kartlar.Controls.Add(new Label
        {
            Size = new Size(128, 58), Margin = new Padding(3, 6, 6, 6), BackColor = renk, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 10F, FontStyle.Bold), TextAlign = ContentAlignment.MiddleCenter, Text = $"{baslik}\n{sayi}"
        });
    }

    private void SecimiGoster()
    {
        var s = Secili;
        foreach (var (metin, dugme) in dugmeler)
            dugme.Enabled = s is not null && metin switch
            {
                "Boarding Başlat" or "Rötarı Kaydet" => s.Durum == "Planlandi",
                "Kalkışı Kaydet" => s.Durum == "Boarding",
                "İnişi Kaydet" => s.Durum == "Kalkti",
                _ => s.Durum is "Planlandi" or "Boarding"
            };
        if (s is null)
        {
            ayrinti.Text = "Ayrıntı için bir sefer seçin.";
            return;
        }
        dakika.Value = Math.Min(s.Gecikme, dakika.Maximum);
        var a = Veritabani.Oku("""
            select coalesce((select string_agg(c.ad_soyad || ' (' || se.gorev || ')', ', '
                                order by array_position(array['Kaptan', 'Birinci Subay', 'Kabin Amiri', 'Kabin Memuru'], se.gorev::text))
                             from sefer_ekibi se join calisan c on c.id = se.calisan_id where se.sefer_id = s.id), 'Ekip atanmamış'),
                   (select count(*) from yolcu_talebi t join bilet b on b.id = t.bilet_id where b.sefer_id = s.id and t.durum = 'Bekliyor')::int,
                   coalesce(to_char(s.gercek_kalkis, 'HH24:MI'), '-'), coalesce(to_char(s.gercek_inis, 'HH24:MI'), '-'),
                   s.rotar_aciklama, b.acheck_kalan, b.ucusa_engel
            from sefer s join bakim_durumu b on b.ucak_id = s.ucak_id where s.id = @id
            """, ("id", s.Id))[0];
        ayrinti.Text = $"Ekip: {a[0]}\nGerçek kalkış: {a[2]}  •  Gerçek iniş: {a[3]}  •  Bekleyen özel talep: {a[1]}  •  Uçağın bakımına kalan: {a[5]:0} saat"
            + ((bool)a[6] ? "  •  UÇUŞA ENGEL ARIZA VAR" : "") + ((string)a[4] != "" ? $"\nRötar nedeni: {a[4]}" : "");
    }
}
