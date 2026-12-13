namespace proje;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        ApplicationConfiguration.Initialize();
        using var tekOturum = new Mutex(true, "AKEM-Jet-Yerel-Oturum", out bool ilkOturum);
        if (!ilkOturum || !YerelKayit.Yukle()) return;

        while (true)
        {
            Hesap hesap;
            using (var giris = new Form1())
            {
                if (giris.ShowDialog() != DialogResult.OK || giris.AktifHesap is not Hesap kullanici)
                    return;
                hesap = kullanici;
            }

            if (hesap.Tur == HesapTuru.Musteri)
            {
                using var panel = new FrmMusteri(hesap);
                Application.Run(panel);
                YerelKayit.Kaydet();
                if (!panel.CikisYapildi) return;
            }
            else
            {
                using var panel = new frmPanel(hesap);
                Application.Run(panel);
                YerelKayit.Kaydet();
                if (!panel.CikisYapildi) return;
            }
        }
    }
}
