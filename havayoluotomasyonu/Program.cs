using havayoluotomasyonu.Forms;
using havayoluotomasyonu.Helpers;

namespace havayoluotomasyonu;

static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();

        // Akış: Giriş → yetkiye göre sekmeleri açılan tek panel → "Çıkış Yap" denirse tekrar giriş.
        // Panel çarpıyla kapatılırsa uygulama biter.
        while (true)
        {
            using (var giris = new FrmGiris())
            {
                if (giris.ShowDialog() != DialogResult.OK) return;
            }

            var panel = new FrmPanel();
            Application.Run(panel);
            bool cikisYapildi = panel.CikisYapildi;

            Oturum.AktifKullanici = null;
            if (!cikisYapildi) return;
        }
    }
}
