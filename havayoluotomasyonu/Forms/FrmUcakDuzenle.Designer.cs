namespace havayoluotomasyonu.Forms;

partial class FrmUcakDuzenle
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        lblKuyrukNo = new Label();
        txtKuyrukNo = new TextBox();
        lblModel = new Label();
        cmbModel = new ComboBox();
        lblModelNot = new Label();
        lblUretimYili = new Label();
        nudUretimYili = new NumericUpDown();
        lblUcusSaati = new Label();
        nudUcusSaati = new NumericUpDown();
        lblSonBakim = new Label();
        dtpSonBakim = new DateTimePicker();
        lblDurum = new Label();
        cmbDurum = new ComboBox();
        btnKaydet = new Button();
        btnVazgec = new Button();
        ((System.ComponentModel.ISupportInitialize)nudUretimYili).BeginInit();
        ((System.ComponentModel.ISupportInitialize)nudUcusSaati).BeginInit();
        SuspendLayout();
        //
        // lblKuyrukNo
        //
        lblKuyrukNo.AutoSize = true;
        lblKuyrukNo.Location = new Point(24, 24);
        lblKuyrukNo.Name = "lblKuyrukNo";
        lblKuyrukNo.TabIndex = 0;
        lblKuyrukNo.Text = "Kuyruk No";
        //
        // txtKuyrukNo
        //
        txtKuyrukNo.CharacterCasing = CharacterCasing.Upper;
        txtKuyrukNo.Location = new Point(150, 20);
        txtKuyrukNo.MaxLength = 6;
        txtKuyrukNo.Name = "txtKuyrukNo";
        txtKuyrukNo.PlaceholderText = "TC-AKF";
        txtKuyrukNo.Size = new Size(120, 23);
        txtKuyrukNo.TabIndex = 1;
        //
        // lblModel
        //
        lblModel.AutoSize = true;
        lblModel.Location = new Point(24, 60);
        lblModel.Name = "lblModel";
        lblModel.TabIndex = 2;
        lblModel.Text = "Model";
        //
        // cmbModel
        //
        cmbModel.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbModel.Location = new Point(150, 56);
        cmbModel.Name = "cmbModel";
        cmbModel.Size = new Size(220, 23);
        cmbModel.TabIndex = 3;
        //
        // lblModelNot
        //
        lblModelNot.ForeColor = Color.Gray;
        lblModelNot.Location = new Point(150, 82);
        lblModelNot.Name = "lblModelNot";
        lblModelNot.Size = new Size(230, 18);
        lblModelNot.TabIndex = 4;
        //
        // lblUretimYili
        //
        lblUretimYili.AutoSize = true;
        lblUretimYili.Location = new Point(24, 110);
        lblUretimYili.Name = "lblUretimYili";
        lblUretimYili.TabIndex = 5;
        lblUretimYili.Text = "Üretim Yılı";
        //
        // nudUretimYili
        //
        nudUretimYili.Location = new Point(150, 106);
        nudUretimYili.Maximum = new decimal(new int[] { 2100, 0, 0, 0 });
        nudUretimYili.Minimum = new decimal(new int[] { 1970, 0, 0, 0 });
        nudUretimYili.Name = "nudUretimYili";
        nudUretimYili.Size = new Size(120, 23);
        nudUretimYili.TabIndex = 6;
        nudUretimYili.Value = new decimal(new int[] { 2020, 0, 0, 0 });
        //
        // lblUcusSaati
        //
        lblUcusSaati.AutoSize = true;
        lblUcusSaati.Location = new Point(24, 146);
        lblUcusSaati.Name = "lblUcusSaati";
        lblUcusSaati.TabIndex = 7;
        lblUcusSaati.Text = "Toplam Uçuş Saati";
        //
        // nudUcusSaati
        //
        nudUcusSaati.DecimalPlaces = 1;
        nudUcusSaati.Increment = new decimal(new int[] { 100, 0, 0, 0 });
        nudUcusSaati.Location = new Point(150, 142);
        nudUcusSaati.Maximum = new decimal(new int[] { 500000, 0, 0, 0 });
        nudUcusSaati.Name = "nudUcusSaati";
        nudUcusSaati.Size = new Size(120, 23);
        nudUcusSaati.TabIndex = 8;
        nudUcusSaati.ThousandsSeparator = true;
        //
        // lblSonBakim
        //
        lblSonBakim.AutoSize = true;
        lblSonBakim.Location = new Point(24, 182);
        lblSonBakim.Name = "lblSonBakim";
        lblSonBakim.TabIndex = 9;
        lblSonBakim.Text = "Son Bakım Tarihi";
        //
        // dtpSonBakim
        //
        dtpSonBakim.Format = DateTimePickerFormat.Short;
        dtpSonBakim.Location = new Point(150, 178);
        dtpSonBakim.Name = "dtpSonBakim";
        dtpSonBakim.ShowCheckBox = true;
        dtpSonBakim.Size = new Size(140, 23);
        dtpSonBakim.TabIndex = 10;
        //
        // lblDurum
        //
        lblDurum.AutoSize = true;
        lblDurum.Location = new Point(24, 218);
        lblDurum.Name = "lblDurum";
        lblDurum.TabIndex = 11;
        lblDurum.Text = "Durum";
        //
        // cmbDurum
        //
        cmbDurum.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbDurum.Location = new Point(150, 214);
        cmbDurum.Name = "cmbDurum";
        cmbDurum.Size = new Size(140, 23);
        cmbDurum.TabIndex = 12;
        //
        // btnKaydet
        //
        btnKaydet.BackColor = Color.FromArgb(230, 126, 34);
        btnKaydet.FlatAppearance.BorderSize = 0;
        btnKaydet.FlatStyle = FlatStyle.Flat;
        btnKaydet.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnKaydet.ForeColor = Color.White;
        btnKaydet.Location = new Point(250, 260);
        btnKaydet.Name = "btnKaydet";
        btnKaydet.Size = new Size(120, 36);
        btnKaydet.TabIndex = 13;
        btnKaydet.Text = "Kaydet";
        btnKaydet.UseVisualStyleBackColor = false;
        btnKaydet.Click += btnKaydet_Click;
        //
        // btnVazgec
        //
        btnVazgec.DialogResult = DialogResult.Cancel;
        btnVazgec.Location = new Point(140, 260);
        btnVazgec.Name = "btnVazgec";
        btnVazgec.Size = new Size(100, 36);
        btnVazgec.TabIndex = 14;
        btnVazgec.Text = "Vazgeç";
        btnVazgec.UseVisualStyleBackColor = true;
        //
        // FrmUcakDuzenle
        //
        AcceptButton = btnKaydet;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        CancelButton = btnVazgec;
        ClientSize = new Size(396, 316);
        Controls.Add(lblKuyrukNo);
        Controls.Add(txtKuyrukNo);
        Controls.Add(lblModel);
        Controls.Add(cmbModel);
        Controls.Add(lblModelNot);
        Controls.Add(lblUretimYili);
        Controls.Add(nudUretimYili);
        Controls.Add(lblUcusSaati);
        Controls.Add(nudUcusSaati);
        Controls.Add(lblSonBakim);
        Controls.Add(dtpSonBakim);
        Controls.Add(lblDurum);
        Controls.Add(cmbDurum);
        Controls.Add(btnKaydet);
        Controls.Add(btnVazgec);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmUcakDuzenle";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Uçak";
        Load += FrmUcakDuzenle_Load;
        ((System.ComponentModel.ISupportInitialize)nudUretimYili).EndInit();
        ((System.ComponentModel.ISupportInitialize)nudUcusSaati).EndInit();
        ResumeLayout(false);
        PerformLayout();
    }

    private Label lblKuyrukNo;
    private TextBox txtKuyrukNo;
    private Label lblModel;
    private ComboBox cmbModel;
    private Label lblModelNot;
    private Label lblUretimYili;
    private NumericUpDown nudUretimYili;
    private Label lblUcusSaati;
    private NumericUpDown nudUcusSaati;
    private Label lblSonBakim;
    private DateTimePicker dtpSonBakim;
    private Label lblDurum;
    private ComboBox cmbDurum;
    private Button btnKaydet;
    private Button btnVazgec;
}
