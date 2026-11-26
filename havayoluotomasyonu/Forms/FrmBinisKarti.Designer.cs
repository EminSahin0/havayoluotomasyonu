namespace havayoluotomasyonu.Forms;

partial class FrmBinisKarti
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing)
        {
            components?.Dispose();
            picKart.Image?.Dispose();
        }
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        picKart = new PictureBox();
        btnKaydet = new Button();
        btnKapat = new Button();
        ((System.ComponentModel.ISupportInitialize)picKart).BeginInit();
        SuspendLayout();
        //
        // picKart
        //
        picKart.Location = new Point(16, 16);
        picKart.Name = "picKart";
        picKart.Size = new Size(900, 340);
        picKart.SizeMode = PictureBoxSizeMode.Zoom;
        picKart.TabIndex = 0;
        picKart.TabStop = false;
        //
        // btnKaydet
        //
        btnKaydet.Location = new Point(636, 368);
        btnKaydet.Name = "btnKaydet";
        btnKaydet.Size = new Size(150, 36);
        btnKaydet.TabIndex = 1;
        btnKaydet.Text = "PNG Olarak Kaydet";
        btnKaydet.UseVisualStyleBackColor = true;
        btnKaydet.Click += btnKaydet_Click;
        //
        // btnKapat
        //
        btnKapat.BackColor = Color.FromArgb(230, 126, 34);
        btnKapat.FlatAppearance.BorderSize = 0;
        btnKapat.FlatStyle = FlatStyle.Flat;
        btnKapat.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnKapat.ForeColor = Color.White;
        btnKapat.Location = new Point(796, 368);
        btnKapat.Name = "btnKapat";
        btnKapat.Size = new Size(120, 36);
        btnKapat.TabIndex = 2;
        btnKapat.Text = "Kapat";
        btnKapat.UseVisualStyleBackColor = false;
        btnKapat.Click += btnKapat_Click;
        //
        // FrmBinisKarti
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        BackColor = Color.FromArgb(244, 246, 249);
        ClientSize = new Size(932, 418);
        Controls.Add(picKart);
        Controls.Add(btnKaydet);
        Controls.Add(btnKapat);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        Name = "FrmBinisKarti";
        StartPosition = FormStartPosition.CenterParent;
        Text = "Biniş Kartı";
        ((System.ComponentModel.ISupportInitialize)picKart).EndInit();
        ResumeLayout(false);
    }

    private PictureBox picKart;
    private Button btnKaydet;
    private Button btnKapat;
}
