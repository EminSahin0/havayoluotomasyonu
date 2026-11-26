using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Models;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 4: Check-in sekmesi (Havalimanı): PNR ile bilet bulunur, koltuk seçilir, biniş kartı basılır.
// Koltuk haritası sınıfa göre çizilir: yolcu sadece kendi sınıfının sıralarından koltuk seçebilir.
public partial class UcCheckIn : UserControl, IModul
{
    private readonly CheckInServisi _servis = new();
    private BiletDetay _bilet;          // bulunan bilet
    private string _seciliKoltuk;       // koltuk haritasında seçilen koltuk

    private static readonly Color BusinessRengi = Color.FromArgb(253, 235, 200);
    private static readonly Color KapaliRengi = Color.FromArgb(226, 230, 235);
    private static readonly Color DoluRengi = Color.FromArgb(231, 76, 60);

    public UcCheckIn()
    {
        InitializeComponent();
        cmbBagaj.Items.AddRange(new object[] { "8 kg", "Yok" });
        cmbBagaj.SelectedIndex = 0;
        Temizle();
    }

    // Check-in ekranı kullanıcı girdisiyle çalışır; sekmeye dönünce yarım işlem silinmez.
    public void Yenile() { }

    private void Temizle()
    {
        _bilet = null;
        _seciliKoltuk = null;
        lblCheckInBilgi.Text = "PNR girip \"Bul\" düğmesine basın.";
        lblSeciliKoltuk.Text = "Seçilen koltuk: -";
        btnBiletYazdir.Enabled = false;
        cmbBagaj.Enabled = nudBagajKg.Enabled = false;
        nudBagajKg.Value = 0;
        lblBagajUcret.Text = "";
        pnlKoltuklar.Controls.Clear();
    }

    // Bagaj hakkı paketten gelir; aşan her kg için fazla bagaj ücreti
    private void nudBagajKg_ValueChanged(object sender, EventArgs e)
    {
        if (_bilet == null) return;
        decimal ucret = CheckInServisi.FazlaBagajUcreti(_bilet, nudBagajKg.Value);
        lblBagajUcret.ForeColor = ucret > 0 ? Tema.Kirmizi : Tema.Yesil;
        lblBagajUcret.Text = ucret > 0
            ? $"Hak {_bilet.BagajHakki} kg • Fazla: {ucret:N0} ₺"
            : $"Hak {_bilet.BagajHakki} kg • Ücret yok";
    }

    private void btnPnrBul_Click(object sender, EventArgs e)
    {
        Temizle();
        try
        {
            _bilet = _servis.BiletBul(txtCheckInPnr.Text);
        }
        catch (Exception ex) { Mesaj.Hata(ex); return; }

        var b = _bilet;
        lblCheckInBilgi.Text =
            $"Yolcu: {b.AdSoyad}\nTC: {b.Tc}\nTelefon: {b.Telefon}\n\n" +
            $"Sefer: {b.SeferNo}\n{b.KalkisSehir} ({b.KalkisKod}) → {b.VarisSehir} ({b.VarisKod})\n" +
            $"Kalkış: {b.KalkisZamani:dd.MM.yyyy HH:mm}   Kapı: {b.Kapi}\n" +
            $"Sınıf: {b.Sinif.ToUpperInvariant()}   Paket: {b.Paket}\n" +   // Invariant: "Business" → BUSINESS (Türkçe kuralda BUSİNESS olurdu)
            $"Bagaj hakkı: {(b.BagajHakki == 0 ? "sadece kabin bagajı" : b.BagajHakki + " kg")}\n\n" +
            (b.CheckInYapildi ? $"Check-in yapılmış. Koltuk: {b.KoltukNo}\nİsterseniz koltuğu değiştirebilirsiniz."
                              : "Yolcu bilgilerini kontrol edip koltuk seçin.");
        cmbBagaj.Enabled = nudBagajKg.Enabled = true;
        nudBagajKg.Value = b.BagajKg ?? 0;
        nudBagajKg_ValueChanged(null, EventArgs.Empty);
        cmbBagaj.SelectedItem = b.KabinBagaji;
        if (cmbBagaj.SelectedIndex < 0) cmbBagaj.SelectedIndex = 0;
        _seciliKoltuk = b.KoltukNo;
        KoltukHaritasiCiz();
    }

    // Koltuk haritası: her sırada A B C | koridor | D E F. Business sıraları önde.
    private void KoltukHaritasiCiz()
    {
        pnlKoltuklar.SuspendLayout();
        pnlKoltuklar.Controls.Clear();
        HashSet<string> dolu;
        try { dolu = _servis.DoluKoltuklar(_bilet); }
        catch (Exception ex) { Mesaj.Hata(ex); return; }

        int siraSayisi = _bilet.KoltukSayisi / CheckInServisi.SiraBasinaKoltuk;
        int businessSira = CheckInServisi.BusinessSiraSayisi(_bilet);
        const int g = 38, y = 32, bosluk = 4, solBosluk = 36, koridor = 26, sinifAraligi = 22;

        // Üstte harfler
        for (int h = 0; h < CheckInServisi.Harfler.Length; h++)
        {
            int x = solBosluk + h * (g + bosluk) + (h >= 3 ? koridor : 0);
            pnlKoltuklar.Controls.Add(new Label
            {
                Text = CheckInServisi.Harfler[h].ToString(), Location = new Point(x, 4), Size = new Size(g, 18),
                TextAlign = ContentAlignment.MiddleCenter, Font = new Font("Segoe UI", 9f, FontStyle.Bold)
            });
        }

        for (int sira = 1; sira <= siraSayisi; sira++)
        {
            bool businessSirasi = sira <= businessSira;
            int top = 26 + (sira - 1) * (y + bosluk) + (businessSirasi || businessSira == 0 ? 0 : sinifAraligi);

            // Business ile ekonomi arasına başlık
            if (businessSira > 0 && sira == businessSira + 1)
                pnlKoltuklar.Controls.Add(new Label
                {
                    Text = "— EKONOMİ —", Location = new Point(solBosluk, top - sinifAraligi + 2),
                    Size = new Size(6 * (g + bosluk) + koridor, 18), TextAlign = ContentAlignment.MiddleCenter,
                    ForeColor = Color.Gray, Font = new Font("Segoe UI", 8f, FontStyle.Bold)
                });

            pnlKoltuklar.Controls.Add(new Label
            {
                Text = sira.ToString(), Location = new Point(4, top), Size = new Size(28, y),
                TextAlign = ContentAlignment.MiddleRight, ForeColor = Color.Gray
            });

            for (int h = 0; h < CheckInServisi.Harfler.Length; h++)
            {
                string no = sira.ToString() + CheckInServisi.Harfler[h];
                bool doluMu = dolu.Contains(no);
                bool sinifUygun = CheckInServisi.KoltukSinifaUygun(_bilet, no);
                var btn = new Button
                {
                    Text = no,
                    Tag = no,
                    Location = new Point(solBosluk + h * (g + bosluk) + (h >= 3 ? koridor : 0), top),
                    Size = new Size(g, y),
                    FlatStyle = FlatStyle.Flat,
                    Font = new Font("Segoe UI", 7.5f),
                    Enabled = !doluMu && sinifUygun,   // dolu veya başka sınıfın koltuğu seçilemez
                    Cursor = Cursors.Hand
                };
                btn.FlatAppearance.BorderColor = Color.FromArgb(180, 190, 200);
                KoltukBoya(btn, doluMu, sinifUygun, businessSirasi);
                btn.Click += Koltuk_Click;
                pnlKoltuklar.Controls.Add(btn);
            }
        }
        pnlKoltuklar.ResumeLayout();
        KoltukSecimiGuncelle();
    }

    private void KoltukBoya(Button btn, bool doluMu, bool sinifUygun, bool businessSirasi)
    {
        bool secili = (string)btn.Tag == _seciliKoltuk;
        btn.BackColor = doluMu ? DoluRengi
                      : !sinifUygun ? KapaliRengi
                      : secili ? Tema.Yesil
                      : businessSirasi ? BusinessRengi
                      : Color.White;
        btn.ForeColor = doluMu || secili ? Color.White : !sinifUygun ? Color.DarkGray : Tema.Lacivert;
    }

    private void Koltuk_Click(object sender, EventArgs e)
    {
        _seciliKoltuk = (string)((Button)sender).Tag;
        foreach (Control c in pnlKoltuklar.Controls)
        {
            if (c is not Button b || !b.Enabled) continue;
            string no = (string)b.Tag;
            KoltukBoya(b, false, true, CheckInServisi.BusinessSirasiMi(_bilet, CheckInServisi.SiraNo(no)));
        }
        KoltukSecimiGuncelle();
    }

    private void KoltukSecimiGuncelle()
    {
        lblSeciliKoltuk.Text = "Seçilen koltuk: " + (_seciliKoltuk ?? "-");
        btnBiletYazdir.Enabled = _bilet != null && _seciliKoltuk != null;
    }

    private void btnBiletYazdir_Click(object sender, EventArgs e)
    {
        if (_bilet == null || _seciliKoltuk == null) return;
        decimal ucret = CheckInServisi.FazlaBagajUcreti(_bilet, nudBagajKg.Value);
        if (!Mesaj.Onayla($"{_bilet.AdSoyad} için {_seciliKoltuk} koltuğu ile check-in yapılacak." +
                          (nudBagajKg.Value > 0 ? $"\nBagaj: {nudBagajKg.Value} kg" : "") +
                          (ucret > 0 ? $"\nFazla bagaj ücreti: {ucret:N2} ₺ (yolcudan tahsil edilecek)" : "") +
                          "\n\nEmin misiniz?"))
            return;
        try
        {
            _servis.CheckInYap(_bilet, _seciliKoltuk, cmbBagaj.SelectedItem?.ToString() ?? "8 kg", nudBagajKg.Value);
        }
        catch (Exception ex)
        {
            Mesaj.Hata(ex);
            KoltukHaritasiCiz();   // koltuk başkası tarafından alındıysa haritayı tazele
            return;
        }

        using (var frm = new FrmBinisKarti(_bilet))
            frm.ShowDialog(this);
        txtCheckInPnr.Clear();
        Temizle();
    }
}
