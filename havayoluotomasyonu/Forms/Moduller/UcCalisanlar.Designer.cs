namespace havayoluotomasyonu.Forms;

partial class UcCalisanlar
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        flpUst = new FlowLayoutPanel();
        lblDepartman = new Label();
        cmbDepartman = new ComboBox();
        btnEkle = new Button();
        btnDuzenle = new Button();
        btnSefYap = new Button();
        chkAyrilanlar = new CheckBox();
        lblSayi = new Label();
        dgvCalisanlar = new DataGridView();
        lblBilgi = new Label();
        flpUst.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvCalisanlar).BeginInit();
        SuspendLayout();
        //
        // flpUst
        //
        flpUst.Controls.Add(lblDepartman);
        flpUst.Controls.Add(cmbDepartman);
        flpUst.Controls.Add(btnEkle);
        flpUst.Controls.Add(btnDuzenle);
        flpUst.Controls.Add(btnSefYap);
        flpUst.Controls.Add(chkAyrilanlar);
        flpUst.Controls.Add(lblSayi);
        flpUst.Dock = DockStyle.Top;
        flpUst.Name = "flpUst";
        flpUst.Size = new Size(1100, 48);
        flpUst.TabIndex = 0;
        //
        // lblDepartman
        //
        lblDepartman.Name = "lblDepartman";
        lblDepartman.Size = new Size(84, 40);
        lblDepartman.TabIndex = 0;
        lblDepartman.Text = "Departman:";
        lblDepartman.TextAlign = ContentAlignment.MiddleLeft;
        //
        // cmbDepartman
        //
        cmbDepartman.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbDepartman.Margin = new Padding(3, 8, 16, 3);
        cmbDepartman.Name = "cmbDepartman";
        cmbDepartman.Size = new Size(230, 25);
        cmbDepartman.TabIndex = 1;
        cmbDepartman.SelectedIndexChanged += cmbDepartman_SelectedIndexChanged;
        //
        // btnEkle
        //
        btnEkle.Name = "btnEkle";
        btnEkle.Size = new Size(140, 36);
        btnEkle.TabIndex = 2;
        btnEkle.Text = "+ Çalışan Ekle";
        btnEkle.UseVisualStyleBackColor = true;
        btnEkle.Click += btnEkle_Click;
        //
        // btnDuzenle
        //
        btnDuzenle.Name = "btnDuzenle";
        btnDuzenle.Size = new Size(140, 36);
        btnDuzenle.TabIndex = 3;
        btnDuzenle.Text = "Düzenle / Hesap";
        btnDuzenle.UseVisualStyleBackColor = true;
        btnDuzenle.Click += btnDuzenle_Click;
        //
        // btnSefYap
        //
        btnSefYap.ForeColor = Color.FromArgb(11, 37, 69);
        btnSefYap.Name = "btnSefYap";
        btnSefYap.Size = new Size(140, 36);
        btnSefYap.TabIndex = 4;
        btnSefYap.Text = "★ Şef Yap";
        btnSefYap.UseVisualStyleBackColor = true;
        btnSefYap.Click += btnSefYap_Click;
        //
        // chkAyrilanlar
        //
        chkAyrilanlar.Margin = new Padding(16, 3, 3, 3);
        chkAyrilanlar.Name = "chkAyrilanlar";
        chkAyrilanlar.Size = new Size(170, 36);
        chkAyrilanlar.TabIndex = 5;
        chkAyrilanlar.Text = "Ayrılanları da göster";
        chkAyrilanlar.UseVisualStyleBackColor = true;
        chkAyrilanlar.CheckedChanged += chkAyrilanlar_CheckedChanged;
        //
        // lblSayi
        //
        lblSayi.ForeColor = Color.Gray;
        lblSayi.Name = "lblSayi";
        lblSayi.Size = new Size(110, 40);
        lblSayi.TabIndex = 6;
        lblSayi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dgvCalisanlar
        //
        dgvCalisanlar.Dock = DockStyle.Fill;
        dgvCalisanlar.Name = "dgvCalisanlar";
        dgvCalisanlar.TabIndex = 1;
        dgvCalisanlar.CellDoubleClick += dgvCalisanlar_CellDoubleClick;
        //
        // lblBilgi
        //
        lblBilgi.Dock = DockStyle.Bottom;
        lblBilgi.ForeColor = Color.Gray;
        lblBilgi.Name = "lblBilgi";
        lblBilgi.Size = new Size(1100, 26);
        lblBilgi.TabIndex = 2;
        lblBilgi.Text = "★ departman şefi   •   Rozet işe giriş tarihinden hesaplanır: Altın 3+ yıl, Gümüş 1-3 yıl, Bronz 1 yıldan az   •   Çalışan silinmez, durumu \"Ayrıldı\" yapılır";
        lblBilgi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // UcCalisanlar
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(dgvCalisanlar);
        Controls.Add(lblBilgi);
        Controls.Add(flpUst);
        Name = "UcCalisanlar";
        Size = new Size(1100, 560);
        flpUst.ResumeLayout(false);
        ((System.ComponentModel.ISupportInitialize)dgvCalisanlar).EndInit();
        ResumeLayout(false);
    }

    private FlowLayoutPanel flpUst;
    private Label lblDepartman;
    private ComboBox cmbDepartman;
    private Button btnEkle;
    private Button btnDuzenle;
    private Button btnSefYap;
    private CheckBox chkAyrilanlar;
    private Label lblSayi;
    private DataGridView dgvCalisanlar;
    private Label lblBilgi;
}
