namespace proje;

internal static class EkEkranlar
{
    internal static readonly Dictionary<string, List<string[]>> Kayitlar = new();
    internal static readonly List<(string No, string Kalkis, string Varis, string Saat)> Seferler =
        [("AK101", "İstanbul", "Ankara", "09:30"), ("AK205", "İstanbul", "İzmir", "14:15")];
    internal static readonly HashSet<string> KaraListe = new();

    public static void Ekle(TabControl sekmeler, Hesap hesap)
    {
        bool admin = hesap.Tur == HesapTuru.Admin;
        bool operasyon = hesap.Departman == "Uçuş Operasyonları";
        bool ik = hesap.Departman == "İnsan Kaynakları";
        bool pilot = hesap.Sef && hesap.Departman == "Uçuş Ekibi";
        bool kabin = hesap.Sef && hesap.Departman == "Kabin Ekibi";
        bool bakim = hesap.Departman == "Bakım";
        if (admin) sekmeler.TabPages.Add(KaraListeSayfasi());
        if (admin || pilot)
            sekmeler.TabPages.Add(KayitSayfasi("Pilotlar", true, ["Ad soyad", "Lisans no", "Tip yetkisi", "Sağlık raporu bitişi"]));
        if (admin || kabin)
            sekmeler.TabPages.Add(KayitSayfasi("Kabin Ekibi", true, ["Ad soyad", "Görev", "Sertifika bitişi", "Diller"]));
        if (admin || bakim || operasyon)
            sekmeler.TabPages.Add(BakimSayfasi(bakim));
        if (operasyon)
            sekmeler.TabPages.Add(KayitSayfasi("Uçuş Programı", true, ["Sefer no", "Kalkış", "Varış", "Saat", "Uçuş günleri"]));
        if (admin || operasyon || pilot || kabin)
            sekmeler.TabPages.Add(KayitSayfasi("Ekip Planlama", operasyon, ["Tarih", "Sefer no", "Çalışan", "Görev"]));
        if (hesap.Sef && (bakim || hesap.Departman is "Satış" or "Havalimanı"))
            sekmeler.TabPages.Add(KayitSayfasi("Vardiya Planı", true, ["Çalışan", "Tarih", "Vardiya"], hesap.Departman));
        sekmeler.TabPages.Add(Izinler(hesap, admin || ik, hesap.Sef));
    }

    private static TabPage BakimSayfasi(bool yazabilir)
    {
        var sayfa = Tablo("Bakım", ["Kuyruk no", "Toplam saat", "Son A-check sonrası", "A-check kalan", "Durum"], out var tablo, out var islem);
        if (yazabilir)
        {
            Dugme(islem, "Bakım Kaydı Aç", () => Islem(false));
            Dugme(islem, "Bakımı Tamamla", () => Islem(true));
        }
        sayfa.VisibleChanged += (_, _) => { if (sayfa.Visible) Yenile(); };
        tablo.VisibleChanged += (_, _) => { if (tablo.Visible) Yenile(); };
        Yenile();
        return sayfa;

        void Islem(bool kapat)
        {
            if (tablo.CurrentRow?.Cells[0].Value is not string kuyruk || !BakimKayitlari.TryGetValue(kuyruk, out var ucak)) return;
            if (kapat)
            {
                if (ucak.AcikKayit is null) return;
                if (ucak.AcikKayit[0] == "A-check") ucak.SonBakimDakikasi = ucak.ToplamDakika;
                ucak.AcikKayit = null;
            }
            else
            {
                if (ucak.AcikKayit is not null)
                {
                    MessageBox.Show(tablo, "Bu uçağın açık bakım kaydı var.");
                    return;
                }
                var kayit = FormAc(tablo, "Bakım Kaydı", ["Tür (A-check veya Arıza)", "Teknisyen", "Açıklama"], ["A-check", "", ""]);
                if (kayit is null) return;
                if (kayit[0] is not ("A-check" or "Arıza"))
                {
                    MessageBox.Show(tablo, "Bakım türü A-check veya Arıza olmalıdır.");
                    return;
                }
                ucak.AcikKayit = kayit;
            }
            Yenile();
        }

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var (kuyruk, ucak) in BakimKayitlari)
            {
                int gecen = ucak.ToplamDakika - ucak.SonBakimDakikasi;
                double kalan = (750 * 60 - gecen) / 60.0;
                int indeks = tablo.Rows.Add(kuyruk, (ucak.ToplamDakika / 60.0).ToString("N1"),
                    (gecen / 60.0).ToString("N1"), kalan.ToString("N1"),
                    ucak.AcikKayit is { } kayit ? $"Açık • {kayit[0]} • {kayit[1]}" : "Açık kayıt yok");
                if (kalan < 50) tablo.Rows[indeks].Cells[3].Style.BackColor = kalan <= 0 ? Color.MistyRose : Color.PeachPuff;
            }
        }
    }

    internal sealed class BakimDurumu(int toplamDakika, int sonBakimDakikasi)
    {
        public int ToplamDakika { get; set; } = toplamDakika;
        public int SonBakimDakikasi { get; set; } = sonBakimDakikasi;
        public string[]? AcikKayit { get; set; }
    }

    internal static readonly Dictionary<string, BakimDurumu> BakimKayitlari = new()
    {
        ["TC-AKA"] = new(720 * 60, 0),
        ["TC-AKE"] = new(100 * 60, 0) { AcikKayit = ["Arıza", "Yusuf Tan", "Örnek bakım kaydı"] }
    };
    internal static readonly HashSet<string> InenSeferler = new();
    internal static readonly HashSet<string> KalkanSeferler = new();
    internal static readonly HashSet<string> IptalSeferler = new();
    internal static readonly Dictionary<string, int> Rotarlar = new();

    internal static string SeferDurumu(string kod)
    {
        if (IptalSeferler.Contains(kod)) return "İptal";
        if (InenSeferler.Contains(kod)) return "İndi";
        if (KalkanSeferler.Contains(kod)) return "Kalktı";
        if (Bilet.BoardingSeferleri.Contains(kod)) return "Boarding başladı";
        int rotar = Rotarlar.GetValueOrDefault(kod);
        return rotar > 0 ? $"Rötarlı (+{rotar} dk)" : "Planlandı";
    }

    internal static bool SatisaAcik(string kod) =>
        !IptalSeferler.Contains(kod) && !Bilet.BoardingSeferleri.Contains(kod);
    internal static bool InisiKaydet(string sefer)
    {
        var (kuyruk, dakika) = sefer switch
        {
            "AK101" => ("TC-AKA", 65),
            "AK205" => ("TC-AKE", 75),
            _ => ("", 0)
        };
        if (!BakimKayitlari.TryGetValue(kuyruk, out var ucak) || ucak.AcikKayit is not null ||
            !KalkanSeferler.Contains(sefer) || !InenSeferler.Add(sefer)) return false;
        ucak.ToplamDakika += dakika;
        return true;
    }

    private static TabPage KaraListeSayfasi()
    {
        var sayfa = Tablo("Yolcular / Kara Liste", ["Ad soyad", "Kimlik no", "Telefon", "Durum"], out var tablo, out var islem);
        Dugme(islem, "Kara Liste Durumunu Değiştir", () =>
        {
            if (tablo.CurrentRow?.Cells[1].Value is not string kimlik) return;
            if (!KaraListe.Add(kimlik)) KaraListe.Remove(kimlik);
            Yenile();
        });
        Yenile();
        return sayfa;

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var bilet in Bilet.Kayitlar.DistinctBy(b => b.KimlikNo))
                tablo.Rows.Add(bilet.Yolcu, bilet.KimlikNo, bilet.Telefon,
                    KaraListe.Contains(bilet.KimlikNo) ? "Kara listede" : "Aktif");
        }
    }

    private static TabPage Izinler(Hesap hesap, bool tumu, bool sef)
    {
        string[] sutunlar = ["Çalışan", "Departman", "Başlangıç", "Bitiş", "Tür", "Durum"];
        var sayfa = Tablo("İzinler", sutunlar, out var tablo, out var islem);
        if (!Kayitlar.TryGetValue("İzinler", out var kayitlar))
            Kayitlar["İzinler"] = kayitlar = new();

        Dugme(islem, "İzin Talep Et", () =>
        {
            var degerler = FormAc(sayfa, "İzin Talebi", ["Başlangıç", "Bitiş", "Tür"],
                [DateTime.Today.AddDays(1).ToShortDateString(), DateTime.Today.AddDays(1).ToShortDateString(), "Yıllık"]);
            if (degerler is null) return;
            if (!DateTime.TryParse(degerler[0], out var baslangic) || !DateTime.TryParse(degerler[1], out var bitis) ||
                baslangic.Date < DateTime.Today || bitis.Date < baslangic.Date)
            {
                MessageBox.Show(sayfa, "İzin tarih aralığını kontrol edin.");
                return;
            }
            kayitlar.Add([hesap.Ad, hesap.Departman, ..degerler, "Bekliyor"]);
            Yenile();
        });
        if (tumu || sef)
        {
            Dugme(islem, "Onayla", () => Karar("Onaylandı"));
            Dugme(islem, "Reddet", () => Karar("Reddedildi"));
        }
        Yenile();
        return sayfa;

        void Karar(string durum)
        {
            if (tablo.CurrentRow?.Tag is not string[] satir || satir[0] == hesap.Ad || satir[5] != "Bekliyor") return;
            var talepSahibi = Hesap.Calisanlar.FirstOrDefault(h => h.Ad == satir[0]);
            if (!tumu && talepSahibi?.Sef == true) return;
            satir[5] = durum;
            Yenile();
        }

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var satir in kayitlar.Where(s => tumu || s[0] == hesap.Ad || (sef && s[1] == hesap.Departman)))
                tablo.Rows[tablo.Rows.Add(satir.Cast<object>().ToArray())].Tag = satir;
        }
    }

    private static TabPage KayitSayfasi(string ad, bool yazabilir, string[] sutunlar, string kapsam = "")
    {
        string anahtar = ad + kapsam;
        if (!Kayitlar.TryGetValue(anahtar, out var kayitlar))
            Kayitlar[anahtar] = kayitlar = new();
        var sayfa = Tablo(ad, sutunlar, out var tablo, out var islem);
        if (yazabilir)
        {
            if (ad is "Ekip Planlama" or "Vardiya Planı")
                Dugme(islem, "Otomatik Planla", () =>
                {
                    OtomatikPlanla(sayfa, ad, kapsam, kayitlar);
                    Yenile();
                });
            Dugme(islem, "Ekle", () =>
            {
                if (FormAc(sayfa, ad + " • Yeni kayıt", sutunlar) is not { } yeni) return;
                kayitlar.Add(yeni);
                Yenile();
            });
            Dugme(islem, "Düzenle", () =>
            {
                if (tablo.CurrentRow?.Tag is not string[] satir ||
                    FormAc(sayfa, ad + " • Düzenle", sutunlar, satir) is not { } yeni) return;
                kayitlar[kayitlar.IndexOf(satir)] = yeni;
                Yenile();
            });
        }
        Yenile();
        return sayfa;

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var satir in kayitlar)
                tablo.Rows[tablo.Rows.Add(satir.Cast<object>().ToArray())].Tag = satir;
        }
    }

    private static void OtomatikPlanla(Control sahip, string ad, string kapsam, List<string[]> kayitlar)
    {
        var aralik = FormAc(sahip, "Planlama tarih aralığı", ["Başlangıç", "Bitiş"],
            [DateTime.Today.ToShortDateString(), DateTime.Today.AddDays(6).ToShortDateString()]);
        if (aralik is null) return;
        if (!DateOnly.TryParse(aralik[0], out var ilk) || !DateOnly.TryParse(aralik[1], out var son) ||
            son < ilk || son.DayNumber - ilk.DayNumber > 30)
        {
            MessageBox.Show(sahip, "En fazla 31 günlük geçerli bir tarih aralığı girin.");
            return;
        }

        int eklenen = 0;
        for (int gun = ilk.DayNumber; gun <= son.DayNumber; gun++)
        {
            string tarih = DateOnly.FromDayNumber(gun).ToString("yyyy-MM-dd");
            if (ad == "Vardiya Planı")
            {
                string[] vardiyalar = ["Sabah", "Akşam", "Gece"];
                var calisanlar = Hesap.Calisanlar.Where(h => h.Departman == kapsam).ToArray();
                for (int i = 0; i < calisanlar.Length; i++)
                {
                    var calisan = calisanlar[i];
                    if (Izinli(calisan.Ad, tarih) || kayitlar.Any(r => r[0] == calisan.AdSoyad && AyniGun(r[1], tarih))) continue;
                    var vardiyaGunu = DateOnly.FromDayNumber(gun);
                    int pazartesi = gun - ((int)vardiyaGunu.DayOfWeek + 6) % 7;
                    var onceki = kayitlar.Where(r => r[0] == calisan.AdSoyad).ToArray();
                    if (onceki.Count(r => DateOnly.TryParse(r[1], out var d) &&
                        d.DayNumber >= pazartesi && d.DayNumber < pazartesi + 7) >= 6) continue;
                    string vardiya = vardiyalar[(i + (gun - ilk.DayNumber) / 7) % vardiyalar.Length];
                    DateTime baslangic = VardiyaBaslangici(vardiyaGunu, vardiya);
                    if (onceki.Any(r => DateOnly.TryParse(r[1], out var d) &&
                        Math.Abs((VardiyaBaslangici(d, r[2]) - baslangic).TotalHours) < 19)) continue;
                    kayitlar.Add([calisan.AdSoyad, tarih, vardiya]);
                    eklenen++;
                }
                continue;
            }

            foreach (var sefer in Seferler)
            {
                foreach (string departman in new[] { "Uçuş Ekibi", "Kabin Ekibi" })
                {
                    string gorev = departman == "Uçuş Ekibi" ? "Pilot" : "Kabin görevlisi";
                    if (kayitlar.Any(r => AyniGun(r[0], tarih) && r[1] == sefer.No && r[3] == gorev)) continue;
                    var calisan = Hesap.Calisanlar.FirstOrDefault(h => h.Departman == departman &&
                        !Izinli(h.Ad, tarih) && !kayitlar.Any(r => AyniGun(r[0], tarih) && r[2] == h.AdSoyad));
                    if (calisan is null) continue;
                    kayitlar.Add([tarih, sefer.No, calisan.AdSoyad, gorev]);
                    eklenen++;
                }
            }
        }
        MessageBox.Show(sahip, $"{eklenen} yeni plan kaydı oluşturuldu.");
    }

    private static DateTime VardiyaBaslangici(DateOnly gun, string vardiya) =>
        gun.ToDateTime(new TimeOnly(vardiya switch { "Akşam" => 13, "Gece" => 21, _ => 5 }, 0));

    private static bool AyniGun(string bir, string iki) =>
        DateOnly.TryParse(bir, out var ilk) && DateOnly.TryParse(iki, out var son) && ilk == son;

    private static bool Izinli(string hesap, string tarih)
    {
        return Kayitlar.TryGetValue("İzinler", out var izinler) && DateOnly.TryParse(tarih, out var gun) &&
            izinler.Any(r => r[0] == hesap && r[5] == "Onaylandı" &&
                DateOnly.TryParse(r[2], out var ilk) && DateOnly.TryParse(r[3], out var son) &&
                gun >= ilk && gun <= son);
    }

    private static TabPage Tablo(string ad, string[] sutunlar, out DataGridView tablo, out FlowLayoutPanel islem)
    {
        var sayfa = new TabPage(ad) { Padding = new Padding(16), BackColor = EkranStili.Krem };
        tablo = new DataGridView
        {
            Dock = DockStyle.Fill, ReadOnly = true, AllowUserToAddRows = false,
            AllowUserToResizeRows = false, AllowUserToResizeColumns = false,
            RowHeadersVisible = false, MultiSelect = false, BorderStyle = BorderStyle.None,
            BackgroundColor = Color.White, EnableHeadersVisualStyles = false,
            SelectionMode = DataGridViewSelectionMode.FullRowSelect,
            AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill
        };
        tablo.ColumnHeadersDefaultCellStyle.BackColor = EkranStili.Lacivert;
        tablo.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        tablo.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(235, 239, 244);
        foreach (string baslik in sutunlar) tablo.Columns.Add(baslik, baslik);
        islem = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        sayfa.Controls.Add(tablo);
        sayfa.Controls.Add(islem);
        return sayfa;
    }

    private static void Dugme(FlowLayoutPanel alan, string metin, Action tikla)
    {
        var dugme = new Button { Text = metin, AutoSize = true, Height = 34 };
        EkranStili.Dugme(dugme);
        dugme.Click += (_, _) => tikla();
        alan.Controls.Add(dugme);
    }

    private static string[]? FormAc(Control sahip, string baslik, string[] etiketler, string[]? degerler = null)
    {
        using var form = new Form
        {
            Text = baslik, StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, ClientSize = new Size(360, 57 * etiketler.Length + 58),
            BackColor = EkranStili.Krem
        };
        var alan = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, Padding = new Padding(14), FlowDirection = FlowDirection.TopDown, WrapContents = false
        };
        var kutular = new List<TextBox>();
        for (int i = 0; i < etiketler.Length; i++)
        {
            alan.Controls.Add(new Label { Text = etiketler[i], AutoSize = true });
            var kutu = new TextBox { Width = 312, Text = degerler?[i] ?? "", AccessibleName = etiketler[i] };
            kutular.Add(kutu);
            alan.Controls.Add(kutu);
        }
        Dugme(alan, "Kaydet", () =>
        {
            if (kutular.Any(k => string.IsNullOrWhiteSpace(k.Text)))
                MessageBox.Show(form, "Tüm alanları doldurun.");
            else
                form.DialogResult = DialogResult.OK;
        });
        form.Controls.Add(alan);
        return form.ShowDialog(sahip) == DialogResult.OK ? kutular.Select(k => k.Text.Trim()).ToArray() : null;
    }
}
