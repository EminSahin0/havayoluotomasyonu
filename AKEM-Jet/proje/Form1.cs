namespace proje
{
    public partial class Form1 : Form
    {
        internal Hesap? AktifHesap { get; private set; }

        public Form1()
        {
            InitializeComponent();
        }

        private void label1_Click(object sender, EventArgs e)
        {

        }

        private void btnGiris_Click(object sender, EventArgs e)
        {
            try
            {
                AktifHesap = Hesap.Dogrula(txtkullaniciadi.Text, txtsifre.Text);
            }
            catch (Npgsql.NpgsqlException hata)
            {
                lblhata.Text = "Veritabanına bağlanılamadı: " + hata.Message;
                return;
            }
            if (AktifHesap is not null)

            {
                DialogResult = DialogResult.OK;
                return;
            }
            lblhata.Text = "Kullanıcı adı veya şifre hatalı.";
            txtsifre.Focus();
            txtsifre.SelectAll();
        }

        private void Form1_Load(object sender, EventArgs e)
        {

        }

        private void baslik_Click(object sender, EventArgs e)
        {

        }

        private void panel_Paint(object sender, PaintEventArgs e)
        {

        }

        private void Form1_Load_1(object sender, EventArgs e)
        {

        }
    }
}
