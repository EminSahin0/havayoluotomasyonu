using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Panel modüllerinin ortak sözleşmesi: sekmeye her geçişte veriyi tazeler.
public interface IModul
{
    void Yenile();
}

// Tek panel formu (belgedeki öneri): her rol için ayrı form yazmak yerine
// sekmeler kullanıcının yetkisine göre eklenir. Her sekme ayrı bir UserControl'dür;
// böylece her üye kendi modülünün dosyasında çalışır, aynı dosyada çakışma olmaz.
public partial class FrmPanel : Form
{
    public bool CikisYapildi { get; private set; }

    public FrmPanel()
    {
        InitializeComponent();
    }

    private void FrmPanel_Load(object sender, EventArgs e)
    {
        var k = Oturum.AktifKullanici;
        var yetki = Oturum.Yetki;
        Text = $"AKEM Jet - {yetki.RolAdi}";
        lblHosgeldin.Text = $"Hoş geldiniz, {k.AdSoyad}   •   {yetki.RolAdi}   •   {CalisanServisi.Rozet(k.IseGirisTarihi)} rozet";

        // Sekme sırası: operasyon → satış → havalimanı → yönetim
        ModulEkle(Modul.Seferler, "Seferler", () => new UcSeferler());
        ModulEkle(Modul.Filo, "Filo", () => new UcFilo());
        ModulEkle(Modul.Ucuslar, "Uçuşlar", () => new UcUcuslar());
        ModulEkle(Modul.YolcuIslemleri, "Yolcu İşlemleri", () => new UcYolcuIslemleri());
        ModulEkle(Modul.CheckIn, "Check-in", () => new UcCheckIn());
        ModulEkle(Modul.Yolcular, "Yolcular / Kara Liste", () => new UcYolcular());
        ModulEkle(Modul.Calisanlar, yetki.TumCalisanlariGorur ? "Çalışanlar" : "Ekibim", () => new UcCalisanlar());

        AktifModuluYenile();
    }

    private void ModulEkle(Modul modul, string baslik, Func<UserControl> olustur)
    {
        if (!Oturum.Yetki.Gorebilir(modul)) return;
        var kontrol = olustur();
        kontrol.Dock = DockStyle.Fill;
        var sekme = new TabPage(baslik) { Padding = new Padding(8), UseVisualStyleBackColor = true };
        sekme.Controls.Add(kontrol);
        tabAna.TabPages.Add(sekme);
    }

    private void AktifModuluYenile()
    {
        if (tabAna.SelectedTab?.Controls.Count > 0 && tabAna.SelectedTab.Controls[0] is IModul modul)
            modul.Yenile();
    }

    // Sekmeye her geçişte güncel veriyi göster
    private void tabAna_SelectedIndexChanged(object sender, EventArgs e) => AktifModuluYenile();

    private void pnlUst_Paint(object sender, PaintEventArgs e)
    {
        Tema.LogoCiz(e.Graphics, new Point(14, 10), 0.8f, Color.White);
    }

    private void btnCikis_Click(object sender, EventArgs e)
    {
        CikisYapildi = true;
        Close();
    }
}
