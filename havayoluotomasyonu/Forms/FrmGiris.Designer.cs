namespace havayoluotomasyonu.Forms;

partial class FrmGiris
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        pnlUst = new Panel();
        lblBaslik = new Label();
        lblKullaniciAdi = new Label();
        txtKullaniciAdi = new TextBox();
        lblSifre = new Label();
        txtSifre = new TextBox();
        btnGiris = new Button();
        lblHata = new Label();
        SuspendLayout();
        //
        // pnlUst
        //
        pnlUst.BackColor = Color.FromArgb(11, 37, 69);
        pnlUst.Dock = DockStyle.Top;
        pnlUst.Location = new Point(0, 0);
        pnlUst.Name = "pnlUst";
        pnlUst.Size = new Size(384, 110);
        pnlUst.TabIndex = 0;
        pnlUst.Paint += pnlUst_Paint;
        //
        // lblBaslik
        //
        lblBaslik.AutoSize = true;
        lblBaslik.Font = new Font("Segoe UI", 12F, FontStyle.Bold);
        lblBaslik.ForeColor = Color.FromArgb(11, 37, 69);
        lblBaslik.Location = new Point(40, 125);
        lblBaslik.Name = "lblBaslik";
        lblBaslik.Size = new Size(124, 21);
        lblBaslik.TabIndex = 1;
        lblBaslik.Text = "Personel Girişi";
        //
        // lblKullaniciAdi
        //
        lblKullaniciAdi.AutoSize = true;
        lblKullaniciAdi.Location = new Point(40, 162);
        lblKullaniciAdi.Name = "lblKullaniciAdi";
        lblKullaniciAdi.Size = new Size(75, 15);
        lblKullaniciAdi.TabIndex = 2;
        lblKullaniciAdi.Text = "Kullanıcı Adı";
        //
        // txtKullaniciAdi
        //
        txtKullaniciAdi.Font = new Font("Segoe UI", 11F);
        txtKullaniciAdi.Location = new Point(40, 182);
        txtKullaniciAdi.MaxLength = 30;
        txtKullaniciAdi.Name = "txtKullaniciAdi";
        txtKullaniciAdi.Size = new Size(304, 27);
        txtKullaniciAdi.TabIndex = 3;
        //
        // lblSifre
        //
        lblSifre.AutoSize = true;
        lblSifre.Location = new Point(40, 222);
        lblSifre.Name = "lblSifre";
        lblSifre.Size = new Size(30, 15);
        lblSifre.TabIndex = 4;
        lblSifre.Text = "Şifre";
        //
        // txtSifre
        //
        txtSifre.Font = new Font("Segoe UI", 11F);
        txtSifre.Location = new Point(40, 242);
        txtSifre.Name = "txtSifre";
        txtSifre.Size = new Size(304, 27);
        txtSifre.TabIndex = 5;
        txtSifre.UseSystemPasswordChar = true;
        //
        // btnGiris
        //
        btnGiris.BackColor = Color.FromArgb(230, 126, 34);
        btnGiris.Cursor = Cursors.Hand;
        btnGiris.FlatAppearance.BorderSize = 0;
        btnGiris.FlatStyle = FlatStyle.Flat;
        btnGiris.Font = new Font("Segoe UI", 11F, FontStyle.Bold);
        btnGiris.ForeColor = Color.White;
        btnGiris.Location = new Point(40, 292);
        btnGiris.Name = "btnGiris";
        btnGiris.Size = new Size(304, 40);
        btnGiris.TabIndex = 6;
        btnGiris.Text = "Giriş Yap";
        btnGiris.UseVisualStyleBackColor = false;
        btnGiris.Click += btnGiris_Click;
        //
        // lblHata
        //
        lblHata.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        lblHata.ForeColor = Color.FromArgb(192, 57, 43);
        lblHata.Location = new Point(40, 342);
        lblHata.Name = "lblHata";
        lblHata.Size = new Size(304, 40);
        lblHata.TabIndex = 7;
        lblHata.TextAlign = ContentAlignment.TopCenter;
        //
        // FrmGiris
        //
        AcceptButton = btnGiris;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        BackColor = Color.White;
        ClientSize = new Size(384, 391);
        Controls.Add(lblHata);
        Controls.Add(btnGiris);
        Controls.Add(txtSifre);
        Controls.Add(lblSifre);
        Controls.Add(txtKullaniciAdi);
        Controls.Add(lblKullaniciAdi);
        Controls.Add(lblBaslik);
        Controls.Add(pnlUst);
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        Name = "FrmGiris";
        StartPosition = FormStartPosition.CenterScreen;
        Text = "AKEM Jet - Giriş";
        ResumeLayout(false);
        PerformLayout();
    }

    private Panel pnlUst;
    private Label lblBaslik;
    private Label lblKullaniciAdi;
    private TextBox txtKullaniciAdi;
    private Label lblSifre;
    private TextBox txtSifre;
    private Button btnGiris;
    private Label lblHata;
}
