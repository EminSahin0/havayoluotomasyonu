namespace havayoluotomasyonu.Forms;

partial class UcCheckIn
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        pnlKoltuklar = new Panel();
        pnlCheckInSol = new Panel();
        lblCheckInPnr = new Label();
        txtCheckInPnr = new TextBox();
        btnPnrBul = new Button();
        lblCheckInBilgi = new Label();
        lblBagaj = new Label();
        cmbBagaj = new ComboBox();
        lblBagajKg = new Label();
        nudBagajKg = new NumericUpDown();
        lblBagajUcret = new Label();
        lblSeciliKoltuk = new Label();
        lblRenkler = new Label();
        btnBiletYazdir = new Button();
        pnlCheckInSol.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)nudBagajKg).BeginInit();
        SuspendLayout();
        //
        // pnlCheckInSol
        //
        pnlCheckInSol.Controls.Add(lblCheckInPnr);
        pnlCheckInSol.Controls.Add(txtCheckInPnr);
        pnlCheckInSol.Controls.Add(btnPnrBul);
        pnlCheckInSol.Controls.Add(lblCheckInBilgi);
        pnlCheckInSol.Controls.Add(lblBagaj);
        pnlCheckInSol.Controls.Add(cmbBagaj);
        pnlCheckInSol.Controls.Add(lblBagajKg);
        pnlCheckInSol.Controls.Add(nudBagajKg);
        pnlCheckInSol.Controls.Add(lblBagajUcret);
        pnlCheckInSol.Controls.Add(lblSeciliKoltuk);
        pnlCheckInSol.Controls.Add(lblRenkler);
        pnlCheckInSol.Controls.Add(btnBiletYazdir);
        pnlCheckInSol.Dock = DockStyle.Left;
        pnlCheckInSol.Name = "pnlCheckInSol";
        pnlCheckInSol.Size = new Size(400, 560);
        pnlCheckInSol.TabIndex = 0;
        //
        // lblCheckInPnr
        //
        lblCheckInPnr.AutoSize = true;
        lblCheckInPnr.Location = new Point(8, 14);
        lblCheckInPnr.Name = "lblCheckInPnr";
        lblCheckInPnr.TabIndex = 0;
        lblCheckInPnr.Text = "PNR";
        //
        // txtCheckInPnr
        //
        txtCheckInPnr.CharacterCasing = CharacterCasing.Upper;
        txtCheckInPnr.Font = new Font("Segoe UI", 12F);
        txtCheckInPnr.Location = new Point(56, 10);
        txtCheckInPnr.Name = "txtCheckInPnr";
        txtCheckInPnr.PlaceholderText = "AKEM1";
        txtCheckInPnr.Size = new Size(200, 29);
        txtCheckInPnr.TabIndex = 1;
        //
        // btnPnrBul
        //
        btnPnrBul.BackColor = Color.FromArgb(11, 37, 69);
        btnPnrBul.FlatStyle = FlatStyle.Flat;
        btnPnrBul.ForeColor = Color.White;
        btnPnrBul.Location = new Point(266, 9);
        btnPnrBul.Name = "btnPnrBul";
        btnPnrBul.Size = new Size(110, 31);
        btnPnrBul.TabIndex = 2;
        btnPnrBul.Text = "Bul";
        btnPnrBul.UseVisualStyleBackColor = false;
        btnPnrBul.Click += btnPnrBul_Click;
        //
        // lblCheckInBilgi
        //
        lblCheckInBilgi.BackColor = Color.FromArgb(244, 246, 249);
        lblCheckInBilgi.Location = new Point(8, 54);
        lblCheckInBilgi.Name = "lblCheckInBilgi";
        lblCheckInBilgi.Padding = new Padding(8);
        lblCheckInBilgi.Size = new Size(368, 266);
        lblCheckInBilgi.TabIndex = 3;
        //
        // lblBagaj
        //
        lblBagaj.AutoSize = true;
        lblBagaj.Location = new Point(8, 338);
        lblBagaj.Name = "lblBagaj";
        lblBagaj.TabIndex = 4;
        lblBagaj.Text = "Kabin Bagajı";
        //
        // cmbBagaj
        //
        cmbBagaj.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbBagaj.Location = new Point(110, 334);
        cmbBagaj.Name = "cmbBagaj";
        cmbBagaj.Size = new Size(120, 25);
        cmbBagaj.TabIndex = 5;
        //
        // lblBagajKg
        //
        lblBagajKg.AutoSize = true;
        lblBagajKg.Location = new Point(8, 372);
        lblBagajKg.Name = "lblBagajKg";
        lblBagajKg.TabIndex = 9;
        lblBagajKg.Text = "Bagaj (kg)";
        //
        // nudBagajKg
        //
        nudBagajKg.DecimalPlaces = 1;
        nudBagajKg.Location = new Point(110, 368);
        nudBagajKg.Maximum = new decimal(new int[] { 32, 0, 0, 0 });
        nudBagajKg.Name = "nudBagajKg";
        nudBagajKg.Size = new Size(80, 25);
        nudBagajKg.TabIndex = 10;
        nudBagajKg.ValueChanged += nudBagajKg_ValueChanged;
        //
        // lblBagajUcret
        //
        lblBagajUcret.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
        lblBagajUcret.Location = new Point(196, 364);
        lblBagajUcret.Name = "lblBagajUcret";
        lblBagajUcret.Size = new Size(190, 34);
        lblBagajUcret.TabIndex = 11;
        lblBagajUcret.TextAlign = ContentAlignment.MiddleLeft;
        //
        // lblSeciliKoltuk
        //
        lblSeciliKoltuk.Font = new Font("Segoe UI", 12F, FontStyle.Bold);
        lblSeciliKoltuk.ForeColor = Color.FromArgb(39, 174, 96);
        lblSeciliKoltuk.Location = new Point(8, 408);
        lblSeciliKoltuk.Name = "lblSeciliKoltuk";
        lblSeciliKoltuk.Size = new Size(368, 26);
        lblSeciliKoltuk.TabIndex = 6;
        lblSeciliKoltuk.Text = "Seçilen koltuk: -";
        //
        // lblRenkler
        //
        lblRenkler.ForeColor = Color.Gray;
        lblRenkler.Location = new Point(8, 436);
        lblRenkler.Name = "lblRenkler";
        lblRenkler.Size = new Size(368, 38);
        lblRenkler.TabIndex = 7;
        lblRenkler.Text = "Beyaz: boş ekonomi  •  Altın: boş business  •  Kırmızı: dolu\r\nYeşil: seçili  •  Gri: yolcunun sınıfına ait değil";
        //
        // btnBiletYazdir
        //
        btnBiletYazdir.BackColor = Color.FromArgb(230, 126, 34);
        btnBiletYazdir.FlatAppearance.BorderSize = 0;
        btnBiletYazdir.FlatStyle = FlatStyle.Flat;
        btnBiletYazdir.Font = new Font("Segoe UI", 11F, FontStyle.Bold);
        btnBiletYazdir.ForeColor = Color.White;
        btnBiletYazdir.Location = new Point(8, 482);
        btnBiletYazdir.Name = "btnBiletYazdir";
        btnBiletYazdir.Size = new Size(368, 44);
        btnBiletYazdir.TabIndex = 8;
        btnBiletYazdir.Text = "Check-in Yap ve Bilet Yazdır";
        btnBiletYazdir.UseVisualStyleBackColor = false;
        btnBiletYazdir.Click += btnBiletYazdir_Click;
        //
        // pnlKoltuklar
        //
        pnlKoltuklar.AutoScroll = true;
        pnlKoltuklar.BackColor = Color.FromArgb(244, 246, 249);
        pnlKoltuklar.BorderStyle = BorderStyle.FixedSingle;
        pnlKoltuklar.Dock = DockStyle.Fill;
        pnlKoltuklar.Name = "pnlKoltuklar";
        pnlKoltuklar.TabIndex = 1;
        //
        // UcCheckIn
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(pnlKoltuklar);
        Controls.Add(pnlCheckInSol);
        Name = "UcCheckIn";
        Size = new Size(1100, 560);
        pnlCheckInSol.ResumeLayout(false);
        pnlCheckInSol.PerformLayout();
        ((System.ComponentModel.ISupportInitialize)nudBagajKg).EndInit();
        ResumeLayout(false);
    }

    private Panel pnlKoltuklar;
    private Panel pnlCheckInSol;
    private Label lblCheckInPnr;
    private TextBox txtCheckInPnr;
    private Button btnPnrBul;
    private Label lblCheckInBilgi;
    private Label lblBagaj;
    private ComboBox cmbBagaj;
    private Label lblBagajKg;
    private NumericUpDown nudBagajKg;
    private Label lblBagajUcret;
    private Label lblSeciliKoltuk;
    private Label lblRenkler;
    private Button btnBiletYazdir;
}
