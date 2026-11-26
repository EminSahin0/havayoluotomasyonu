using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 2: Uçak ekleme ve düzenleme.
// Kayıtlı uçağın modeli değiştirilemez: satılmış biletlerin koltuk düzeni modele bağlıdır.
public partial class FrmUcakDuzenle : Form
{
    private readonly FiloServisi _servis = new();
    private readonly Ucak _ucak;   // null ise yeni kayıt

    public FrmUcakDuzenle(Ucak ucak)
    {
        InitializeComponent();
        _ucak = ucak;
    }

    private void FrmUcakDuzenle_Load(object sender, EventArgs e)
    {
        nudUretimYili.Maximum = DateTime.Today.Year;
        dtpSonBakim.MaxDate = DateTime.Today;
        cmbDurum.Items.AddRange(UcakDurum.Hepsi.Select(UcakDurum.Goster).ToArray());

        List<UcakModel> modeller;
        try { modeller = _servis.Modeller(); }
        catch (Exception ex) { Mesaj.Hata(ex); return; }
        cmbModel.DataSource = modeller;

        if (_ucak == null)
        {
            Text = "Yeni Uçak";
            nudUretimYili.Value = DateTime.Today.Year;
            cmbDurum.SelectedIndex = 0;
            dtpSonBakim.Checked = false;
        }
        else
        {
            Text = $"Uçak: {_ucak.KuyrukNo}";
            txtKuyrukNo.Text = _ucak.KuyrukNo;
            cmbModel.SelectedIndex = modeller.FindIndex(m => m.Id == _ucak.ModelId);
            cmbModel.Enabled = false;
            lblModelNot.Text = "Kayıtlı uçağın modeli değiştirilemez.";
            nudUretimYili.Value = _ucak.UretimYili;
            nudUcusSaati.Value = _ucak.ToplamUcusSaati;
            dtpSonBakim.Checked = _ucak.SonBakimTarihi.HasValue;
            if (_ucak.SonBakimTarihi.HasValue) dtpSonBakim.Value = _ucak.SonBakimTarihi.Value;
            cmbDurum.SelectedIndex = Array.IndexOf(UcakDurum.Hepsi, _ucak.Durum);
        }
    }

    private void btnKaydet_Click(object sender, EventArgs e)
    {
        var u = new Ucak
        {
            Id = _ucak?.Id ?? 0,
            KuyrukNo = txtKuyrukNo.Text,
            ModelId = (cmbModel.SelectedItem as UcakModel)?.Id ?? 0,
            UretimYili = (int)nudUretimYili.Value,
            ToplamUcusSaati = nudUcusSaati.Value,
            SonACheckSaati = _ucak?.SonACheckSaati ?? nudUcusSaati.Value,
            SonBakimTarihi = dtpSonBakim.Checked ? dtpSonBakim.Value.Date : null,
            Durum = UcakDurum.Hepsi[cmbDurum.SelectedIndex]
        };
        if (_ucak != null && !Mesaj.Onayla($"{u.KuyrukNo.Trim().ToUpper()} bilgileri güncellenecek. Emin misiniz?")) return;
        try
        {
            _servis.UcakKaydet(u);
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
