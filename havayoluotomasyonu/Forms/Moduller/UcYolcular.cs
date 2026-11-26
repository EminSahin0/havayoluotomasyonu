using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 3: Yolcular sekmesi (Genel Müdür). Yolculara sadece kara liste işlemi yapılır.
public partial class UcYolcular : UserControl, IModul
{
    private readonly YolcuServisi _servis = new();

    public UcYolcular()
    {
        InitializeComponent();
        Tema.GridAyarla(dgvYolcular);
        dgvYolcular.Columns.Add("Tc", "TC Kimlik No");
        dgvYolcular.Columns.Add("AdSoyad", "Ad Soyad");
        dgvYolcular.Columns.Add("Telefon", "Telefon");
        dgvYolcular.Columns.Add("KaraListe", "Kara Liste");
    }

    public void Yenile()
    {
        try
        {
            dgvYolcular.Rows.Clear();
            foreach (var y in _servis.Listele(txtYolcuAra.Text))
            {
                int i = dgvYolcular.Rows.Add(y.Tc, y.AdSoyad, y.Telefon, y.KaraListe ? "EVET" : "Hayır");
                dgvYolcular.Rows[i].Tag = y;
                if (y.KaraListe)
                {
                    dgvYolcular.Rows[i].DefaultCellStyle.BackColor = Color.FromArgb(250, 219, 216);
                    dgvYolcular.Rows[i].DefaultCellStyle.ForeColor = Tema.Kirmizi;
                }
            }
            lblYolcuSayisi.Text = $"{dgvYolcular.Rows.Count} yolcu";
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void txtYolcuAra_TextChanged(object sender, EventArgs e) => Yenile();

    private void KaraListeDegistir(bool ekle)
    {
        if (dgvYolcular.CurrentRow?.Tag is not Yolcu y) { Mesaj.Uyari("Önce listeden bir yolcu seçin."); return; }
        if (y.KaraListe == ekle)
        {
            Mesaj.Uyari(ekle ? "Bu yolcu zaten kara listede." : "Bu yolcu kara listede değil.");
            return;
        }
        string soru = ekle
            ? $"{y.AdSoyad} kara listeye eklenecek. Bu yolcuya bilet kesilemeyecek ve check-in yapılamayacak. Emin misiniz?"
            : $"{y.AdSoyad} kara listeden çıkarılacak. Emin misiniz?";
        if (!Mesaj.Onayla(soru)) return;
        try
        {
            _servis.KaraListeAyarla(y, ekle);
            Yenile();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void btnKaraListeEkle_Click(object sender, EventArgs e) => KaraListeDegistir(true);
    private void btnKaraListeCikar_Click(object sender, EventArgs e) => KaraListeDegistir(false);
}
