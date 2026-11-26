namespace havayoluotomasyonu.Forms;

partial class UcYolcular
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
        lblYolcuAra = new Label();
        txtYolcuAra = new TextBox();
        btnKaraListeEkle = new Button();
        btnKaraListeCikar = new Button();
        lblYolcuSayisi = new Label();
        dgvYolcular = new DataGridView();
        flpUst.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvYolcular).BeginInit();
        SuspendLayout();
        //
        // flpUst
        //
        flpUst.Controls.Add(lblYolcuAra);
        flpUst.Controls.Add(txtYolcuAra);
        flpUst.Controls.Add(btnKaraListeEkle);
        flpUst.Controls.Add(btnKaraListeCikar);
        flpUst.Controls.Add(lblYolcuSayisi);
        flpUst.Dock = DockStyle.Top;
        flpUst.Name = "flpUst";
        flpUst.Size = new Size(1100, 48);
        flpUst.TabIndex = 0;
        //
        // lblYolcuAra
        //
        lblYolcuAra.Name = "lblYolcuAra";
        lblYolcuAra.Size = new Size(110, 40);
        lblYolcuAra.TabIndex = 0;
        lblYolcuAra.Text = "TC / Ad Soyad:";
        lblYolcuAra.TextAlign = ContentAlignment.MiddleLeft;
        //
        // txtYolcuAra
        //
        txtYolcuAra.Margin = new Padding(3, 8, 20, 3);
        txtYolcuAra.Name = "txtYolcuAra";
        txtYolcuAra.Size = new Size(220, 25);
        txtYolcuAra.TabIndex = 1;
        txtYolcuAra.TextChanged += txtYolcuAra_TextChanged;
        //
        // btnKaraListeEkle
        //
        btnKaraListeEkle.ForeColor = Color.FromArgb(192, 57, 43);
        btnKaraListeEkle.Name = "btnKaraListeEkle";
        btnKaraListeEkle.Size = new Size(170, 36);
        btnKaraListeEkle.TabIndex = 2;
        btnKaraListeEkle.Text = "Kara Listeye Ekle";
        btnKaraListeEkle.UseVisualStyleBackColor = true;
        btnKaraListeEkle.Click += btnKaraListeEkle_Click;
        //
        // btnKaraListeCikar
        //
        btnKaraListeCikar.Name = "btnKaraListeCikar";
        btnKaraListeCikar.Size = new Size(170, 36);
        btnKaraListeCikar.TabIndex = 3;
        btnKaraListeCikar.Text = "Kara Listeden Çıkar";
        btnKaraListeCikar.UseVisualStyleBackColor = true;
        btnKaraListeCikar.Click += btnKaraListeCikar_Click;
        //
        // lblYolcuSayisi
        //
        lblYolcuSayisi.ForeColor = Color.Gray;
        lblYolcuSayisi.Margin = new Padding(20, 0, 3, 0);
        lblYolcuSayisi.Name = "lblYolcuSayisi";
        lblYolcuSayisi.Size = new Size(120, 40);
        lblYolcuSayisi.TabIndex = 4;
        lblYolcuSayisi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dgvYolcular
        //
        dgvYolcular.Dock = DockStyle.Fill;
        dgvYolcular.Name = "dgvYolcular";
        dgvYolcular.TabIndex = 1;
        //
        // UcYolcular
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(dgvYolcular);
        Controls.Add(flpUst);
        Name = "UcYolcular";
        Size = new Size(1100, 560);
        flpUst.ResumeLayout(false);
        flpUst.PerformLayout();
        ((System.ComponentModel.ISupportInitialize)dgvYolcular).EndInit();
        ResumeLayout(false);
    }

    private FlowLayoutPanel flpUst;
    private Label lblYolcuAra;
    private TextBox txtYolcuAra;
    private Button btnKaraListeEkle;
    private Button btnKaraListeCikar;
    private Label lblYolcuSayisi;
    private DataGridView dgvYolcular;
}
