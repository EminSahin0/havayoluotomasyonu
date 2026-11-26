using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 2: Filo sekmesi. Üstte uçak modelleri, altta uçaklar.
//  - Uçuş Operasyonları ve Genel Müdür: marka, model ve uçak ekler/düzenler.
//  - Bakım şefi: sadece uçağın durumunu değiştirir (Aktif / Bakımda / Hizmet dışı).
public partial class UcFilo : UserControl, IModul
{
    private readonly FiloServisi _servis = new();

    public UcFilo()
    {
        InitializeComponent();

        Tema.GridAyarla(dgvModeller);
        dgvModeller.Columns.Add("Marka", "Marka");
        dgvModeller.Columns.Add("Model", "Model");
        dgvModeller.Columns.Add("Business", "Business");
        dgvModeller.Columns.Add("Ekonomi", "Ekonomi");
        dgvModeller.Columns.Add("Toplam", "Toplam Koltuk");
        dgvModeller.Columns.Add("Menzil", "Menzil");
        dgvModeller.Columns.Add("MinKabin", "Min. Kabin Memuru");
        dgvModeller.Columns.Add("UcakSayisi", "Uçak Sayısı");

        Tema.GridAyarla(dgvUcaklar);
        dgvUcaklar.Columns.Add("KuyrukNo", "Kuyruk No");
        dgvUcaklar.Columns.Add("Model", "Model");
        dgvUcaklar.Columns.Add("Koltuk", "Koltuk (Bus + Eko)");
        dgvUcaklar.Columns.Add("UretimYili", "Üretim Yılı");
        dgvUcaklar.Columns.Add("UcusSaati", "Uçuş Saati");
        dgvUcaklar.Columns.Add("SonBakim", "Son Bakım");
        dgvUcaklar.Columns.Add("Durum", "Durum");

        cmbDurum.Items.AddRange(UcakDurum.Hepsi.Select(UcakDurum.Goster).ToArray());
        cmbDurum.SelectedIndex = 0;

        // Bakım şefi sadece durum değiştirir; ekleme/düzenleme düğmeleri gizlenir
        bool duzenler = Oturum.Yetki.FiloDuzenleyebilir;
        btnMarkaEkle.Visible = btnModelEkle.Visible = btnUcakEkle.Visible = btnUcakDuzenle.Visible = duzenler;
    }

    public void Yenile()
    {
        try
        {
            dgvModeller.Rows.Clear();
            foreach (var m in _servis.Modeller())
            {
                int i = dgvModeller.Rows.Add(m.MarkaAd, m.Ad, m.BusinessKoltuk, m.EkonomiKoltuk, m.ToplamKoltuk,
                    $"{m.MenzilKm:N0} km", m.MinKabinMemuru, m.UcakSayisi);
                dgvModeller.Rows[i].Tag = m;
            }

            dgvUcaklar.Rows.Clear();
            foreach (var u in _servis.Ucaklar())
            {
                int i = dgvUcaklar.Rows.Add(u.KuyrukNo, u.ModelAd, $"{u.KoltukSayisi}  ({u.BusinessKoltuk} + {u.EkonomiKoltuk})",
                    u.UretimYili, $"{u.ToplamUcusSaati:N0} sa", u.SonBakimTarihi?.ToString("dd.MM.yyyy") ?? "-",
                    UcakDurum.Goster(u.Durum));
                var satir = dgvUcaklar.Rows[i];
                satir.Tag = u;
                satir.Cells["Durum"].Style.ForeColor = u.Durum switch
                {
                    UcakDurum.Aktif => Tema.Yesil,
                    UcakDurum.Bakimda => Tema.Turuncu,
                    _ => Tema.Kirmizi
                };
                satir.Cells["Durum"].Style.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold);
            }
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private Ucak SeciliUcak() => dgvUcaklar.CurrentRow?.Tag as Ucak;

    private void btnMarkaEkle_Click(object sender, EventArgs e)
    {
        using var frm = new FrmMarkaEkle();
        if (frm.ShowDialog(this) == DialogResult.OK) Yenile();
    }

    private void btnModelEkle_Click(object sender, EventArgs e)
    {
        using var frm = new FrmModelEkle();
        if (frm.ShowDialog(this) == DialogResult.OK) Yenile();
    }

    private void btnUcakEkle_Click(object sender, EventArgs e)
    {
        using var frm = new FrmUcakDuzenle(null);
        if (frm.ShowDialog(this) == DialogResult.OK) Yenile();
    }

    private void btnUcakDuzenle_Click(object sender, EventArgs e)
    {
        var u = SeciliUcak();
        if (u == null) { Mesaj.Uyari("Önce listeden bir uçak seçin."); return; }
        using var frm = new FrmUcakDuzenle(u);
        if (frm.ShowDialog(this) == DialogResult.OK) Yenile();
    }

    private void dgvUcaklar_CellDoubleClick(object sender, DataGridViewCellEventArgs e)
    {
        if (e.RowIndex >= 0 && btnUcakDuzenle.Visible) btnUcakDuzenle_Click(sender, e);
    }

    // Seçili uçağın durumunu açılır listeye yansıt (değiştirmeden önce mevcut durumu görelim)
    private void dgvUcaklar_SelectionChanged(object sender, EventArgs e)
    {
        if (SeciliUcak() is Ucak u)
            cmbDurum.SelectedIndex = Array.IndexOf(UcakDurum.Hepsi, u.Durum);
    }

    private void btnDurumDegistir_Click(object sender, EventArgs e)
    {
        var u = SeciliUcak();
        if (u == null) { Mesaj.Uyari("Önce listeden bir uçak seçin."); return; }
        string yeni = UcakDurum.Hepsi[cmbDurum.SelectedIndex];

        string soru = $"{u.KuyrukNo} durumu '{UcakDurum.Goster(yeni)}' yapılacak. Emin misiniz?";
        try
        {
            // Uçuşa uygun olmayan duruma alınıyorsa ileri tarihli seferleri hatırlat
            int gelecek = yeni == UcakDurum.Aktif ? 0 : _servis.GelecekSeferSayisi(u);
            if (gelecek > 0)
                soru = $"{u.KuyrukNo} uçağının {gelecek} adet ileri tarihli seferi var. " +
                       $"Bu seferler için Uçuş Operasyonları'nın uçak değiştirmesi gerekecek.\n\n" + soru;
            if (!Mesaj.Onayla(soru)) return;

            _servis.DurumDegistir(u, yeni);
            Yenile();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
