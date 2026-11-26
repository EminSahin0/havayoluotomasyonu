using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 2: Uçak modeli ekleme. Koltuk sayıları 6'şar artar (6'lı düzen, A-F).
public partial class FrmModelEkle : Form
{
    private readonly FiloServisi _servis = new();

    public FrmModelEkle()
    {
        InitializeComponent();
    }

    private void FrmModelEkle_Load(object sender, EventArgs e)
    {
        try { cmbMarka.DataSource = _servis.Markalar(); }
        catch (Exception ex) { Mesaj.Hata(ex); }
        ToplamGoster();
    }

    private void Koltuk_ValueChanged(object sender, EventArgs e) => ToplamGoster();

    private void ToplamGoster()
    {
        int bus = (int)nudBusiness.Value, eko = (int)nudEkonomi.Value;
        lblToplam.Text = $"Toplam {bus + eko} koltuk  •  {bus / 6} business + {eko / 6} ekonomi sırası";
    }

    private void btnKaydet_Click(object sender, EventArgs e)
    {
        var m = new UcakModel
        {
            MarkaId = (cmbMarka.SelectedItem as UcakMarka)?.Id ?? 0,
            Ad = txtAd.Text,
            BusinessKoltuk = (int)nudBusiness.Value,
            EkonomiKoltuk = (int)nudEkonomi.Value,
            MenzilKm = (int)nudMenzil.Value,
            MinKabinMemuru = (int)nudMinKabin.Value
        };
        try
        {
            _servis.ModelEkle(m);
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
