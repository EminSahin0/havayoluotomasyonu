using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 2: Uçuş Operasyonları'nın sefer eklediği pencere.
// Kurallar SeferServisi'nde: kalkış = varış olamaz, uçak çakışamaz, geçmiş tarih olamaz,
// bakımdaki uçak atanamaz, business fiyatı ekonomiden düşük olamaz.
public partial class FrmSeferEkle : Form
{
    private readonly SeferServisi _servis = new();

    public FrmSeferEkle()
    {
        InitializeComponent();
    }

    private void FrmSeferEkle_Load(object sender, EventArgs e)
    {
        try
        {
            var havalimanlari = _servis.Havalimanlari();
            // İki ComboBox aynı listeyi paylaşırsa seçimleri birbirine bağlanır, bu yüzden kopya veriyoruz
            cmbKalkis.DataSource = havalimanlari.ToList();
            cmbVaris.DataSource = havalimanlari.ToList();
            if (havalimanlari.Count > 1) cmbVaris.SelectedIndex = 1;
            cmbUcak.DataSource = _servis.SefereUygunUcaklar();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }

        dtpTarih.MinDate = DateTime.Today;
        dtpTarih.Value = DateTime.Today.AddDays(1);
        dtpSaat.Value = DateTime.Today.AddHours(10);
    }

    // Business bölümü olmayan uçakta (ör. ATR) business fiyatı girilmez
    private void cmbUcak_SelectedIndexChanged(object sender, EventArgs e)
    {
        bool businessVar = cmbUcak.SelectedItem is Ucak u && u.BusinessKoltuk > 0;
        nudBusinessFiyat.Enabled = lblBusinessFiyat.Enabled = businessVar;
    }

    private void btnKaydet_Click(object sender, EventArgs e)
    {
        if (cmbKalkis.SelectedItem is not Havalimani kalkis ||
            cmbVaris.SelectedItem is not Havalimani varis ||
            cmbUcak.SelectedItem is not Ucak ucak)
        {
            Mesaj.Uyari("Kalkış, varış ve uçak seçin.");
            return;
        }

        var s = new Sefer
        {
            SeferNo = txtSeferNo.Text,
            KalkisId = kalkis.Id,
            VarisId = varis.Id,
            UcakId = ucak.Id,
            KalkisZamani = dtpTarih.Value.Date + dtpSaat.Value.TimeOfDay,
            SureDakika = (int)nudSure.Value,
            Kapi = txtKapi.Text,
            Fiyat = nudFiyat.Value,
            BusinessFiyat = nudBusinessFiyat.Value
        };
        // Saniye kısmını sıfırla (10:00:37 değil 10:00:00 olsun)
        s.KalkisZamani = s.KalkisZamani.AddSeconds(-s.KalkisZamani.Second);

        if (!Mesaj.Onayla($"{s.SeferNo.ToUpper()} seferi {kalkis.Kod} → {varis.Kod}, " +
                          $"{s.KalkisZamani:dd.MM.yyyy HH:mm} olarak eklenecek. Emin misiniz?"))
            return;

        try
        {
            _servis.Ekle(s);
            Mesaj.Bilgi("Sefer eklendi.");
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
