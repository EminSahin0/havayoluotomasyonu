namespace havayoluotomasyonu.Forms;

partial class UcYolcuIslemleri
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        flpPnrFiltre = new FlowLayoutPanel();
        lblPnrFiltre = new Label();
        txtPnrFiltre = new TextBox();
        dgvBiletler = new DataGridView();
        grpYolcuBilgi = new GroupBox();
        lblSeciliBilet = new Label();
        lblYolcuAdSoyad = new Label();
        txtYolcuAdSoyad = new TextBox();
        lblYolcuTelefon = new Label();
        txtYolcuTelefon = new TextBox();
        btnYolcuGuncelle = new Button();
        btnBiletIptal = new Button();
        flpPnrFiltre.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvBiletler).BeginInit();
        grpYolcuBilgi.SuspendLayout();
        SuspendLayout();
        //
        // flpPnrFiltre
        //
        flpPnrFiltre.Controls.Add(lblPnrFiltre);
        flpPnrFiltre.Controls.Add(txtPnrFiltre);
        flpPnrFiltre.Dock = DockStyle.Top;
        flpPnrFiltre.Name = "flpPnrFiltre";
        flpPnrFiltre.Size = new Size(1100, 44);
        flpPnrFiltre.TabIndex = 0;
        //
        // lblPnrFiltre
        //
        lblPnrFiltre.Name = "lblPnrFiltre";
        lblPnrFiltre.Size = new Size(120, 36);
        lblPnrFiltre.TabIndex = 0;
        lblPnrFiltre.Text = "PNR / TC:";
        lblPnrFiltre.TextAlign = ContentAlignment.MiddleLeft;
        //
        // txtPnrFiltre
        //
        txtPnrFiltre.CharacterCasing = CharacterCasing.Upper;
        txtPnrFiltre.Margin = new Padding(3, 6, 3, 3);
        txtPnrFiltre.Name = "txtPnrFiltre";
        txtPnrFiltre.PlaceholderText = "AKEM... veya TC (son 300 bilet)";
        txtPnrFiltre.Size = new Size(200, 25);
        txtPnrFiltre.TabIndex = 1;
        txtPnrFiltre.TextChanged += txtPnrFiltre_TextChanged;
        //
        // dgvBiletler
        //
        dgvBiletler.Dock = DockStyle.Fill;
        dgvBiletler.Name = "dgvBiletler";
        dgvBiletler.TabIndex = 1;
        dgvBiletler.SelectionChanged += dgvBiletler_SelectionChanged;
        //
        // grpYolcuBilgi
        //
        grpYolcuBilgi.Controls.Add(lblSeciliBilet);
        grpYolcuBilgi.Controls.Add(lblYolcuAdSoyad);
        grpYolcuBilgi.Controls.Add(txtYolcuAdSoyad);
        grpYolcuBilgi.Controls.Add(lblYolcuTelefon);
        grpYolcuBilgi.Controls.Add(txtYolcuTelefon);
        grpYolcuBilgi.Controls.Add(btnYolcuGuncelle);
        grpYolcuBilgi.Controls.Add(btnBiletIptal);
        grpYolcuBilgi.Dock = DockStyle.Bottom;
        grpYolcuBilgi.Name = "grpYolcuBilgi";
        grpYolcuBilgi.Size = new Size(1100, 110);
        grpYolcuBilgi.TabIndex = 2;
        grpYolcuBilgi.TabStop = false;
        grpYolcuBilgi.Text = "Seçili Bilet / Yolcu";
        //
        // lblSeciliBilet
        //
        lblSeciliBilet.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
        lblSeciliBilet.Location = new Point(14, 26);
        lblSeciliBilet.Name = "lblSeciliBilet";
        lblSeciliBilet.Size = new Size(1000, 22);
        lblSeciliBilet.TabIndex = 0;
        //
        // lblYolcuAdSoyad
        //
        lblYolcuAdSoyad.AutoSize = true;
        lblYolcuAdSoyad.Location = new Point(14, 66);
        lblYolcuAdSoyad.Name = "lblYolcuAdSoyad";
        lblYolcuAdSoyad.TabIndex = 1;
        lblYolcuAdSoyad.Text = "Ad Soyad";
        //
        // txtYolcuAdSoyad
        //
        txtYolcuAdSoyad.Location = new Point(90, 62);
        txtYolcuAdSoyad.MaxLength = 100;
        txtYolcuAdSoyad.Name = "txtYolcuAdSoyad";
        txtYolcuAdSoyad.Size = new Size(230, 25);
        txtYolcuAdSoyad.TabIndex = 2;
        //
        // lblYolcuTelefon
        //
        lblYolcuTelefon.AutoSize = true;
        lblYolcuTelefon.Location = new Point(340, 66);
        lblYolcuTelefon.Name = "lblYolcuTelefon";
        lblYolcuTelefon.TabIndex = 3;
        lblYolcuTelefon.Text = "Telefon";
        //
        // txtYolcuTelefon
        //
        txtYolcuTelefon.Location = new Point(400, 62);
        txtYolcuTelefon.MaxLength = 15;
        txtYolcuTelefon.Name = "txtYolcuTelefon";
        txtYolcuTelefon.Size = new Size(160, 25);
        txtYolcuTelefon.TabIndex = 4;
        //
        // btnYolcuGuncelle
        //
        btnYolcuGuncelle.Location = new Point(580, 58);
        btnYolcuGuncelle.Name = "btnYolcuGuncelle";
        btnYolcuGuncelle.Size = new Size(150, 34);
        btnYolcuGuncelle.TabIndex = 5;
        btnYolcuGuncelle.Text = "Bilgileri Güncelle";
        btnYolcuGuncelle.UseVisualStyleBackColor = true;
        btnYolcuGuncelle.Click += btnYolcuGuncelle_Click;
        //
        // btnBiletIptal
        //
        btnBiletIptal.ForeColor = Color.FromArgb(192, 57, 43);
        btnBiletIptal.Location = new Point(740, 58);
        btnBiletIptal.Name = "btnBiletIptal";
        btnBiletIptal.Size = new Size(150, 34);
        btnBiletIptal.TabIndex = 6;
        btnBiletIptal.Text = "Bileti İptal Et";
        btnBiletIptal.UseVisualStyleBackColor = true;
        btnBiletIptal.Click += btnBiletIptal_Click;
        //
        // UcYolcuIslemleri
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(dgvBiletler);
        Controls.Add(grpYolcuBilgi);
        Controls.Add(flpPnrFiltre);
        Name = "UcYolcuIslemleri";
        Size = new Size(1100, 560);
        flpPnrFiltre.ResumeLayout(false);
        flpPnrFiltre.PerformLayout();
        ((System.ComponentModel.ISupportInitialize)dgvBiletler).EndInit();
        grpYolcuBilgi.ResumeLayout(false);
        grpYolcuBilgi.PerformLayout();
        ResumeLayout(false);
    }

    private FlowLayoutPanel flpPnrFiltre;
    private Label lblPnrFiltre;
    private TextBox txtPnrFiltre;
    private DataGridView dgvBiletler;
    private GroupBox grpYolcuBilgi;
    private Label lblSeciliBilet;
    private Label lblYolcuAdSoyad;
    private TextBox txtYolcuAdSoyad;
    private Label lblYolcuTelefon;
    private TextBox txtYolcuTelefon;
    private Button btnYolcuGuncelle;
    private Button btnBiletIptal;
}
