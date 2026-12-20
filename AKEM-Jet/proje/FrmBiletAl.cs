using System.Net.Mail;

namespace proje;

public partial class FrmBiletAl : Form
{
    private readonly TextBox kimlik = new() { MaxLength = 11 };
    private readonly TextBox telefon = new() { MaxLength = 24 };
    private readonly TextBox eposta = new() { MaxLength = 254 };
    private readonly ComboBox paket = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly Label bagaj = new() { AutoSize = true };
    internal string YolcuAdi => txtAdSoyad.Text.Trim();
    internal string KimlikNo => kimlik.Text.Trim();
    internal string Telefon => telefon.Text.Trim();
    internal string Eposta => eposta.Text.Trim();
    internal string Paket => paket.Text;

    public FrmBiletAl()
    {
        InitializeComponent();
        ClientSize = new Size(380, 432);
        txtAdSoyad.Width = 332;
        txtAdSoyad.TabIndex = 0;
        AlaniEkle("T.C. kimlik numarası", kimlik, 87, 1);
        AlaniEkle("Telefon", telefon, 151, 2);
        AlaniEkle("E-posta (isteğe bağlı)", eposta, 215, 3);
        AlaniEkle("Bilet paketi", paket, 279, 4);
        paket.Items.AddRange(["Basic", "Eco", "Flex", "Business"]);
        bagaj.Location = new Point(24, 334);
        bagaj.ForeColor = EkranStili.Lacivert;
        Controls.Add(bagaj);
        paket.SelectedIndexChanged += (_, _) => bagaj.Text = paket.Text switch
        {
            "Eco" => "Teslim edilen bagaj: 20 kg",
            "Flex" => "Teslim edilen bagaj: 25 kg",
            "Business" => "Teslim edilen bagaj: 30 kg",
            _ => "Sadece kabin bagajı"
        };
        paket.SelectedIndex = 0;

        btnBiletKes.Location = new Point(221, 370);
        btnVazgec.Location = new Point(24, 370);
        btnBiletKes.TabIndex = 5;
        btnVazgec.TabIndex = 6;
        EkranStili.Dugme(btnBiletKes);
        EkranStili.Dugme(btnVazgec, anaIslem: false);
    }

    private void AlaniEkle(string baslik, Control kontrol, int y, int sira)
    {
        Controls.Add(new Label
        {
            Text = baslik, AutoSize = true, ForeColor = EkranStili.Lacivert,
            Location = new Point(24, y)
        });
        kontrol.Location = new Point(24, y + 22);
        kontrol.Width = 332;
        kontrol.TabIndex = sira;
        kontrol.AccessibleName = baslik;
        Controls.Add(kontrol);
    }

    private void lblAdSoyad_Click(object sender, EventArgs e) { }
    private void btnVazgec_Click(object sender, EventArgs e) { }

    private void btnBiletKes_Click(object sender, EventArgs e)
    {
        if (YolcuAdi.Length == 0)
        {
            Uyar("Ad soyad girin.", txtAdSoyad);
            return;
        }

        if (KimlikNo.Length != 11 || KimlikNo[0] == '0' || !KimlikNo.All(char.IsAsciiDigit))
        {
            Uyar("T.C. kimlik numarası 11 rakamdan oluşmalı ve 0 ile başlamamalı.", kimlik);
            return;
        }

        if (EkEkranlar.KaraListe.Contains(KimlikNo))
        {
            Uyar("Bu yolcu için bilet kesilemez.", kimlik);
            return;
        }

        string rakamlar = new(Telefon.Where(char.IsAsciiDigit).ToArray());
        if (rakamlar.Length is < 10 or > 15 || Telefon.Any(x => !char.IsAsciiDigit(x) && !"+()- ".Contains(x)))
        {
            Uyar("Telefon numarasını kontrol edin.", telefon);
            return;
        }

        if (Eposta.Length > 0 && (!MailAddress.TryCreate(Eposta, out var adres) ||
            !string.Equals(adres.Address, Eposta, StringComparison.OrdinalIgnoreCase)))
        {
            Uyar("Geçerli bir e-posta adresi girin.", eposta);
            return;
        }

        DialogResult = DialogResult.OK;
    }

    private void Uyar(string mesaj, Control kontrol)
    {
        MessageBox.Show(this, mesaj, "Bilet bilgileri", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        kontrol.Focus();
    }
}
