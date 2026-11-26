using System.Drawing.Drawing2D;

namespace havayoluotomasyonu.Helpers;

// Uygulamanın renkleri ve AKEM Jet logosu tek yerde.
// Logo kodla çizilir; başka bir firmanın logosu kullanılmaz.
public static class Tema
{
    public static readonly Color Lacivert = Color.FromArgb(11, 37, 69);
    public static readonly Color Turuncu = Color.FromArgb(230, 126, 34);
    public static readonly Color AcikGri = Color.FromArgb(244, 246, 249);
    public static readonly Color Yesil = Color.FromArgb(39, 174, 96);
    public static readonly Color Kirmizi = Color.FromArgb(192, 57, 43);

    // DataGridView'lerin ortak görünümü
    public static void GridAyarla(DataGridView dgv)
    {
        dgv.AllowUserToAddRows = false;
        dgv.AllowUserToDeleteRows = false;
        dgv.ReadOnly = true;
        dgv.MultiSelect = false;
        dgv.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
        dgv.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        dgv.RowHeadersVisible = false;
        dgv.BackgroundColor = Color.White;
        dgv.BorderStyle = BorderStyle.None;
        dgv.EnableHeadersVisualStyles = false;
        dgv.ColumnHeadersDefaultCellStyle.BackColor = Lacivert;
        dgv.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        dgv.ColumnHeadersDefaultCellStyle.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold);
        dgv.ColumnHeadersHeight = 34;
        dgv.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;
        dgv.DefaultCellStyle.SelectionBackColor = Color.FromArgb(52, 101, 164);
        dgv.AlternatingRowsDefaultCellStyle.BackColor = AcikGri;
        dgv.RowTemplate.Height = 30;
    }

    // Logo: turuncu daire içinde uçak silüeti + "AKEM Jet" yazısı
    public static void LogoCiz(Graphics g, Point konum, float olcek, Color yaziRengi)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        float d = 44 * olcek;
        var daire = new RectangleF(konum.X, konum.Y, d, d);
        using (var firca = new SolidBrush(Turuncu))
            g.FillEllipse(firca, daire);

        // Uçak silüeti (gövde + kanat + kuyruk), dairenin merkezine göre
        float cx = daire.X + d / 2, cy = daire.Y + d / 2, s = d / 44f;
        PointF P(float x, float y) => new PointF(cx + x * s, cy + y * s);
        var ucak = new[]
        {
            P(16, 0), P(10, -2), P(-2, -2), P(-8, -13), P(-12, -13), P(-7, -2),
            P(-13, -2), P(-16, -7), P(-18, -7), P(-16, 0), P(-18, 7), P(-16, 7),
            P(-13, 2), P(-7, 2), P(-12, 13), P(-8, 13), P(-2, 2), P(10, 2)
        };
        using (var beyaz = new SolidBrush(Color.White))
            g.FillPolygon(beyaz, ucak);

        using var font1 = new Font("Segoe UI", 20 * olcek, FontStyle.Bold);
        using var font2 = new Font("Segoe UI", 20 * olcek, FontStyle.Regular);
        using var yazi = new SolidBrush(yaziRengi);
        using var turuncu = new SolidBrush(Turuncu);
        float x = daire.Right + 8 * olcek;
        float y = daire.Y + (d - font1.GetHeight(g)) / 2;
        g.DrawString("AKEM", font1, yazi, x, y);
        x += g.MeasureString("AKEM", font1).Width - 6 * olcek;
        g.DrawString("Jet", font2, turuncu, x, y);
    }
}
