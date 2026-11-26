namespace havayoluotomasyonu.Forms;

partial class UcSeferler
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
        lblTarih = new Label();
        dtpBas = new DateTimePicker();
        dtpBit = new DateTimePicker();
        btnSeferEkle = new Button();
        lblSayi = new Label();
        dgvSeferler = new DataGridView();
        flpUst.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvSeferler).BeginInit();
        SuspendLayout();
        //
        // flpUst
        //
        flpUst.Controls.Add(lblTarih);
        flpUst.Controls.Add(dtpBas);
        flpUst.Controls.Add(dtpBit);
        flpUst.Controls.Add(btnSeferEkle);
        flpUst.Controls.Add(lblSayi);
        flpUst.Dock = DockStyle.Top;
        flpUst.Name = "flpUst";
        flpUst.Size = new Size(1100, 48);
        flpUst.TabIndex = 0;
        //
        // lblTarih
        //
        lblTarih.Name = "lblTarih";
        lblTarih.Size = new Size(90, 40);
        lblTarih.TabIndex = 0;
        lblTarih.Text = "Tarih aralığı:";
        lblTarih.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dtpBas
        //
        dtpBas.Format = DateTimePickerFormat.Short;
        dtpBas.Margin = new Padding(3, 9, 3, 3);
        dtpBas.Name = "dtpBas";
        dtpBas.Size = new Size(120, 25);
        dtpBas.TabIndex = 1;
        dtpBas.ValueChanged += Tarih_ValueChanged;
        //
        // dtpBit
        //
        dtpBit.Format = DateTimePickerFormat.Short;
        dtpBit.Margin = new Padding(3, 9, 3, 3);
        dtpBit.Name = "dtpBit";
        dtpBit.Size = new Size(120, 25);
        dtpBit.TabIndex = 2;
        dtpBit.ValueChanged += Tarih_ValueChanged;
        //
        // btnSeferEkle
        //
        btnSeferEkle.Margin = new Padding(20, 3, 3, 3);
        btnSeferEkle.Name = "btnSeferEkle";
        btnSeferEkle.Size = new Size(190, 36);
        btnSeferEkle.TabIndex = 3;
        btnSeferEkle.Text = "+ Sefer Ekle";
        btnSeferEkle.UseVisualStyleBackColor = true;
        btnSeferEkle.Click += btnSeferEkle_Click;
        //
        // lblSayi
        //
        lblSayi.ForeColor = Color.Gray;
        lblSayi.Margin = new Padding(16, 0, 3, 0);
        lblSayi.Name = "lblSayi";
        lblSayi.Size = new Size(150, 40);
        lblSayi.TabIndex = 4;
        lblSayi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dgvSeferler
        //
        dgvSeferler.Dock = DockStyle.Fill;
        dgvSeferler.Name = "dgvSeferler";
        dgvSeferler.TabIndex = 1;
        //
        // UcSeferler
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(dgvSeferler);
        Controls.Add(flpUst);
        Name = "UcSeferler";
        Size = new Size(1100, 560);
        flpUst.ResumeLayout(false);
        ((System.ComponentModel.ISupportInitialize)dgvSeferler).EndInit();
        ResumeLayout(false);
    }

    private FlowLayoutPanel flpUst;
    private Label lblTarih;
    private DateTimePicker dtpBas;
    private DateTimePicker dtpBit;
    private Button btnSeferEkle;
    private Label lblSayi;
    private DataGridView dgvSeferler;
}
