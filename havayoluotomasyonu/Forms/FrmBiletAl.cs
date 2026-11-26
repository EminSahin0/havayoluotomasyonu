using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 3: Bilet Al. Paket (Basic / Eco / Flex / Business), TC, ad soyad, telefon alınır; onaydan sonra PNR oluşur.
// Paket; fiyatı, bagaj hakkını ve iptalde iade oranını belirler. Koltuk check-in'de seçilir.
public partial class FrmBiletAl : Form
{
    private readonly BiletServisi _servis = new();
    private readonly Sefer _sefer;
    private Yolcu _kayitliYolcu;
    private RadioButton[] _paketDugmeleri;

    public FrmBiletAl(Sefer sefer)
    {
        InitializeComponent();
        _sefer = sefer;
    }

    private void FrmBiletAl_Load(object sender, EventArgs e)
    {
        lblSeferBilgi.Text =
            $"{_sefer.SeferNo}   {_sefer.KalkisSehir} ({_sefer.KalkisKod}) → {_sefer.VarisSehir} ({_sefer.VarisKod})\n" +
            $"{_sefer.KalkisZamani:dd.MM.yyyy  HH:mm} - {_sefer.VarisZamani:HH:mm}   •   {_sefer.ModelAd}";

        _paketDugmeleri = new[] { rdoBasic, rdoEco, rdoFlex, rdoBusiness };
        for (int i = 0; i < Paket.Hepsi.Length; i++)
        {
            var p = Paket.Hepsi[i];
            var rdo = _paketDugmeleri[i];
            int bos = _sefer.SinifBosKoltuk(p.Sinif);
            bool businessYok = p.Sinif == BiletSinif.Business && _sefer.BusinessKoltuk == 0;
            rdo.Tag = p;
            rdo.Text = businessYok
                ? $"{p.Ad}   (bu uçakta business bölümü yok)"
                : $"{p.Ad,-9} {_sefer.FiyatOf(p.Ad),10:N2} ₺    {p.Aciklama}   ({bos} boş)";
            rdo.Enabled = !businessYok && bos > 0;
        }
        // Varsayılan paket Eco; dolu ise satılabilir ilk paket
        var varsayilan = rdoEco.Enabled ? rdoEco : _paketDugmeleri.FirstOrDefault(r => r.Enabled);
        if (varsayilan != null) varsayilan.Checked = true;
    }

    private string SeciliPaket => (_paketDugmeleri.FirstOrDefault(r => r.Checked)?.Tag as PaketTanim)?.Ad;

    private void SadeceRakam_KeyPress(object sender, KeyPressEventArgs e)
    {
        if (!char.IsDigit(e.KeyChar) && !char.IsControl(e.KeyChar)) e.Handled = true;
    }

    // TC 11 haneye ulaşınca yolcu kayıtlı mı diye bakılır; kayıtlıysa yeni kayıt açılmaz (TC tekildir).
    private void txtTc_TextChanged(object sender, EventArgs e)
    {
        _kayitliYolcu = null;
        lblTcDurum.Text = "";
        txtAdSoyad.ReadOnly = txtTelefon.ReadOnly = false;
        btnBiletKes.Enabled = true;

        if (txtTc.Text.Length != 11) return;
        if (!Dogrulama.TcGecerliMi(txtTc.Text))
        {
            lblTcDurum.ForeColor = Tema.Kirmizi;
            lblTcDurum.Text = "TC 0 ile başlayamaz.";
            return;
        }

        try { _kayitliYolcu = _servis.YolcuBul(txtTc.Text); }
        catch (Exception ex) { Mesaj.Hata(ex); return; }

        if (_kayitliYolcu == null)
        {
            lblTcDurum.ForeColor = Color.Gray;
            lblTcDurum.Text = "Yeni yolcu: ad soyad ve telefon girin.";
            return;
        }
        txtAdSoyad.Text = _kayitliYolcu.AdSoyad;
        txtTelefon.Text = _kayitliYolcu.Telefon;
        txtAdSoyad.ReadOnly = txtTelefon.ReadOnly = true;
        if (_kayitliYolcu.KaraListe)
        {
            lblTcDurum.ForeColor = Tema.Kirmizi;
            lblTcDurum.Text = "⚠ Bu yolcu kara listede. Bilet kesilemez.";
            btnBiletKes.Enabled = false;
        }
        else
        {
            lblTcDurum.ForeColor = Tema.Yesil;
            lblTcDurum.Text = "Kayıtlı yolcu bulundu, bilgiler getirildi.";
        }
    }

    private void btnBiletKes_Click(object sender, EventArgs e)
    {
        string paket = SeciliPaket;
        if (paket == null) { Mesaj.Uyari("Paket seçin."); return; }
        if (!Mesaj.Onayla($"{txtAdSoyad.Text.Trim()} adına {_sefer.SeferNo} seferine {paket} paketiyle bilet kesilecek " +
                          $"({_sefer.FiyatOf(paket):N2} ₺). Emin misiniz?"))
            return;
        try
        {
            string pnr = _servis.BiletSat(_sefer.Id, paket, txtTc.Text, txtAdSoyad.Text, txtTelefon.Text);
            var p = Paket.Getir(paket);
            Mesaj.Bilgi($"Bilet kesildi.\n\nPNR: {pnr}\nPaket: {paket} ({p.Sinif})\nBagaj hakkı: " +
                        (p.BagajKg == 0 ? "sadece kabin bagajı" : $"{p.BagajKg} kg") +
                        "\n\nKoltuk seçimi check-in sırasında yapılır.");
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
