using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 2: Uçak markası ekleme (Airbus, Boeing, ATR...)
public partial class FrmMarkaEkle : Form
{
    private readonly FiloServisi _servis = new();

    public FrmMarkaEkle()
    {
        InitializeComponent();
    }

    private void btnKaydet_Click(object sender, EventArgs e)
    {
        try
        {
            _servis.MarkaEkle(txtAd.Text);
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
