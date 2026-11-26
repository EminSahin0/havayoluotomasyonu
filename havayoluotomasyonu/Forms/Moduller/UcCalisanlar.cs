using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 1: Çalışanlar / Ekibim sekmesi.
//  - Genel Müdür ve İK şefi tüm departmanları görür, diğer şefler sadece kendi ekibini.
//  - Şef atamasını sadece Genel Müdür yapar.
//  - Çalışan silinmez; durumu "Ayrıldı" yapılır.
public partial class UcCalisanlar : UserControl, IModul
{
    private readonly CalisanServisi _servis = new();
    private List<Departman> _departmanlar;   // dialogda seçilebilecek departmanlar

    public UcCalisanlar()
    {
        InitializeComponent();

        Tema.GridAyarla(dgvCalisanlar);
        dgvCalisanlar.Columns.Add("AdSoyad", "Ad Soyad");
        dgvCalisanlar.Columns.Add("Departman", "Departman");
        dgvCalisanlar.Columns.Add("Unvan", "Unvan");
        dgvCalisanlar.Columns.Add("IseGiris", "İşe Giriş");
        dgvCalisanlar.Columns.Add("Rozet", "Deneyim Rozeti");
        dgvCalisanlar.Columns.Add("Durum", "Durum");
        dgvCalisanlar.Columns.Add("Hesap", "Giriş Hesabı");

        btnSefYap.Visible = Oturum.Yetki.SefAtayabilir;
    }

    public void Yenile()
    {
        // İlk açılışta departman filtresi doldurulur; seçim değişince liste zaten yüklenir
        if (_departmanlar == null) { DepartmanlariYukle(); return; }
        Listele();
    }

    private void DepartmanlariYukle()
    {
        try
        {
            var hepsi = _servis.Departmanlar();
            if (Oturum.Yetki.TumCalisanlariGorur)
            {
                _departmanlar = hepsi;
                cmbDepartman.Items.Add(new Departman { Id = 0, Ad = "Tüm departmanlar" });
                cmbDepartman.Items.AddRange(hepsi.ToArray());
            }
            else
            {
                // Şef sadece kendi departmanını görür, filtre kilitli
                _departmanlar = hepsi.Where(d => d.Id == Oturum.AktifKullanici.DepartmanId).ToList();
                cmbDepartman.Items.AddRange(_departmanlar.ToArray());
                cmbDepartman.Enabled = false;
            }
            cmbDepartman.SelectedIndex = 0;   // SelectedIndexChanged listeyi yükler
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void Listele()
    {
        if (cmbDepartman.SelectedItem is not Departman dep) return;
        try
        {
            dgvCalisanlar.Rows.Clear();
            int? depId = dep.Id == 0 ? null : dep.Id;
            foreach (var c in _servis.Listele(depId, chkAyrilanlar.Checked))
            {
                string rozet = CalisanServisi.Rozet(c.IseGirisTarihi);
                string hesap = !c.HesabiVar ? "-" : c.KullaniciAdi + (c.HesapAktif ? "" : " (pasif)");
                int i = dgvCalisanlar.Rows.Add(
                    (c.SefMi ? "★ " : "") + c.AdSoyad, c.DepartmanAd, c.Unvan,
                    c.IseGirisTarihi.ToString("dd.MM.yyyy"), "● " + rozet,
                    CalisanDurum.Goster(c.Durum), hesap);
                var satir = dgvCalisanlar.Rows[i];
                satir.Tag = c;
                satir.Cells["Rozet"].Style.ForeColor = CalisanServisi.RozetRengi(rozet);
                satir.Cells["Rozet"].Style.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold);
                if (c.SefMi) satir.Cells["AdSoyad"].Style.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold);
                if (c.Durum == CalisanDurum.Ayrildi) satir.DefaultCellStyle.ForeColor = Color.Gray;
                else if (c.Durum != CalisanDurum.Aktif) satir.Cells["Durum"].Style.ForeColor = Tema.Turuncu;
            }
            lblSayi.Text = $"{dgvCalisanlar.Rows.Count} çalışan";
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void cmbDepartman_SelectedIndexChanged(object sender, EventArgs e) => Listele();
    private void chkAyrilanlar_CheckedChanged(object sender, EventArgs e) => Listele();

    private Calisan SeciliCalisan() => dgvCalisanlar.CurrentRow?.Tag as Calisan;

    private void btnEkle_Click(object sender, EventArgs e)
    {
        // Filtrede bir departman seçiliyse yeni çalışan o departmana önerilir
        int onerilen = (cmbDepartman.SelectedItem as Departman)?.Id ?? 0;
        using var frm = new FrmCalisanDuzenle(null, _departmanlar, onerilen);
        if (frm.ShowDialog(this) == DialogResult.OK) Listele();
    }

    private void btnDuzenle_Click(object sender, EventArgs e)
    {
        var c = SeciliCalisan();
        if (c == null) { Mesaj.Uyari("Önce listeden bir çalışan seçin."); return; }
        using var frm = new FrmCalisanDuzenle(c, _departmanlar, c.DepartmanId);
        if (frm.ShowDialog(this) == DialogResult.OK) Listele();
    }

    private void dgvCalisanlar_CellDoubleClick(object sender, DataGridViewCellEventArgs e)
    {
        if (e.RowIndex >= 0) btnDuzenle_Click(sender, e);
    }

    private void btnSefYap_Click(object sender, EventArgs e)
    {
        var c = SeciliCalisan();
        if (c == null) { Mesaj.Uyari("Önce listeden bir çalışan seçin."); return; }
        if (!Mesaj.Onayla($"{c.AdSoyad}, {c.DepartmanAd} departmanının şefi yapılacak. " +
                          "Mevcut şef aynı departmanda personel olarak kalır. Emin misiniz?")) return;
        try
        {
            _servis.SefAta(c);
            Mesaj.Bilgi($"{c.AdSoyad} artık {c.DepartmanAd} şefi. Bir sonraki girişinde şef yetkileri açılır.");
            Listele();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
