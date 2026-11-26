using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 3: Uçuşlar sekmesi (Satış). Tarih ve güzergâha göre uçuş arama, "Bilet Al" ile paketli satış.
public partial class UcUcuslar : UserControl, IModul
{
    private readonly BiletServisi _servis = new();
    private bool _hazir;

    private static readonly Havalimani Tumu = new() { Id = 0, Kod = "", Sehir = "Tümü" };

    public UcUcuslar()
    {
        InitializeComponent();
        Tema.GridAyarla(dgvUcuslar);
        dgvUcuslar.Columns.Add("SeferNo", "Sefer No");
        dgvUcuslar.Columns.Add("Nereden", "Nereden");
        dgvUcuslar.Columns.Add("Nereye", "Nereye");
        dgvUcuslar.Columns.Add("Kalkis", "Kalkış");
        dgvUcuslar.Columns.Add("Varis", "Varış");
        dgvUcuslar.Columns.Add("Ucak", "Uçak");
        dgvUcuslar.Columns.Add("Fiyat", "Fiyat (Basic)");
        dgvUcuslar.Columns.Add("BosBusiness", "Boş Business");
        dgvUcuslar.Columns.Add("BosEkonomi", "Boş Ekonomi");
        dgvUcuslar.Columns.Add("Durum", "Durum");
        dgvUcuslar.Columns.Add(new DataGridViewButtonColumn { Name = "BiletAl", HeaderText = "", FlatStyle = FlatStyle.Flat });
        dtpGun.MinDate = DateTime.Today;
        dtpGun.Value = DateTime.Today;
    }

    public void Yenile()
    {
        if (!_hazir)
        {
            try
            {
                var havalimanlari = _servis.Havalimanlari();
                cmbNereden.Items.Add(Tumu);
                cmbNereden.Items.AddRange(havalimanlari.ToArray());
                cmbNereye.Items.Add(Tumu);
                cmbNereye.Items.AddRange(havalimanlari.ToArray());
                cmbNereden.SelectedIndex = cmbNereye.SelectedIndex = 0;
            }
            catch (Exception ex) { Mesaj.Hata(ex); }
            _hazir = true;
        }
        Listele();
    }

    private void Listele()
    {
        if (!_hazir) return;
        try
        {
            int? kalkis = (cmbNereden.SelectedItem as Havalimani)?.Id is int k && k > 0 ? k : null;
            int? varis = (cmbNereye.SelectedItem as Havalimani)?.Id is int v && v > 0 ? v : null;
            dgvUcuslar.Rows.Clear();
            var liste = _servis.SatistakiSeferler(dtpGun.Value, kalkis, varis).Where(s => !s.GecmisMi || s.IptalMi).ToList();
            foreach (var s in liste)
            {
                int i = dgvUcuslar.Rows.Add(s.SeferNo,
                    $"{s.KalkisSehir} ({s.KalkisKod})", $"{s.VarisSehir} ({s.VarisKod})",
                    s.KalkisZamani.ToString("HH:mm"), s.VarisZamani.ToString("HH:mm"), s.ModelAd,
                    $"{s.Fiyat:N0} ₺",
                    s.BusinessKoltuk == 0 ? "-" : $"{s.BosBusiness} / {s.BusinessKoltuk}",
                    $"{s.BosEkonomi} / {s.EkonomiKoltuk}",
                    s.GecikmeDakika > 15 && !s.IptalMi ? $"Rötarlı (+{s.GecikmeDakika} dk)" : SeferDurum.Goster(s.Durum),
                    "Bilet Al");
                var satir = dgvUcuslar.Rows[i];
                satir.Tag = s;
                if (s.BusinessKoltuk > 0 && s.BosBusiness == 0) satir.Cells["BosBusiness"].Style.ForeColor = Tema.Kirmizi;
                if (s.BosEkonomi == 0) satir.Cells["BosEkonomi"].Style.ForeColor = Tema.Kirmizi;

                // Satışa kapalı seferde düğme yerine sebep yazılır
                string kapali = s.IptalMi ? "İPTAL" : s.Dolu ? "DOLU" : s.Durum != SeferDurum.Planlandi ? "KAPANDI" : null;
                if (kapali != null)
                {
                    satir.Cells["BiletAl"] = new DataGridViewTextBoxCell { Value = kapali };
                    satir.Cells["BiletAl"].Style.ForeColor = s.IptalMi ? Tema.Kirmizi : Color.Gray;
                    satir.Cells["BiletAl"].Style.Alignment = DataGridViewContentAlignment.MiddleCenter;
                }
            }
            lblSayi.Text = $"{liste.Count} uçuş";
        }
        catch (Exception ex) { Mesaj.Hata(ex); }
    }

    private void Filtre_Changed(object sender, EventArgs e) => Listele();

    private void dgvUcuslar_CellContentClick(object sender, DataGridViewCellEventArgs e)
    {
        if (e.RowIndex < 0 || dgvUcuslar.Columns[e.ColumnIndex].Name != "BiletAl") return;
        var satir = dgvUcuslar.Rows[e.RowIndex];
        if (satir.Cells[e.ColumnIndex] is not DataGridViewButtonCell || satir.Tag is not Sefer sefer) return;
        using var frm = new FrmBiletAl(sefer);
        frm.ShowDialog(this);
        Listele();
    }

    private void btnYenile_Click(object sender, EventArgs e) => Listele();
}
