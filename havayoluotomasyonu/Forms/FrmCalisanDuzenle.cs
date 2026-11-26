using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 1: Çalışan ekleme ve güncelleme penceresi.
// Giriş hesabı isteğe bağlıdır (her çalışanın panele girmesi gerekmez).
// Mevcut şifre asla gösterilmez; sadece yeni şifre atanabilir.
public partial class FrmCalisanDuzenle : Form
{
    private readonly CalisanServisi _servis = new();
    private readonly Calisan _calisan;              // null ise yeni kayıt
    private readonly List<Departman> _departmanlar;
    private readonly int _onerilenDepartmanId;

    public FrmCalisanDuzenle(Calisan calisan, List<Departman> departmanlar, int onerilenDepartmanId)
    {
        InitializeComponent();
        _calisan = calisan;
        _departmanlar = departmanlar;
        _onerilenDepartmanId = onerilenDepartmanId;
    }

    private void FrmCalisanDuzenle_Load(object sender, EventArgs e)
    {
        cmbDepartman.Items.AddRange(_departmanlar.ToArray());
        cmbDepartman.Enabled = Oturum.Yetki.TumCalisanlariGorur;
        cmbDurum.Items.AddRange(CalisanDurum.Hepsi.Select(CalisanDurum.Goster).ToArray());
        dtpIseGiris.MaxDate = DateTime.Today;

        var c = _calisan;
        if (c == null)
        {
            Text = "Yeni Çalışan";
            DepartmanSec(_onerilenDepartmanId);
            dtpIseGiris.Value = DateTime.Today;
            cmbDurum.SelectedIndex = 0;
            chkHesap.Checked = false;
            chkHesapAktif.Checked = true;
        }
        else
        {
            Text = "Çalışanı Güncelle";
            txtAdSoyad.Text = c.AdSoyad;
            DepartmanSec(c.DepartmanId);
            txtUnvan.Text = c.Unvan;
            dtpIseGiris.Value = c.IseGirisTarihi;
            cmbDurum.SelectedIndex = Array.IndexOf(CalisanDurum.Hepsi, c.Durum);
            chkHesap.Checked = c.HesabiVar;
            txtKullaniciAdi.Text = c.KullaniciAdi;
            chkHesapAktif.Checked = !c.HesabiVar || c.HesapAktif;
            if (c.SefMi) lblSefBilgi.Text = $"★ {c.DepartmanAd} şefi";
        }
        RozetGoster();
        HesapAlanlariniAyarla();
    }

    private void DepartmanSec(int id)
    {
        int i = _departmanlar.FindIndex(d => d.Id == id);
        cmbDepartman.SelectedIndex = i >= 0 ? i : 0;
    }

    private void dtpIseGiris_ValueChanged(object sender, EventArgs e) => RozetGoster();

    private void RozetGoster()
    {
        string rozet = CalisanServisi.Rozet(dtpIseGiris.Value);
        lblRozet.Text = "● " + rozet + " rozet";
        lblRozet.ForeColor = CalisanServisi.RozetRengi(rozet);
    }

    private void chkHesap_CheckedChanged(object sender, EventArgs e) => HesapAlanlariniAyarla();

    private void HesapAlanlariniAyarla()
    {
        bool acik = chkHesap.Checked;
        txtKullaniciAdi.Enabled = txtSifre.Enabled = txtSifreTekrar.Enabled = chkHesapAktif.Enabled = acik;
        bool hesapVar = _calisan?.HesabiVar == true;
        lblSifreBilgi.Text = !acik ? "Bu çalışan sisteme giriş yapamaz."
                           : hesapVar ? "Şifreyi değiştirmek istemiyorsanız boş bırakın."
                           : "Yeni hesap için şifre zorunludur (en az 6 karakter).";
    }

    private void btnKaydet_Click(object sender, EventArgs e)
    {
        if (chkHesap.Checked && txtSifre.Text != txtSifreTekrar.Text)
        {
            Mesaj.Uyari("Girilen şifreler birbiriyle aynı değil.");
            return;
        }
        if (cmbDepartman.SelectedItem is not Departman dep)
        {
            Mesaj.Uyari("Departman seçin.");
            return;
        }

        var c = new Calisan
        {
            Id = _calisan?.Id ?? 0,
            AdSoyad = txtAdSoyad.Text,
            DepartmanId = dep.Id,
            Unvan = txtUnvan.Text,
            IseGirisTarihi = dtpIseGiris.Value.Date,
            Durum = CalisanDurum.Hepsi[cmbDurum.SelectedIndex]
        };

        string soru = _calisan == null
            ? $"{c.AdSoyad.Trim()} adlı çalışan {dep.Ad} departmanına eklenecek. Emin misiniz?"
            : "Çalışan bilgileri güncellenecek. Emin misiniz?";
        if (_calisan?.HesabiVar == true && !chkHesap.Checked)
            soru = "Bu çalışanın giriş hesabı silinecek (çalışan kaydı kalır). Emin misiniz?";
        if (!Mesaj.Onayla(soru)) return;

        try
        {
            _servis.Kaydet(c, chkHesap.Checked, txtKullaniciAdi.Text, txtSifre.Text, chkHesapAktif.Checked);
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
