namespace havayoluotomasyonu.Forms;

partial class FrmSeferEkle
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        lblSeferNo = new Label();
        txtSeferNo = new TextBox();
        lblKalkis = new Label();
        cmbKalkis = new ComboBox();
        lblVaris = new Label();
        cmbVaris = new ComboBox();
        lblUcak = new Label();
        cmbUcak = new ComboBox();
        lblTarih = new Label();
        dtpTarih = new DateTimePicker();
        dtpSaat = new DateTimePicker();
        lblSure = new Label();
        nudSure = new NumericUpDown();
        lblKapi = new Label();
        txtKapi = new TextBox();
        lblFiyat = new Label();
        nudFiyat = new NumericUpDown();
        lblBusinessFiyat = new Label();
        nudBusinessFiyat = new NumericUpDown();
        lblUcakNot = new Label();
        btnKaydet = new Button();
        btnVazgec = new Button();
        ((System.ComponentModel.ISupportInitialize)nudSure).BeginInit();
        ((System.ComponentModel.ISupportInitialize)nudFiyat).BeginInit();
        ((System.ComponentModel.ISupportInitialize)nudBusinessFiyat).BeginInit();
        SuspendLayout();
        //
        // lblSeferNo
        //
        lblSeferNo.AutoSize = true;
        lblSeferNo.Location = new Point(24, 24);
        lblSeferNo.Name = "lblSeferNo";
        lblSeferNo.TabIndex = 0;
        lblSeferNo.Text = "Sefer No";
        //
        // txtSeferNo
        //
        txtSeferNo.CharacterCasing = CharacterCasing.Upper;
        txtSeferNo.Location = new Point(140, 20);
        txtSeferNo.MaxLength = 10;
        txtSeferNo.Name = "txtSeferNo";
        txtSeferNo.PlaceholderText = "AK601";
        txtSeferNo.Size = new Size(120, 23);
        txtSeferNo.TabIndex = 1;
        //
        // lblKalkis
        //
        lblKalkis.AutoSize = true;
        lblKalkis.Location = new Point(24, 60);
        lblKalkis.Name = "lblKalkis";
        lblKalkis.TabIndex = 2;
        lblKalkis.Text = "Kalkış";
        //
        // cmbKalkis
        //
        cmbKalkis.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbKalkis.Location = new Point(140, 56);
        cmbKalkis.Name = "cmbKalkis";
        cmbKalkis.Size = new Size(260, 23);
        cmbKalkis.TabIndex = 3;
        //
        // lblVaris
        //
        lblVaris.AutoSize = true;
        lblVaris.Location = new Point(24, 96);
        lblVaris.Name = "lblVaris";
        lblVaris.TabIndex = 4;
        lblVaris.Text = "Varış";
        //
        // cmbVaris
        //
        cmbVaris.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbVaris.Location = new Point(140, 92);
        cmbVaris.Name = "cmbVaris";
        cmbVaris.Size = new Size(260, 23);
        cmbVaris.TabIndex = 5;
        //
        // lblUcak
        //
        lblUcak.AutoSize = true;
        lblUcak.Location = new Point(24, 132);
        lblUcak.Name = "lblUcak";
        lblUcak.TabIndex = 6;
        lblUcak.Text = "Uçak";
        //
        // cmbUcak
        //
        cmbUcak.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbUcak.Location = new Point(140, 128);
        cmbUcak.Name = "cmbUcak";
        cmbUcak.Size = new Size(260, 23);
        cmbUcak.TabIndex = 7;
        cmbUcak.SelectedIndexChanged += cmbUcak_SelectedIndexChanged;
        //
        // lblTarih
        //
        lblTarih.AutoSize = true;
        lblTarih.Location = new Point(24, 168);
        lblTarih.Name = "lblTarih";
        lblTarih.TabIndex = 8;
        lblTarih.Text = "Kalkış Tarihi / Saati";
        //
        // dtpTarih
        //
        dtpTarih.Format = DateTimePickerFormat.Short;
        dtpTarih.Location = new Point(140, 164);
        dtpTarih.Name = "dtpTarih";
        dtpTarih.Size = new Size(130, 23);
        dtpTarih.TabIndex = 9;
        //
        // dtpSaat
        //
        dtpSaat.CustomFormat = "HH:mm";
        dtpSaat.Format = DateTimePickerFormat.Custom;
        dtpSaat.Location = new Point(280, 164);
        dtpSaat.Name = "dtpSaat";
        dtpSaat.ShowUpDown = true;
        dtpSaat.Size = new Size(120, 23);
        dtpSaat.TabIndex = 10;
        //
        // lblSure
        //
        lblSure.AutoSize = true;
        lblSure.Location = new Point(24, 204);
        lblSure.Name = "lblSure";
        lblSure.TabIndex = 11;
        lblSure.Text = "Uçuş Süresi (dk)";
        //
        // nudSure
        //
        nudSure.Increment = new decimal(new int[] { 5, 0, 0, 0 });
        nudSure.Location = new Point(140, 200);
        nudSure.Maximum = new decimal(new int[] { 900, 0, 0, 0 });
        nudSure.Minimum = new decimal(new int[] { 20, 0, 0, 0 });
        nudSure.Name = "nudSure";
        nudSure.Size = new Size(120, 23);
        nudSure.TabIndex = 12;
        nudSure.Value = new decimal(new int[] { 75, 0, 0, 0 });
        //
        // lblKapi
        //
        lblKapi.AutoSize = true;
        lblKapi.Location = new Point(24, 240);
        lblKapi.Name = "lblKapi";
        lblKapi.TabIndex = 13;
        lblKapi.Text = "Kapı";
        //
        // txtKapi
        //
        txtKapi.CharacterCasing = CharacterCasing.Upper;
        txtKapi.Location = new Point(140, 236);
        txtKapi.MaxLength = 5;
        txtKapi.Name = "txtKapi";
        txtKapi.PlaceholderText = "B12";
        txtKapi.Size = new Size(120, 23);
        txtKapi.TabIndex = 14;
        //
        // lblFiyat
        //
        lblFiyat.AutoSize = true;
        lblFiyat.Location = new Point(24, 276);
        lblFiyat.Name = "lblFiyat";
        lblFiyat.TabIndex = 15;
        lblFiyat.Text = "Ekonomi Fiyatı (₺)";
        //
        // nudFiyat
        //
        nudFiyat.DecimalPlaces = 2;
        nudFiyat.Increment = new decimal(new int[] { 50, 0, 0, 0 });
        nudFiyat.Location = new Point(140, 272);
        nudFiyat.Maximum = new decimal(new int[] { 100000, 0, 0, 0 });
        nudFiyat.Minimum = new decimal(new int[] { 1, 0, 0, 0 });
        nudFiyat.Name = "nudFiyat";
        nudFiyat.Size = new Size(120, 23);
        nudFiyat.TabIndex = 16;
        nudFiyat.ThousandsSeparator = true;
        nudFiyat.Value = new decimal(new int[] { 1500, 0, 0, 0 });
        //
        // lblBusinessFiyat
        //
        lblBusinessFiyat.AutoSize = true;
        lblBusinessFiyat.Location = new Point(24, 312);
        lblBusinessFiyat.Name = "lblBusinessFiyat";
        lblBusinessFiyat.TabIndex = 17;
        lblBusinessFiyat.Text = "Business Fiyatı (₺)";
        //
        // nudBusinessFiyat
        //
        nudBusinessFiyat.DecimalPlaces = 2;
        nudBusinessFiyat.Increment = new decimal(new int[] { 50, 0, 0, 0 });
        nudBusinessFiyat.Location = new Point(140, 308);
        nudBusinessFiyat.Maximum = new decimal(new int[] { 200000, 0, 0, 0 });
        nudBusinessFiyat.Minimum = new decimal(new int[] { 1, 0, 0, 0 });
        nudBusinessFiyat.Name = "nudBusinessFiyat";
        nudBusinessFiyat.Size = new Size(120, 23);
        nudBusinessFiyat.TabIndex = 18;
        nudBusinessFiyat.ThousandsSeparator = true;
        nudBusinessFiyat.Value = new decimal(new int[] { 3750, 0, 0, 0 });
        //
        // lblUcakNot
        //
        lblUcakNot.ForeColor = Color.Gray;
        lblUcakNot.Location = new Point(24, 344);
        lblUcakNot.Name = "lblUcakNot";
        lblUcakNot.Size = new Size(380, 34);
        lblUcakNot.TabIndex = 19;
        lblUcakNot.Text = "Sadece \"Aktif\" durumdaki uçaklar listelenir; bakımdaki veya hizmet dışı uçak sefere atanamaz.";
        //
        // btnKaydet
        //
        btnKaydet.BackColor = Color.FromArgb(230, 126, 34);
        btnKaydet.FlatAppearance.BorderSize = 0;
        btnKaydet.FlatStyle = FlatStyle.Flat;
        btnKaydet.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnKaydet.ForeColor = Color.White;
        btnKaydet.Location = new Point(270, 390);
        btnKaydet.Name = "btnKaydet";
        btnKaydet.Size = new Size(130, 36);
        btnKaydet.TabIndex = 20;
        btnKaydet.Text = "Seferi Ekle";
        btnKaydet.UseVisualStyleBackColor = false;
        btnKaydet.Click += btnKaydet_Click;
        //
        // btnVazgec
        //
        btnVazgec.DialogResult = DialogResult.Cancel;
        btnVazgec.Location = new Point(160, 390);
        btnVazgec.Name = "btnVazgec";
        btnVazgec.Size = new Size(100, 36);
        btnVazgec.TabIndex = 21;
        btnVazgec.Text = "Vazgeç";
        btnVazgec.UseVisualStyleBackColor = true;
        //
        // FrmSeferEkle
        //
        AcceptButton = btnKaydet;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        CancelButton = btnVazgec;
        ClientSize = new Size(426, 446);
        Controls.Add(lblSeferNo);
        Controls.Add(txtSeferNo);
        Controls.Add(lblKalkis);
        Controls.Add(cmbKalkis);
        Controls.Add(lblVaris);
        Controls.Add(cmbVaris);
        Controls.Add(lblUcak);
        Controls.Add(cmbUcak);
        Controls.Add(lblTarih);
        Controls.Add(dtpTarih);
        Controls.Add(dtpSaat);
        Controls.Add(lblSure);
        Controls.Add(nudSure);
        Controls.Add(lblKapi);
        Controls.Add(txtKapi);
        Controls.Add(lblFiyat);
        Controls.Add(nudFiyat);
        Controls.Add(lblBusinessFiyat);
        Controls.Add(nudBusinessFiyat);
        Controls.Add(lblUcakNot);
        Controls.Add(btnKaydet);
        Controls.Add(btnVazgec);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmSeferEkle";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Sefer Ekle";
        Load += FrmSeferEkle_Load;
        ((System.ComponentModel.ISupportInitialize)nudSure).EndInit();
        ((System.ComponentModel.ISupportInitialize)nudFiyat).EndInit();
        ((System.ComponentModel.ISupportInitialize)nudBusinessFiyat).EndInit();
        ResumeLayout(false);
        PerformLayout();
    }

    private Label lblSeferNo;
    private TextBox txtSeferNo;
    private Label lblKalkis;
    private ComboBox cmbKalkis;
    private Label lblVaris;
    private ComboBox cmbVaris;
    private Label lblUcak;
    private ComboBox cmbUcak;
    private Label lblTarih;
    private DateTimePicker dtpTarih;
    private DateTimePicker dtpSaat;
    private Label lblSure;
    private NumericUpDown nudSure;
    private Label lblKapi;
    private TextBox txtKapi;
    private Label lblFiyat;
    private NumericUpDown nudFiyat;
    private Label lblBusinessFiyat;
    private NumericUpDown nudBusinessFiyat;
    private Label lblUcakNot;
    private Button btnKaydet;
    private Button btnVazgec;
}
