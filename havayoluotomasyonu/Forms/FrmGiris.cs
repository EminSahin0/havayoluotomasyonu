using havayoluotomasyonu.Helpers;
using havayoluotomasyonu.Services;

namespace havayoluotomasyonu.Forms;

// Üye 1: Tek giriş ekranı. Başarılı girişte DialogResult.OK döner,
// Program.cs kullanıcının rolüne göre doğru paneli açar.
public partial class FrmGiris : Form
{
    private readonly GirisServisi _servis = new();

    public FrmGiris()
    {
        InitializeComponent();
    }

    private void btnGiris_Click(object sender, EventArgs e)
    {
        lblHata.Text = "";
        try
        {
            Oturum.AktifKullanici = _servis.GirisYap(txtKullaniciAdi.Text, txtSifre.Text);
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (IsKuraliHatasi ex)
        {
            // Hangi alanın yanlış olduğu kullanıcıya söylenir
            lblHata.Text = ex.Message;
            if (ex.Message.StartsWith("Şifre")) { txtSifre.SelectAll(); txtSifre.Focus(); }
            else { txtKullaniciAdi.SelectAll(); txtKullaniciAdi.Focus(); }
        }
        catch (Exception ex)
        {
            Mesaj.Hata(ex);
        }
    }

    private void pnlUst_Paint(object sender, PaintEventArgs e)
    {
        Tema.LogoCiz(e.Graphics, new Point(70, 30), 1.1f, Color.White);
    }
}
