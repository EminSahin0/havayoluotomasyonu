using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 3: Yolcu işlemleri sekmesi (Satış): PNR filtresi, yolcu bilgisi güncelleme, bilet iptali.
// Yolcu silinmez; bilet iptal edilir.
public partial class UcYolcuIslemleri : UserControl, IModul
{
    private readonly BiletServisi _servis = new();

    public UcYolcuIslemleri()
    {
        InitializeComponent();
        Tema.GridAyarla(dgvBiletler);
        dgvBiletler.Columns.Add("Pnr", "PNR");
        dgvBiletler.Columns.Add("AdSoyad", "Yolcu");
        dgvBiletler.Columns.Add("Tc", "TC");
        dgvBiletler.Columns.Add("Telefon", "Telefon");
        dgvBiletler.Columns.Add("Sefer", "Sefer");
        dgvBiletler.Columns.Add("Kalkis", "Kalkış");
        dgvBiletler.Columns.Add("Paket", "Paket");
        dgvBiletler.Columns.Add("Fiyat", "Fiyat");
        dgvBiletler.Columns.Add("Koltuk", "Koltuk");
        dgvBiletler.Columns.Add("Durum", "Durum");
    }

    public void Yenile()
    {
        try
        {
            dgvBiletler.Rows.Clear();
            foreach (var b in _servis.Listele(txtPnrFiltre.Text))
            {
                int i = dgvBiletler.Rows.Add(b.Pnr, b.AdSoyad, b.Tc, b.Telefon,
                    $"{b.SeferNo} {b.KalkisKod}→{b.VarisKod}", b.KalkisZamani.ToString("dd.MM.yyyy HH:mm"),
                    b.Paket, $"{b.Fiyat:N2} ₺", b.KoltukNo ?? "-",
                    b.AktifMi ? (b.Bindi ? "Uçtu" : b.CheckInYapildi ? "Check-in" : "Aktif") : $"İptal (iade {b.IadeTutari:N2} ₺)");
                dgvBiletler.Rows[i].Tag = b;
                if (b.BusinessMi) dgvBiletler.Rows[i].Cells["Paket"].Style.ForeColor = Tema.Turuncu;
                if (!b.AktifMi) dgvBiletler.Rows[i].DefaultCellStyle.ForeColor = Color.Gray;
            }
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
        SecimiGoster();
    }

    private void txtPnrFiltre_TextChanged(object sender, EventArgs e) => Yenile();

    private BiletDetay SeciliBilet() => dgvBiletler.CurrentRow?.Tag as BiletDetay;

    private void dgvBiletler_SelectionChanged(object sender, EventArgs e) => SecimiGoster();

    private void SecimiGoster()
    {
        var b = SeciliBilet();
        grpYolcuBilgi.Enabled = b != null;
        if (b == null)
        {
            lblSeciliBilet.Text = "Listeden bir bilet seçin.";
            txtYolcuAdSoyad.Text = txtYolcuTelefon.Text = "";
            return;
        }
        var paket = Paket.Getir(b.Paket);
        lblSeciliBilet.Text = $"PNR: {b.Pnr}   TC: {b.Tc}   {b.Paket} ({paket.Aciklama})   Durum: {(b.AktifMi ? "Aktif" : "İptal")}" +
                              (b.KaraListe ? "   ⚠ KARA LİSTE" : "");
        txtYolcuAdSoyad.Text = b.AdSoyad;
        txtYolcuTelefon.Text = b.Telefon;
        btnBiletIptal.Enabled = b.AktifMi && !b.SeferGecmisMi;
    }

    private void btnYolcuGuncelle_Click(object sender, EventArgs e)
    {
        var b = SeciliBilet();
        if (b == null) return;
        if (!Mesaj.Onayla($"{b.AdSoyad} adlı yolcunun bilgileri güncellenecek. Emin misiniz?")) return;
        try
        {
            _servis.YolcuGuncelle(b, txtYolcuAdSoyad.Text, txtYolcuTelefon.Text);
            Mesaj.Bilgi("Yolcu bilgileri güncellendi.");
            Yenile();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void btnBiletIptal_Click(object sender, EventArgs e)
    {
        var b = SeciliBilet();
        if (b == null) return;
        decimal iade = BiletServisi.IadeTutari(b);
        if (!Mesaj.Onayla($"{b.Pnr} numaralı bilet iptal edilecek.\n\n{b.Paket} paketi: {b.Fiyat:N2} ₺ ödendi, " +
                          $"iade {iade:N2} ₺.\n\nBu işlem geri alınamaz. Emin misiniz?")) return;
        try
        {
            iade = _servis.Iptal(b);
            Mesaj.Bilgi($"{b.Pnr} numaralı bilet iptal edildi. Yolcuya {iade:N2} ₺ iade yapılacak.");
            Yenile();
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }
}
