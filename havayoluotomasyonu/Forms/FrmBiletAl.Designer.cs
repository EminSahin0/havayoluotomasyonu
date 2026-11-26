namespace havayoluotomasyonu.Forms;

partial class FrmBiletAl
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        lblSeferBilgi = new Label();
        grpPaket = new GroupBox();
        rdoBasic = new RadioButton();
        rdoEco = new RadioButton();
        rdoFlex = new RadioButton();
        rdoBusiness = new RadioButton();
        lblTc = new Label();
        txtTc = new TextBox();
        lblTcDurum = new Label();
        lblAdSoyad = new Label();
        txtAdSoyad = new TextBox();
        lblTelefon = new Label();
        txtTelefon = new TextBox();
        btnBiletKes = new Button();
        btnVazgec = new Button();
        grpPaket.SuspendLayout();
        SuspendLayout();
        //
        // lblSeferBilgi
        //
        lblSeferBilgi.BackColor = Color.FromArgb(11, 37, 69);
        lblSeferBilgi.Dock = DockStyle.Top;
        lblSeferBilgi.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
        lblSeferBilgi.ForeColor = Color.White;
        lblSeferBilgi.Name = "lblSeferBilgi";
        lblSeferBilgi.Padding = new Padding(16, 8, 8, 8);
        lblSeferBilgi.Size = new Size(594, 64);
        lblSeferBilgi.TabIndex = 0;
        lblSeferBilgi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // grpPaket
        //
        grpPaket.Controls.Add(rdoBasic);
        grpPaket.Controls.Add(rdoEco);
        grpPaket.Controls.Add(rdoFlex);
        grpPaket.Controls.Add(rdoBusiness);
        grpPaket.Location = new Point(16, 74);
        grpPaket.Name = "grpPaket";
        grpPaket.Size = new Size(562, 138);
        grpPaket.TabIndex = 1;
        grpPaket.TabStop = false;
        grpPaket.Text = "Paket";
        //
        // rdoBasic
        //
        rdoBasic.Font = new Font("Consolas", 9.5F);
        rdoBasic.Location = new Point(12, 22);
        rdoBasic.Name = "rdoBasic";
        rdoBasic.Size = new Size(540, 26);
        rdoBasic.TabIndex = 0;
        rdoBasic.UseVisualStyleBackColor = true;
        //
        // rdoEco
        //
        rdoEco.Font = new Font("Consolas", 9.5F);
        rdoEco.Location = new Point(12, 50);
        rdoEco.Name = "rdoEco";
        rdoEco.Size = new Size(540, 26);
        rdoEco.TabIndex = 1;
        rdoEco.UseVisualStyleBackColor = true;
        //
        // rdoFlex
        //
        rdoFlex.Font = new Font("Consolas", 9.5F);
        rdoFlex.Location = new Point(12, 78);
        rdoFlex.Name = "rdoFlex";
        rdoFlex.Size = new Size(540, 26);
        rdoFlex.TabIndex = 2;
        rdoFlex.UseVisualStyleBackColor = true;
        //
        // rdoBusiness
        //
        rdoBusiness.Font = new Font("Consolas", 9.5F);
        rdoBusiness.Location = new Point(12, 106);
        rdoBusiness.Name = "rdoBusiness";
        rdoBusiness.Size = new Size(540, 26);
        rdoBusiness.TabIndex = 3;
        rdoBusiness.UseVisualStyleBackColor = true;
        //
        // lblTc
        //
        lblTc.AutoSize = true;
        lblTc.Location = new Point(24, 232);
        lblTc.Name = "lblTc";
        lblTc.TabIndex = 2;
        lblTc.Text = "TC Kimlik No";
        //
        // txtTc
        //
        txtTc.Font = new Font("Segoe UI", 11F);
        txtTc.Location = new Point(130, 228);
        txtTc.MaxLength = 11;
        txtTc.Name = "txtTc";
        txtTc.Size = new Size(310, 27);
        txtTc.TabIndex = 3;
        txtTc.TextChanged += txtTc_TextChanged;
        txtTc.KeyPress += SadeceRakam_KeyPress;
        //
        // lblTcDurum
        //
        lblTcDurum.Location = new Point(130, 258);
        lblTcDurum.Name = "lblTcDurum";
        lblTcDurum.Size = new Size(440, 20);
        lblTcDurum.TabIndex = 4;
        //
        // lblAdSoyad
        //
        lblAdSoyad.AutoSize = true;
        lblAdSoyad.Location = new Point(24, 290);
        lblAdSoyad.Name = "lblAdSoyad";
        lblAdSoyad.TabIndex = 5;
        lblAdSoyad.Text = "Ad Soyad";
        //
        // txtAdSoyad
        //
        txtAdSoyad.Font = new Font("Segoe UI", 11F);
        txtAdSoyad.Location = new Point(130, 286);
        txtAdSoyad.MaxLength = 100;
        txtAdSoyad.Name = "txtAdSoyad";
        txtAdSoyad.Size = new Size(310, 27);
        txtAdSoyad.TabIndex = 6;
        //
        // lblTelefon
        //
        lblTelefon.AutoSize = true;
        lblTelefon.Location = new Point(24, 330);
        lblTelefon.Name = "lblTelefon";
        lblTelefon.TabIndex = 7;
        lblTelefon.Text = "Telefon";
        //
        // txtTelefon
        //
        txtTelefon.Font = new Font("Segoe UI", 11F);
        txtTelefon.Location = new Point(130, 326);
        txtTelefon.MaxLength = 15;
        txtTelefon.Name = "txtTelefon";
        txtTelefon.PlaceholderText = "05321234567";
        txtTelefon.Size = new Size(310, 27);
        txtTelefon.TabIndex = 8;
        txtTelefon.KeyPress += SadeceRakam_KeyPress;
        //
        // btnBiletKes
        //
        btnBiletKes.BackColor = Color.FromArgb(230, 126, 34);
        btnBiletKes.FlatAppearance.BorderSize = 0;
        btnBiletKes.FlatStyle = FlatStyle.Flat;
        btnBiletKes.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
        btnBiletKes.ForeColor = Color.White;
        btnBiletKes.Location = new Point(428, 376);
        btnBiletKes.Name = "btnBiletKes";
        btnBiletKes.Size = new Size(150, 38);
        btnBiletKes.TabIndex = 9;
        btnBiletKes.Text = "Bileti Kes";
        btnBiletKes.UseVisualStyleBackColor = false;
        btnBiletKes.Click += btnBiletKes_Click;
        //
        // btnVazgec
        //
        btnVazgec.DialogResult = DialogResult.Cancel;
        btnVazgec.Location = new Point(318, 376);
        btnVazgec.Name = "btnVazgec";
        btnVazgec.Size = new Size(100, 38);
        btnVazgec.TabIndex = 10;
        btnVazgec.Text = "Vazgeç";
        btnVazgec.UseVisualStyleBackColor = true;
        //
        // FrmBiletAl
        //
        AcceptButton = btnBiletKes;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        CancelButton = btnVazgec;
        ClientSize = new Size(594, 432);
        Controls.Add(grpPaket);
        Controls.Add(lblTc);
        Controls.Add(txtTc);
        Controls.Add(lblTcDurum);
        Controls.Add(lblAdSoyad);
        Controls.Add(txtAdSoyad);
        Controls.Add(lblTelefon);
        Controls.Add(txtTelefon);
        Controls.Add(btnBiletKes);
        Controls.Add(btnVazgec);
        Controls.Add(lblSeferBilgi);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmBiletAl";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Bilet Al";
        Load += FrmBiletAl_Load;
        grpPaket.ResumeLayout(false);
        ResumeLayout(false);
        PerformLayout();
    }

    private Label lblSeferBilgi;
    private GroupBox grpPaket;
    private RadioButton rdoBasic;
    private RadioButton rdoEco;
    private RadioButton rdoFlex;
    private RadioButton rdoBusiness;
    private Label lblTc;
    private TextBox txtTc;
    private Label lblTcDurum;
    private Label lblAdSoyad;
    private TextBox txtAdSoyad;
    private Label lblTelefon;
    private TextBox txtTelefon;
    private Button btnBiletKes;
    private Button btnVazgec;
}
