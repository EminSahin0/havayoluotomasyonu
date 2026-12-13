namespace proje;

internal static class PanelGezinme
{
    public static Action<TabPage> Uygula(Form form, Control baslik, TabControl sekmeler, Action<TabPage>? sayfaAcildi = null)
    {
        var ust = new FlowLayoutPanel
        {
            Dock = DockStyle.Top, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = true,
            Padding = new Padding(12, 4, 12, 4),
            BackColor = Color.FromArgb(235, 239, 244)
        };
        TabPage? gosterilen = null;
        var dugmeler = new Dictionary<TabPage, Button>();
        var icerik = new Panel { Dock = DockStyle.Fill, BackColor = Color.White };
        var font = new Font("Segoe UI", 10F);
        ust.Disposed += (_, _) => font.Dispose();
        foreach (TabPage sayfa in sekmeler.TabPages)
        {
            var dugme = new Button
            {
                Text = sayfa.Text, Font = font, Height = 32,
                Width = TextRenderer.MeasureText(sayfa.Text, font).Width + 22,
                Margin = new Padding(0, 0, 4, 3), FlatStyle = FlatStyle.Flat,
                UseVisualStyleBackColor = false
            };
            dugme.FlatAppearance.BorderSize = 0;
            dugme.FlatAppearance.MouseOverBackColor = Color.White;
            dugme.Click += (_, _) => Goster(sayfa);
            dugme.Paint += (_, e) =>
            {
                if (gosterilen != sayfa) return;
                using var turuncu = new SolidBrush(Color.FromArgb(230, 126, 34));
                e.Graphics.FillRectangle(turuncu, 0, dugme.ClientSize.Height - 3, dugme.ClientSize.Width, 3);
            };
            dugmeler.Add(sayfa, dugme);
            ust.Controls.Add(dugme);
        }

        TabPage? ilkSayfa = sekmeler.SelectedTab;
        sekmeler.Visible = false;
        var govde = new Panel { Dock = DockStyle.Fill };
        govde.Controls.Add(icerik);
        govde.Controls.Add(ust);
        form.Controls.Add(govde);
        baslik.SendToBack();
        govde.BringToFront();
        if (ilkSayfa is not null) Goster(ilkSayfa);
        return Goster;

        void Goster(TabPage hedef)
        {
            if (gosterilen == hedef) return;
            icerik.SuspendLayout();
            foreach (Control kontrol in icerik.Controls.Cast<Control>().ToArray())
            {
                icerik.Controls.Remove(kontrol);
                gosterilen?.Controls.Add(kontrol);
            }
            foreach (Control kontrol in hedef.Controls.Cast<Control>().ToArray())
            {
                icerik.Controls.Add(kontrol);
            }
            gosterilen = hedef;
            icerik.Padding = hedef.Padding;
            icerik.BackColor = hedef.BackColor;
            icerik.ResumeLayout(true);
            foreach (var (sayfa, dugme) in dugmeler)
            {
                bool secili = sayfa == hedef;
                dugme.BackColor = secili ? Color.White : ust.BackColor;
                dugme.ForeColor = secili ? Color.FromArgb(11, 37, 69) : Color.FromArgb(57, 77, 100);
                dugme.AccessibleDescription = secili ? "Seçili sayfa" : string.Empty;
                dugme.Invalidate();
            }
            sayfaAcildi?.Invoke(hedef);
        }
    }
}
