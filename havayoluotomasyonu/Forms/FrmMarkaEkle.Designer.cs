namespace havayoluotomasyonu.Forms;

partial class FrmMarkaEkle
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        lblAd = new Label();
        txtAd = new TextBox();
        btnKaydet = new Button();
        btnVazgec = new Button();
        SuspendLayout();
        //
        // lblAd
        //
        lblAd.AutoSize = true;
        lblAd.Location = new Point(24, 28);
        lblAd.Name = "lblAd";
        lblAd.TabIndex = 0;
        lblAd.Text = "Marka Adı";
        //
        // txtAd
        //
        txtAd.Location = new Point(110, 24);
        txtAd.MaxLength = 40;
        txtAd.Name = "txtAd";
        txtAd.PlaceholderText = "ör. Embraer";
        txtAd.Size = new Size(220, 23);
        txtAd.TabIndex = 1;
        //
        // btnKaydet
        //
        btnKaydet.BackColor = Color.FromArgb(230, 126, 34);
        btnKaydet.FlatAppearance.BorderSize = 0;
        btnKaydet.FlatStyle = FlatStyle.Flat;
        btnKaydet.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnKaydet.ForeColor = Color.White;
        btnKaydet.Location = new Point(230, 68);
        btnKaydet.Name = "btnKaydet";
        btnKaydet.Size = new Size(100, 34);
        btnKaydet.TabIndex = 2;
        btnKaydet.Text = "Ekle";
        btnKaydet.UseVisualStyleBackColor = false;
        btnKaydet.Click += btnKaydet_Click;
        //
        // btnVazgec
        //
        btnVazgec.DialogResult = DialogResult.Cancel;
        btnVazgec.Location = new Point(120, 68);
        btnVazgec.Name = "btnVazgec";
        btnVazgec.Size = new Size(100, 34);
        btnVazgec.TabIndex = 3;
        btnVazgec.Text = "Vazgeç";
        btnVazgec.UseVisualStyleBackColor = true;
        //
        // FrmMarkaEkle
        //
        AcceptButton = btnKaydet;
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        CancelButton = btnVazgec;
        ClientSize = new Size(356, 122);
        Controls.Add(lblAd);
        Controls.Add(txtAd);
        Controls.Add(btnKaydet);
        Controls.Add(btnVazgec);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmMarkaEkle";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Uçak Markası Ekle";
        ResumeLayout(false);
        PerformLayout();
    }

    private Label lblAd;
    private TextBox txtAd;
    private Button btnKaydet;
    private Button btnVazgec;
}
