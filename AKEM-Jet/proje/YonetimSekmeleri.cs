namespace proje;

internal static class YonetimSekmeleri
{
    public static TabPage GenelBakis()
    {
        var sayfa = new TabPage("Genel Bakış") { BackColor = Color.White };
        var alan = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(20) };
        sayfa.Controls.Add(alan);
        sayfa.Tag = (Action)Yenile;
        return sayfa;

        void Yenile()
        {
        foreach (Control c in alan.Controls.Cast<Control>().ToArray()) c.Dispose();
        var s = Veritabani.Oku("""
            select count(*) filter (where durum = 'Aktif'),
                   count(*) filter (where durum = 'Aktif' and check_in_yapildi),
                   count(*) filter (where bindi),
                   count(*) filter (where durum = 'Iptal'),
                   (select count(*) from sefer where kalkis_zamani::date = current_date),
                   (select count(*) from sefer where durum = 'Boarding'),
                   (select count(*) from ucak where durum = 'Aktif'),
                   (select count(*) from yolcu)
            from bilet
            """)[0];
        Kart("Kesilen bilet", Convert.ToInt32(s[0]));
        Kart("Check-in yapılan", Convert.ToInt32(s[1]));
        Kart("Uçağa binen", Convert.ToInt32(s[2]));
        Kart("İptal edilen bilet", Convert.ToInt32(s[3]));
        Kart("Bugünkü sefer", Convert.ToInt32(s[4]));
        Kart("Boarding başlayan sefer", Convert.ToInt32(s[5]));
        Kart("Aktif uçak", Convert.ToInt32(s[6]));
        Kart("Kayıtlı yolcu", Convert.ToInt32(s[7]));
        }

        void Kart(string baslik, int sayi)
        {
            alan.Controls.Add(new Label
            {
                Size = new Size(165, 80), Margin = new Padding(0, 0, 10, 10),
                BackColor = Color.FromArgb(242, 237, 230),
                ForeColor = Color.FromArgb(11, 37, 69),
                Font = new Font("Segoe UI", 11F, FontStyle.Bold),
                TextAlign = ContentAlignment.MiddleCenter,
                Text = $"{baslik}\n{sayi}"
            });
        }
    }

    // sefAtayabilir: admin şef atar. ekleyebilir: İnsan Kaynakları yeni çalışan ekler.
    public static TabPage Calisanlar(bool sefAtayabilir, bool ekleyebilir)
    {
        var sayfa = new TabPage("Çalışanlar")
        {
            Padding = new Padding(16), BackColor = Color.FromArgb(242, 237, 230)
        };
        var lacivert = Color.FromArgb(11, 37, 69);
        var tablo = new DataGridView
        {
            Dock = DockStyle.Fill, ReadOnly = true, AllowUserToAddRows = false,
            AllowUserToResizeColumns = false, AllowUserToResizeRows = false,
            RowHeadersVisible = false, MultiSelect = false, BorderStyle = BorderStyle.None,
            CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal,
            GridColor = Color.FromArgb(220, 225, 231), BackgroundColor = Color.White,
            EnableHeadersVisualStyles = false, ColumnHeadersHeight = 34,
            ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing,
            AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill,
            SelectionMode = DataGridViewSelectionMode.FullRowSelect
        };
        tablo.RowTemplate.Height = 29;
        tablo.ColumnHeadersDefaultCellStyle.BackColor = lacivert;
        tablo.ColumnHeadersDefaultCellStyle.SelectionBackColor = lacivert;
        tablo.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        tablo.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(235, 239, 244);
        tablo.DefaultCellStyle.SelectionBackColor = Color.FromArgb(183, 199, 217);
        tablo.DefaultCellStyle.SelectionForeColor = lacivert;
        tablo.Columns.Add("Kisi", "Ad soyad");
        tablo.Columns.Add("Departman", "Departman");
        tablo.Columns.Add("Sef", "Görev");
        tablo.Columns.Add("Ad", "Kullanıcı adı");

        var ust = new Panel { Dock = DockStyle.Top, Height = 48 };
        var arama = new TextBox { Width = 300, PlaceholderText = "Ad, kullanıcı adı veya departman ara" };
        ust.Controls.Add(arama);
        var alt = new Panel { Dock = DockStyle.Bottom, Height = 48, Padding = new Padding(0, 8, 0, 0) };
        var secim = new Label { Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleLeft, ForeColor = lacivert };
        var ata = new Button
        {
            Text = "Şef Yap", Dock = DockStyle.Right, Width = 115, FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(230, 126, 34), ForeColor = lacivert, UseVisualStyleBackColor = false
        };
        ata.FlatAppearance.BorderSize = 0;
        ata.Visible = sefAtayabilir;
        var ekle = new Button
        {
            Text = "Çalışan Ekle", Dock = DockStyle.Right, Width = 130, FlatStyle = FlatStyle.Flat,
            BackColor = Color.FromArgb(230, 126, 34), ForeColor = lacivert, UseVisualStyleBackColor = false,
            Visible = ekleyebilir
        };
        ekle.FlatAppearance.BorderSize = 0;
        ekle.Click += (_, _) =>
        {
            if (!CalisanEkle.Goster(sayfa)) return;
            arama.Clear();
            Yenile();
            MessageBox.Show(sayfa, "Çalışan eklendi.", "Çalışan Ekle", MessageBoxButtons.OK, MessageBoxIcon.Information);
        };
        alt.Controls.Add(secim);
        alt.Controls.Add(ata);
        alt.Controls.Add(ekle);
        sayfa.Controls.Add(tablo);
        sayfa.Controls.Add(alt);
        sayfa.Controls.Add(ust);

        arama.TextChanged += (_, _) => Yenile();
        tablo.SelectionChanged += (_, _) => SecimiGoster();
        ata.Click += (_, _) =>
        {
            if (SeciliHesap() is not { Sef: false } hesap) return;
            if (MessageBox.Show(sayfa, $"{hesap.AdSoyad}, {hesap.Departman} şefi olarak atansın mı?",
                "Şef atama", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != DialogResult.Yes) return;
            Hesap.SefYap(hesap.Ad);
            Yenile();
        };
        Yenile();
        return sayfa;

        Hesap? SeciliHesap() => tablo.SelectedRows.Count == 1
            ? tablo.SelectedRows[0].Tag as Hesap
            : null;

        void SecimiGoster()
        {
            var hesap = SeciliHesap();
            ata.Enabled = hesap is { Sef: false };
            secim.Text = hesap is null
                ? (tablo.Rows.Count == 0 ? "Aramaya uygun çalışan bulunamadı."
                    : sefAtayabilir ? "Şef atamak için bir çalışan seçin." : $"{tablo.Rows.Count} çalışan listeleniyor.")
                : $"{hesap.AdSoyad}  •  {hesap.Departman}" + (hesap.Sef ? "  •  Şef" : "");
        }

        void Yenile()
        {
            string sorgu = arama.Text.Trim();
            tablo.Rows.Clear();
            foreach (var hesap in Hesap.Calisanlar
                .Where(h => h.Ad.Contains(sorgu, StringComparison.OrdinalIgnoreCase) ||
                    h.AdSoyad.Contains(sorgu, StringComparison.CurrentCultureIgnoreCase) ||
                    h.Departman.Contains(sorgu, StringComparison.CurrentCultureIgnoreCase))
                .OrderBy(h => h.AdSoyad, StringComparer.CurrentCultureIgnoreCase))
                // Giriş hesabı olmayan personelde Ad alanı çalışan numarasıdır; kullanıcı adı gibi gösterilmez
                tablo.Rows[tablo.Rows.Add(hesap.AdSoyad, hesap.Departman, hesap.Sef ? "Şef" : "Çalışan",
                    hesap.Ad.All(char.IsAsciiDigit) ? "(giriş hesabı yok)" : hesap.Ad)].Tag = hesap;

            tablo.CurrentCell = null;
            tablo.ClearSelection();
            SecimiGoster();
        }
    }
}
