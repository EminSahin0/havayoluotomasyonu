namespace proje;

internal static class EkranStili
{
    public static Color Lacivert => Color.FromArgb(11, 37, 69);
    public static Color Turuncu => Color.FromArgb(230, 126, 34);
    public static Color Krem => Color.FromArgb(242, 237, 230);
    public static Color Kirmizi => Color.FromArgb(253, 222, 218);
    public static Color Sari => Color.FromArgb(255, 236, 200);
    public static Color Mavi => Color.FromArgb(214, 228, 245);
    public static Color Yesil => Color.FromArgb(222, 242, 222);

    public static void Dugme(Button dugme, bool anaIslem = true)
    {
        dugme.FlatStyle = FlatStyle.Flat;
        dugme.UseVisualStyleBackColor = false;
        dugme.BackColor = anaIslem ? Turuncu : Color.White;
        dugme.ForeColor = Lacivert;
        dugme.FlatAppearance.BorderSize = anaIslem ? 0 : 1;
        dugme.FlatAppearance.BorderColor = Color.FromArgb(183, 199, 217);
        dugme.Padding = new Padding(8, 0, 8, 0);
    }

    public static Button YeniDugme(string metin, Action tikla, bool anaIslem = true)
    {
        var dugme = new Button { Text = metin, AutoSize = true, Height = 32, Margin = new Padding(3, 3, 6, 3) };
        Dugme(dugme, anaIslem);
        dugme.Click += (_, _) => tikla();
        return dugme;
    }

    // Projedeki tablolarla aynı görünümde salt okunur bir DataGridView
    public static DataGridView YeniTablo(params string[] sutunlar)
    {
        var tablo = new DataGridView();
        TabloyuHazirla(tablo, sutunlar);
        return tablo;
    }

    public static Label Etiket(string metin) => new() { Text = metin, AutoSize = true, ForeColor = Lacivert, Margin = new Padding(8, 9, 3, 3) };

    public static void TabloyuHazirla(DataGridView tablo, params string[] sutunlar)
    {
        tablo.Dock = DockStyle.Fill;
        tablo.ReadOnly = true;
        tablo.AllowUserToAddRows = false;
        tablo.AllowUserToResizeRows = false;
        tablo.RowHeadersVisible = false;
        tablo.MultiSelect = false;
        tablo.BorderStyle = BorderStyle.None;
        tablo.BackgroundColor = Color.White;
        tablo.EnableHeadersVisualStyles = false;
        tablo.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        tablo.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        tablo.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
        tablo.GridColor = Color.FromArgb(220, 225, 231);
        tablo.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;
        tablo.ColumnHeadersHeight = 36;
        tablo.ColumnHeadersDefaultCellStyle.BackColor = Lacivert;
        tablo.ColumnHeadersDefaultCellStyle.SelectionBackColor = Lacivert;
        tablo.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        tablo.DefaultCellStyle.SelectionBackColor = Color.FromArgb(183, 199, 217);
        tablo.DefaultCellStyle.SelectionForeColor = Lacivert;
        foreach (string baslik in sutunlar) tablo.Columns.Add(baslik, baslik);
    }

    public static Label Baslik(string metin) => new()
    {
        Text = metin, Dock = DockStyle.Top, Height = 30, ForeColor = Lacivert,
        Font = new Font("Segoe UI", 11F, FontStyle.Bold), TextAlign = ContentAlignment.BottomLeft
    };

    // Seçenekli alanları olan küçük giriş formu. Seçenek listesi verilen alan açılır kutu olur.
    // Dönüş: girilen değerler, vazgeçilirse null.
    public static string[]? SecimFormu(Control sahip, string baslik,
        params (string Etiket, string[]? Secenekler, string Varsayilan)[] alanlar)
    {
        using var form = new Form
        {
            Text = baslik, StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, BackColor = Krem, AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink, Padding = new Padding(14)
        };
        var alan = new FlowLayoutPanel
        {
            AutoSize = true, FlowDirection = FlowDirection.TopDown, WrapContents = false, Dock = DockStyle.Fill
        };
        var kontroller = new List<Control>();
        foreach (var (etiket, secenekler, varsayilan) in alanlar)
        {
            alan.Controls.Add(new Label { Text = etiket, AutoSize = true, Margin = new Padding(3, 6, 3, 0) });
            Control kontrol;
            if (secenekler is null)
                kontrol = new TextBox { Width = 330, Text = varsayilan };
            else
            {
                var kutu = new ComboBox { Width = 330, DropDownStyle = ComboBoxStyle.DropDownList };
                kutu.Items.AddRange(secenekler);
                kutu.SelectedItem = varsayilan;
                if (kutu.SelectedIndex < 0 && kutu.Items.Count > 0) kutu.SelectedIndex = 0;
                kontrol = kutu;
            }
            kontrol.AccessibleName = etiket;
            kontroller.Add(kontrol);
            alan.Controls.Add(kontrol);
        }
        var kaydet = YeniDugme("Kaydet", () =>
        {
            if (kontroller.Any(k => string.IsNullOrWhiteSpace(k.Text)))
                MessageBox.Show(form, "Tüm alanları doldurun.");
            else
                form.DialogResult = DialogResult.OK;
        });
        kaydet.Margin = new Padding(3, 14, 3, 3);
        alan.Controls.Add(kaydet);
        form.Controls.Add(alan);
        form.AcceptButton = kaydet;
        return form.ShowDialog(sahip) == DialogResult.OK ? kontroller.Select(k => k.Text.Trim()).ToArray() : null;
    }

    public static string SaatDakika(int dakika) => $"{dakika / 60}:{dakika % 60:00}";
}
