namespace proje;

internal static class YonetimSekmeleri
{
    public static TabPage GenelBakis()
    {
        var sayfa = new TabPage("Genel Bakış") { BackColor = Color.White };
        var alan = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(20) };
        sayfa.Controls.Add(alan);
        Kart("Kesilen bilet", Bilet.Kayitlar.Count);
        Kart("Check-in yapılan", Bilet.Kayitlar.Count(b => b.Koltuk is not null));
        Kart("Uçağa binen", Bilet.Kayitlar.Count(b => b.Bindi));
        Kart("Boarding başlayan sefer", Bilet.BoardingSeferleri.Count);
        return sayfa;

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

    public static TabPage Calisanlar()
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
        alt.Controls.Add(secim);
        alt.Controls.Add(ata);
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
            ? Hesap.Calisanlar.FirstOrDefault(h => Equals(h.Ad, tablo.SelectedRows[0].Cells["Ad"].Value))
            : null;

        void SecimiGoster()
        {
            var hesap = SeciliHesap();
            ata.Enabled = hesap is { Sef: false };
            secim.Text = hesap is null
                ? (tablo.Rows.Count == 0 ? "Aramaya uygun çalışan bulunamadı." : "Şef atamak için bir çalışan seçin.")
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
                tablo.Rows.Add(hesap.AdSoyad, hesap.Departman, hesap.Sef ? "Şef" : "Çalışan", hesap.Ad);

            tablo.CurrentCell = null;
            tablo.ClearSelection();
            SecimiGoster();
        }
    }
}
