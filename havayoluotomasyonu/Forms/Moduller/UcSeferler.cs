using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 2: Seferler sekmesi. Tarih aralığındaki seferler: durum ve doluluk.
// Uçuş Operasyonları yeni sefer ekleyebilir.
public partial class UcSeferler : UserControl, IModul
{
    private readonly SeferServisi _servis = new();

    public UcSeferler()
    {
        InitializeComponent();
        Tema.GridAyarla(dgvSeferler);
        dgvSeferler.Columns.Add("SeferNo", "Sefer No");
        dgvSeferler.Columns.Add("Guzergah", "Güzergâh");
        dgvSeferler.Columns.Add("Kalkis", "Kalkış");
        dgvSeferler.Columns.Add("Sure", "Süre");
        dgvSeferler.Columns.Add("Ucak", "Uçak");
        dgvSeferler.Columns.Add("Kapi", "Kapı");
        dgvSeferler.Columns.Add("Doluluk", "Doluluk");
        dgvSeferler.Columns.Add("Fiyat", "Fiyat (Eko / Bus)");
        dgvSeferler.Columns.Add("Durum", "Durum");
        dgvSeferler.Columns["Guzergah"].FillWeight = 170;
        dtpBas.Value = DateTime.Today;
        dtpBit.Value = DateTime.Today.AddDays(1);
        btnSeferEkle.Visible = Oturum.Yetki.SeferEkleyebilir;
        _hazir = true;
    }

    private readonly bool _hazir;   // kurucuda tarih atanırken liste boşuna yüklenmesin

    public void Yenile()
    {
        try
        {
            dgvSeferler.Rows.Clear();
            var liste = _servis.Listele(dtpBas.Value.Date, dtpBit.Value.Date.AddDays(1));
            foreach (var s in liste)
            {
                string durum = SeferDurum.Goster(s.Durum) + (s.GecikmeDakika > 15 && !s.IptalMi ? $"  +{s.GecikmeDakika} dk ({s.RotarKodu})" : "");
                int i = dgvSeferler.Rows.Add(s.SeferNo,
                    $"{s.KalkisSehir} ({s.KalkisKod}) → {s.VarisSehir} ({s.VarisKod})",
                    s.KalkisZamani.ToString("dd.MM HH:mm"), $"{s.SureDakika} dk", s.UcakBilgi, s.Kapi,
                    $"%{s.DolulukOrani * 100:0}  ({s.SatilanBilet}/{s.KoltukSayisi})",
                    s.BusinessKoltuk == 0 ? $"{s.Fiyat:N0} ₺" : $"{s.Fiyat:N0} / {s.BusinessFiyat:N0} ₺",
                    durum);
                var satir = dgvSeferler.Rows[i];
                if (s.GecmisMi) satir.DefaultCellStyle.ForeColor = Color.Gray;
                if (s.IptalMi) satir.Cells["Durum"].Style.ForeColor = Tema.Kirmizi;
                else if (s.GecikmeDakika > 15) satir.Cells["Durum"].Style.ForeColor = Tema.Turuncu;
            }
            lblSayi.Text = $"{liste.Count} sefer";
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void Tarih_ValueChanged(object sender, EventArgs e) { if (_hazir) Yenile(); }

    private void btnSeferEkle_Click(object sender, EventArgs e)
    {
        using var frm = new FrmSeferEkle();
        if (frm.ShowDialog(this) == DialogResult.OK) Yenile();
    }
}
