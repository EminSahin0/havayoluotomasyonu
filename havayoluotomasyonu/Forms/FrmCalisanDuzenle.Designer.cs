namespace havayoluotomasyonu.Forms;

partial class FrmCalisanDuzenle
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        lblAdSoyad = new Label();
        txtAdSoyad = new TextBox();
        lblDepartman = new Label();
        cmbDepartman = new ComboBox();
        lblUnvan = new Label();
        txtUnvan = new TextBox();
        lblIseGiris = new Label();
        dtpIseGiris = new DateTimePicker();
        lblRozet = new Label();
        lblDurum = new Label();
        cmbDurum = new ComboBox();
        lblSefBilgi = new Label();
        grpHesap = new GroupBox();
        chkHesap = new CheckBox();
        lblKullaniciAdi = new Label();
        txtKullaniciAdi = new TextBox();
        lblSifre = new Label();
        txtSifre = new TextBox();
        lblSifreTekrar = new Label();
        txtSifreTekrar = new TextBox();
        chkHesapAktif = new CheckBox();
        lblSifreBilgi = new Label();
        btnKaydet = new Button();
        btnVazgec = new Button();
        grpHesap.SuspendLayout();
        SuspendLayout();
        //
        // lblAdSoyad
        //
        lblAdSoyad.AutoSize = true;
        lblAdSoyad.Location = new Point(24, 24);
        lblAdSoyad.Name = "lblAdSoyad";
        lblAdSoyad.TabIndex = 0;
        lblAdSoyad.Text = "Ad Soyad";
        //
        // txtAdSoyad
        //
        txtAdSoyad.Location = new Point(140, 20);
        txtAdSoyad.MaxLength = 100;
        txtAdSoyad.Name = "txtAdSoyad";
        txtAdSoyad.Size = new Size(260, 23);
        txtAdSoyad.TabIndex = 1;
        //
        // lblDepartman
        //
        lblDepartman.AutoSize = true;
        lblDepartman.Location = new Point(24, 60);
        lblDepartman.Name = "lblDepartman";
        lblDepartman.TabIndex = 2;
        lblDepartman.Text = "Departman";
        //
        // cmbDepartman
        //
        cmbDepartman.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbDepartman.Location = new Point(140, 56);
        cmbDepartman.Name = "cmbDepartman";
        cmbDepartman.Size = new Size(260, 23);
        cmbDepartman.TabIndex = 3;
        //
        // lblUnvan
        //
        lblUnvan.AutoSize = true;
        lblUnvan.Location = new Point(24, 96);
        lblUnvan.Name = "lblUnvan";
        lblUnvan.TabIndex = 4;
        lblUnvan.Text = "Unvan";
        //
        // txtUnvan
        //
        txtUnvan.Location = new Point(140, 92);
        txtUnvan.MaxLength = 60;
        txtUnvan.Name = "txtUnvan";
        txtUnvan.PlaceholderText = "ör. Satış Temsilcisi";
        txtUnvan.Size = new Size(260, 23);
        txtUnvan.TabIndex = 5;
        //
        // lblIseGiris
        //
        lblIseGiris.AutoSize = true;
        lblIseGiris.Location = new Point(24, 132);
        lblIseGiris.Name = "lblIseGiris";
        lblIseGiris.TabIndex = 6;
        lblIseGiris.Text = "İşe Giriş Tarihi";
        //
        // dtpIseGiris
        //
        dtpIseGiris.Format = DateTimePickerFormat.Short;
        dtpIseGiris.Location = new Point(140, 128);
        dtpIseGiris.Name = "dtpIseGiris";
        dtpIseGiris.Size = new Size(120, 23);
        dtpIseGiris.TabIndex = 7;
        dtpIseGiris.ValueChanged += dtpIseGiris_ValueChanged;
        //
        // lblRozet
        //
        lblRozet.AutoSize = true;
        lblRozet.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        lblRozet.Location = new Point(270, 131);
        lblRozet.Name = "lblRozet";
        lblRozet.TabIndex = 8;
        lblRozet.Text = "● Rozet";
        //
        // lblDurum
        //
        lblDurum.AutoSize = true;
        lblDurum.Location = new Point(24, 168);
        lblDurum.Name = "lblDurum";
        lblDurum.TabIndex = 9;
        lblDurum.Text = "Durum";
        //
        // cmbDurum
        //
        cmbDurum.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbDurum.Location = new Point(140, 164);
        cmbDurum.Name = "cmbDurum";
        cmbDurum.Size = new Size(120, 23);
        cmbDurum.TabIndex = 10;
        //
        // lblSefBilgi
        //
        lblSefBilgi.AutoSize = true;
        lblSefBilgi.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
        lblSefBilgi.ForeColor = Color.FromArgb(11, 37, 69);
        lblSefBilgi.Location = new Point(270, 167);
        lblSefBilgi.Name = "lblSefBilgi";
        lblSefBilgi.TabIndex = 11;
        //
        // grpHesap
        //
        grpHesap.Controls.Add(chkHesap);
        grpHesap.Controls.Add(lblKullaniciAdi);
        grpHesap.Controls.Add(txtKullaniciAdi);
        grpHesap.Controls.Add(lblSifre);
        grpHesap.Controls.Add(txtSifre);
        grpHesap.Controls.Add(lblSifreTekrar);
        grpHesap.Controls.Add(txtSifreTekrar);
        grpHesap.Controls.Add(chkHesapAktif);
        grpHesap.Controls.Add(lblSifreBilgi);
        grpHesap.Location = new Point(24, 204);
        grpHesap.Name = "grpHesap";
        grpHesap.Size = new Size(376, 200);
        grpHesap.TabIndex = 12;
        grpHesap.TabStop = false;
        grpHesap.Text = "Sisteme Giriş Hesabı";
        //
        // chkHesap
        //
        chkHesap.AutoSize = true;
        chkHesap.Location = new Point(12, 24);
        chkHesap.Name = "chkHesap";
        chkHesap.TabIndex = 0;
        chkHesap.Text = "Bu çalışanın giriş hesabı olsun";
        chkHesap.UseVisualStyleBackColor = true;
        chkHesap.CheckedChanged += chkHesap_CheckedChanged;
        //
        // lblKullaniciAdi
        //
        lblKullaniciAdi.AutoSize = true;
        lblKullaniciAdi.Location = new Point(12, 58);
        lblKullaniciAdi.Name = "lblKullaniciAdi";
        lblKullaniciAdi.TabIndex = 1;
        lblKullaniciAdi.Text = "Kullanıcı Adı";
        //
        // txtKullaniciAdi
        //
        txtKullaniciAdi.Location = new Point(116, 54);
        txtKullaniciAdi.MaxLength = 30;
        txtKullaniciAdi.Name = "txtKullaniciAdi";
        txtKullaniciAdi.Size = new Size(244, 23);
        txtKullaniciAdi.TabIndex = 2;
        //
        // lblSifre
        //
        lblSifre.AutoSize = true;
        lblSifre.Location = new Point(12, 92);
        lblSifre.Name = "lblSifre";
        lblSifre.TabIndex = 3;
        lblSifre.Text = "Yeni Şifre";
        //
        // txtSifre
        //
        txtSifre.Location = new Point(116, 88);
        txtSifre.Name = "txtSifre";
        txtSifre.Size = new Size(244, 23);
        txtSifre.TabIndex = 4;
        txtSifre.UseSystemPasswordChar = true;
        //
        // lblSifreTekrar
        //
        lblSifreTekrar.AutoSize = true;
        lblSifreTekrar.Location = new Point(12, 126);
        lblSifreTekrar.Name = "lblSifreTekrar";
        lblSifreTekrar.TabIndex = 5;
        lblSifreTekrar.Text = "Şifre (Tekrar)";
        //
        // txtSifreTekrar
        //
        txtSifreTekrar.Location = new Point(116, 122);
        txtSifreTekrar.Name = "txtSifreTekrar";
        txtSifreTekrar.Size = new Size(244, 23);
        txtSifreTekrar.TabIndex = 6;
        txtSifreTekrar.UseSystemPasswordChar = true;
        //
        // chkHesapAktif
        //
        chkHesapAktif.AutoSize = true;
        chkHesapAktif.Location = new Point(116, 152);
        chkHesapAktif.Name = "chkHesapAktif";
        chkHesapAktif.TabIndex = 7;
        chkHesapAktif.Text = "Hesap aktif (pasif hesap giriş yapamaz)";
        chkHesapAktif.UseVisualStyleBackColor = true;
        //
        // lblSifreBilgi
        //
        lblSifreBilgi.ForeColor = Color.Gray;
        lblSifreBilgi.Location = new Point(12, 176);
        lblSifreBilgi.Name = "lblSifreBilgi";
        lblSifreBilgi.Size = new Size(350, 18);
        lblSifreBilgi.TabIndex = 8;
        //
        // btnKaydet
        //
        btnKaydet.BackColor = Color.FromArgb(230, 126, 34);
        btnKaydet.FlatAppearance.BorderSize = 0;
        btnKaydet.FlatStyle = FlatStyle.Flat;
        btnKaydet.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnKaydet.ForeColor = Color.White;
        btnKaydet.Location = new Point(270, 420);
        btnKaydet.Name = "btnKaydet";
        btnKaydet.Size = new Size(130, 36);
        btnKaydet.TabIndex = 13;
        btnKaydet.Text = "Kaydet";
        btnKaydet.UseVisualStyleBackColor = false;
        btnKaydet.Click += btnKaydet_Click;
        //
        // btnVazgec
        //
        btnVazgec.DialogResult = DialogResult.Cancel;
        btnVazgec.Location = new Point(160, 420);
        btnVazgec.Name = "btnVazgec";
        btnVazgec.Size = new Size(100, 36);
        btnVazgec.TabIndex = 14;
        btnVazgec.Text = "Vazgeç";
        btnVazgec.UseVisualStyleBackColor = true;
        //
        // FrmCalisanDuzenle
        //
        AcceptButton = btnKaydet;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        CancelButton = btnVazgec;
        ClientSize = new Size(426, 476);
        Controls.Add(lblAdSoyad);
        Controls.Add(txtAdSoyad);
        Controls.Add(lblDepartman);
        Controls.Add(cmbDepartman);
        Controls.Add(lblUnvan);
        Controls.Add(txtUnvan);
        Controls.Add(lblIseGiris);
        Controls.Add(dtpIseGiris);
        Controls.Add(lblRozet);
        Controls.Add(lblDurum);
        Controls.Add(cmbDurum);
        Controls.Add(lblSefBilgi);
        Controls.Add(grpHesap);
        Controls.Add(btnKaydet);
        Controls.Add(btnVazgec);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmCalisanDuzenle";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Çalışan";
        Load += FrmCalisanDuzenle_Load;
        grpHesap.ResumeLayout(false);
        grpHesap.PerformLayout();
        ResumeLayout(false);
        PerformLayout();
    }

    private Label lblAdSoyad;
    private TextBox txtAdSoyad;
    private Label lblDepartman;
    private ComboBox cmbDepartman;
    private Label lblUnvan;
    private TextBox txtUnvan;
    private Label lblIseGiris;
    private DateTimePicker dtpIseGiris;
    private Label lblRozet;
    private Label lblDurum;
    private ComboBox cmbDurum;
    private Label lblSefBilgi;
    private GroupBox grpHesap;
    private CheckBox chkHesap;
    private Label lblKullaniciAdi;
    private TextBox txtKullaniciAdi;
    private Label lblSifre;
    private TextBox txtSifre;
    private Label lblSifreTekrar;
    private TextBox txtSifreTekrar;
    private CheckBox chkHesapAktif;
    private Label lblSifreBilgi;
    private Button btnKaydet;
    private Button btnVazgec;
}
