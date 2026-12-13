namespace proje;

internal static class EkranStili
{
    public static Color Lacivert => Color.FromArgb(11, 37, 69);
    public static Color Turuncu => Color.FromArgb(230, 126, 34);
    public static Color Krem => Color.FromArgb(242, 237, 230);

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
}
