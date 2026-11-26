namespace havayoluotomasyonu.Forms;

partial class FrmModelEkle
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        lblMarka = new Label();
        cmbMarka = new ComboBox();
        lblAd = new Label();
        txtAd = new TextBox();
        lblBusiness = new Label();
        nudBusiness = new NumericUpDown();
        lblEkonomi = new Label();
        nudEkonomi = new NumericUpDown();
        lblToplam = new Label();
        lblMenzil = new Label();
        nudMenzil = new NumericUpDown();
        lblMinKabin = new Label();
        nudMinKabin = new NumericUpDown();
        btnKaydet = new Button();
        btnVazgec = new Button();
        ((System.ComponentModel.ISupportInitialize)nudBusiness).BeginInit();
        ((System.ComponentModel.ISupportInitialize)nudEkonomi).BeginInit();
        ((System.ComponentModel.ISupportInitialize)nudMenzil).BeginInit();
        ((System.ComponentModel.ISupportInitialize)nudMinKabin).BeginInit();
        SuspendLayout();
        //
        // lblMarka
        //
        lblMarka.AutoSize = true;
        lblMarka.Location = new Point(24, 24);
        lblMarka.Name = "lblMarka";
        lblMarka.TabIndex = 0;
        lblMarka.Text = "Marka";
        //
        // cmbMarka
        //
        cmbMarka.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbMarka.Location = new Point(170, 20);
        cmbMarka.Name = "cmbMarka";
        cmbMarka.Size = new Size(200, 23);
        cmbMarka.TabIndex = 1;
        //
        // lblAd
        //
        lblAd.AutoSize = true;
        lblAd.Location = new Point(24, 60);
        lblAd.Name = "lblAd";
        lblAd.TabIndex = 2;
        lblAd.Text = "Model Adı";
        //
        // txtAd
        //
        txtAd.Location = new Point(170, 56);
        txtAd.MaxLength = 40;
        txtAd.Name = "txtAd";
        txtAd.PlaceholderText = "ör. A320neo";
        txtAd.Size = new Size(200, 23);
        txtAd.TabIndex = 3;
        //
        // lblBusiness
        //
        lblBusiness.AutoSize = true;
        lblBusiness.Location = new Point(24, 96);
        lblBusiness.Name = "lblBusiness";
        lblBusiness.TabIndex = 4;
        lblBusiness.Text = "Business Koltuk";
        //
        // nudBusiness
        //
        nudBusiness.Increment = new decimal(new int[] { 6, 0, 0, 0 });
        nudBusiness.Location = new Point(170, 92);
        nudBusiness.Maximum = new decimal(new int[] { 120, 0, 0, 0 });
        nudBusiness.Name = "nudBusiness";
        nudBusiness.ReadOnly = true;
        nudBusiness.Size = new Size(100, 23);
        nudBusiness.TabIndex = 5;
        nudBusiness.Value = new decimal(new int[] { 12, 0, 0, 0 });
        nudBusiness.ValueChanged += Koltuk_ValueChanged;
        //
        // lblEkonomi
        //
        lblEkonomi.AutoSize = true;
        lblEkonomi.Location = new Point(24, 132);
        lblEkonomi.Name = "lblEkonomi";
        lblEkonomi.TabIndex = 6;
        lblEkonomi.Text = "Ekonomi Koltuk";
        //
        // nudEkonomi
        //
        nudEkonomi.Increment = new decimal(new int[] { 6, 0, 0, 0 });
        nudEkonomi.Location = new Point(170, 128);
        nudEkonomi.Maximum = new decimal(new int[] { 600, 0, 0, 0 });
        nudEkonomi.Minimum = new decimal(new int[] { 6, 0, 0, 0 });
        nudEkonomi.Name = "nudEkonomi";
        nudEkonomi.ReadOnly = true;
        nudEkonomi.Size = new Size(100, 23);
        nudEkonomi.TabIndex = 7;
        nudEkonomi.Value = new decimal(new int[] { 168, 0, 0, 0 });
        nudEkonomi.ValueChanged += Koltuk_ValueChanged;
        //
        // lblToplam
        //
        lblToplam.ForeColor = Color.FromArgb(11, 37, 69);
        lblToplam.Font = new Font("Segoe UI", 9F, FontStyle.Bold);
        lblToplam.Location = new Point(24, 160);
        lblToplam.Name = "lblToplam";
        lblToplam.Size = new Size(350, 20);
        lblToplam.TabIndex = 8;
        //
        // lblMenzil
        //
        lblMenzil.AutoSize = true;
        lblMenzil.Location = new Point(24, 196);
        lblMenzil.Name = "lblMenzil";
        lblMenzil.TabIndex = 9;
        lblMenzil.Text = "Menzil (km)";
        //
        // nudMenzil
        //
        nudMenzil.Increment = new decimal(new int[] { 100, 0, 0, 0 });
        nudMenzil.Location = new Point(170, 192);
        nudMenzil.Maximum = new decimal(new int[] { 20000, 0, 0, 0 });
        nudMenzil.Minimum = new decimal(new int[] { 100, 0, 0, 0 });
        nudMenzil.Name = "nudMenzil";
        nudMenzil.Size = new Size(100, 23);
        nudMenzil.TabIndex = 10;
        nudMenzil.ThousandsSeparator = true;
        nudMenzil.Value = new decimal(new int[] { 5000, 0, 0, 0 });
        //
        // lblMinKabin
        //
        lblMinKabin.AutoSize = true;
        lblMinKabin.Location = new Point(24, 232);
        lblMinKabin.Name = "lblMinKabin";
        lblMinKabin.TabIndex = 11;
        lblMinKabin.Text = "Min. Kabin Memuru";
        //
        // nudMinKabin
        //
        nudMinKabin.Location = new Point(170, 228);
        nudMinKabin.Maximum = new decimal(new int[] { 20, 0, 0, 0 });
        nudMinKabin.Minimum = new decimal(new int[] { 1, 0, 0, 0 });
        nudMinKabin.Name = "nudMinKabin";
        nudMinKabin.Size = new Size(100, 23);
        nudMinKabin.TabIndex = 12;
        nudMinKabin.Value = new decimal(new int[] { 4, 0, 0, 0 });
        //
        // btnKaydet
        //
        btnKaydet.BackColor = Color.FromArgb(230, 126, 34);
        btnKaydet.FlatAppearance.BorderSize = 0;
        btnKaydet.FlatStyle = FlatStyle.Flat;
        btnKaydet.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnKaydet.ForeColor = Color.White;
        btnKaydet.Location = new Point(250, 276);
        btnKaydet.Name = "btnKaydet";
        btnKaydet.Size = new Size(120, 36);
        btnKaydet.TabIndex = 13;
        btnKaydet.Text = "Modeli Ekle";
        btnKaydet.UseVisualStyleBackColor = false;
        btnKaydet.Click += btnKaydet_Click;
        //
        // btnVazgec
        //
        btnVazgec.DialogResult = DialogResult.Cancel;
        btnVazgec.Location = new Point(140, 276);
        btnVazgec.Name = "btnVazgec";
        btnVazgec.Size = new Size(100, 36);
        btnVazgec.TabIndex = 14;
        btnVazgec.Text = "Vazgeç";
        btnVazgec.UseVisualStyleBackColor = true;
        //
        // FrmModelEkle
        //
        AcceptButton = btnKaydet;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        CancelButton = btnVazgec;
        ClientSize = new Size(396, 332);
        Controls.Add(lblMarka);
        Controls.Add(cmbMarka);
        Controls.Add(lblAd);
        Controls.Add(txtAd);
        Controls.Add(lblBusiness);
        Controls.Add(nudBusiness);
        Controls.Add(lblEkonomi);
        Controls.Add(nudEkonomi);
        Controls.Add(lblToplam);
        Controls.Add(lblMenzil);
        Controls.Add(nudMenzil);
        Controls.Add(lblMinKabin);
        Controls.Add(nudMinKabin);
        Controls.Add(btnKaydet);
        Controls.Add(btnVazgec);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmModelEkle";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Uçak Modeli Ekle";
        Load += FrmModelEkle_Load;
        ((System.ComponentModel.ISupportInitialize)nudBusiness).EndInit();
        ((System.ComponentModel.ISupportInitialize)nudEkonomi).EndInit();
        ((System.ComponentModel.ISupportInitialize)nudMenzil).EndInit();
        ((System.ComponentModel.ISupportInitialize)nudMinKabin).EndInit();
        ResumeLayout(false);
        PerformLayout();
    }

    private Label lblMarka;
    private ComboBox cmbMarka;
    private Label lblAd;
    private TextBox txtAd;
    private Label lblBusiness;
    private NumericUpDown nudBusiness;
    private Label lblEkonomi;
    private NumericUpDown nudEkonomi;
    private Label lblToplam;
    private Label lblMenzil;
    private NumericUpDown nudMenzil;
    private Label lblMinKabin;
    private NumericUpDown nudMinKabin;
    private Button btnKaydet;
    private Button btnVazgec;
}
