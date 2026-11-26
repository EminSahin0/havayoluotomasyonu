namespace havayoluotomasyonu.Forms;

partial class UcFilo
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        grpModeller = new GroupBox();
        dgvModeller = new DataGridView();
        flpModel = new FlowLayoutPanel();
        btnMarkaEkle = new Button();
        btnModelEkle = new Button();
        lblModelBilgi = new Label();
        grpUcaklar = new GroupBox();
        dgvUcaklar = new DataGridView();
        flpUcak = new FlowLayoutPanel();
        btnUcakEkle = new Button();
        btnUcakDuzenle = new Button();
        lblDurum = new Label();
        cmbDurum = new ComboBox();
        btnDurumDegistir = new Button();
        grpModeller.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvModeller).BeginInit();
        flpModel.SuspendLayout();
        grpUcaklar.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvUcaklar).BeginInit();
        flpUcak.SuspendLayout();
        SuspendLayout();
        //
        // grpModeller
        //
        grpModeller.Controls.Add(dgvModeller);
        grpModeller.Controls.Add(flpModel);
        grpModeller.Dock = DockStyle.Top;
        grpModeller.Name = "grpModeller";
        grpModeller.Padding = new Padding(8);
        grpModeller.Size = new Size(1100, 230);
        grpModeller.TabIndex = 0;
        grpModeller.TabStop = false;
        grpModeller.Text = "Uçak Modelleri";
        //
        // flpModel
        //
        flpModel.Controls.Add(btnMarkaEkle);
        flpModel.Controls.Add(btnModelEkle);
        flpModel.Controls.Add(lblModelBilgi);
        flpModel.Dock = DockStyle.Top;
        flpModel.Name = "flpModel";
        flpModel.Size = new Size(1084, 44);
        flpModel.TabIndex = 0;
        //
        // btnMarkaEkle
        //
        btnMarkaEkle.Name = "btnMarkaEkle";
        btnMarkaEkle.Size = new Size(120, 34);
        btnMarkaEkle.TabIndex = 0;
        btnMarkaEkle.Text = "+ Marka";
        btnMarkaEkle.UseVisualStyleBackColor = true;
        btnMarkaEkle.Click += btnMarkaEkle_Click;
        //
        // btnModelEkle
        //
        btnModelEkle.Name = "btnModelEkle";
        btnModelEkle.Size = new Size(120, 34);
        btnModelEkle.TabIndex = 1;
        btnModelEkle.Text = "+ Model";
        btnModelEkle.UseVisualStyleBackColor = true;
        btnModelEkle.Click += btnModelEkle_Click;
        //
        // lblModelBilgi
        //
        lblModelBilgi.ForeColor = Color.Gray;
        lblModelBilgi.Margin = new Padding(16, 0, 3, 0);
        lblModelBilgi.Name = "lblModelBilgi";
        lblModelBilgi.Size = new Size(700, 38);
        lblModelBilgi.TabIndex = 2;
        lblModelBilgi.Text = "Model; uçağın kapasitesini ve en az kaç kabin memuru gerektiğini belirler. Koltuk düzeni 6'lıdır (A-F).";
        lblModelBilgi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dgvModeller
        //
        dgvModeller.Dock = DockStyle.Fill;
        dgvModeller.Name = "dgvModeller";
        dgvModeller.TabIndex = 1;
        //
        // grpUcaklar
        //
        grpUcaklar.Controls.Add(dgvUcaklar);
        grpUcaklar.Controls.Add(flpUcak);
        grpUcaklar.Dock = DockStyle.Fill;
        grpUcaklar.Name = "grpUcaklar";
        grpUcaklar.Padding = new Padding(8);
        grpUcaklar.TabIndex = 1;
        grpUcaklar.TabStop = false;
        grpUcaklar.Text = "Uçaklar";
        //
        // flpUcak
        //
        flpUcak.Controls.Add(btnUcakEkle);
        flpUcak.Controls.Add(btnUcakDuzenle);
        flpUcak.Controls.Add(lblDurum);
        flpUcak.Controls.Add(cmbDurum);
        flpUcak.Controls.Add(btnDurumDegistir);
        flpUcak.Dock = DockStyle.Top;
        flpUcak.Name = "flpUcak";
        flpUcak.Size = new Size(1084, 44);
        flpUcak.TabIndex = 0;
        //
        // btnUcakEkle
        //
        btnUcakEkle.Name = "btnUcakEkle";
        btnUcakEkle.Size = new Size(120, 34);
        btnUcakEkle.TabIndex = 0;
        btnUcakEkle.Text = "+ Uçak Ekle";
        btnUcakEkle.UseVisualStyleBackColor = true;
        btnUcakEkle.Click += btnUcakEkle_Click;
        //
        // btnUcakDuzenle
        //
        btnUcakDuzenle.Name = "btnUcakDuzenle";
        btnUcakDuzenle.Size = new Size(120, 34);
        btnUcakDuzenle.TabIndex = 1;
        btnUcakDuzenle.Text = "Düzenle";
        btnUcakDuzenle.UseVisualStyleBackColor = true;
        btnUcakDuzenle.Click += btnUcakDuzenle_Click;
        //
        // lblDurum
        //
        lblDurum.Margin = new Padding(24, 0, 3, 0);
        lblDurum.Name = "lblDurum";
        lblDurum.Size = new Size(96, 38);
        lblDurum.TabIndex = 2;
        lblDurum.Text = "Uçak durumu:";
        lblDurum.TextAlign = ContentAlignment.MiddleLeft;
        //
        // cmbDurum
        //
        cmbDurum.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbDurum.Margin = new Padding(3, 7, 3, 3);
        cmbDurum.Name = "cmbDurum";
        cmbDurum.Size = new Size(140, 25);
        cmbDurum.TabIndex = 3;
        //
        // btnDurumDegistir
        //
        btnDurumDegistir.Name = "btnDurumDegistir";
        btnDurumDegistir.Size = new Size(150, 34);
        btnDurumDegistir.TabIndex = 4;
        btnDurumDegistir.Text = "Durumu Değiştir";
        btnDurumDegistir.UseVisualStyleBackColor = true;
        btnDurumDegistir.Click += btnDurumDegistir_Click;
        //
        // dgvUcaklar
        //
        dgvUcaklar.Dock = DockStyle.Fill;
        dgvUcaklar.Name = "dgvUcaklar";
        dgvUcaklar.TabIndex = 1;
        dgvUcaklar.CellDoubleClick += dgvUcaklar_CellDoubleClick;
        dgvUcaklar.SelectionChanged += dgvUcaklar_SelectionChanged;
        //
        // UcFilo
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(grpUcaklar);
        Controls.Add(grpModeller);
        Name = "UcFilo";
        Size = new Size(1100, 560);
        grpModeller.ResumeLayout(false);
        ((System.ComponentModel.ISupportInitialize)dgvModeller).EndInit();
        flpModel.ResumeLayout(false);
        grpUcaklar.ResumeLayout(false);
        ((System.ComponentModel.ISupportInitialize)dgvUcaklar).EndInit();
        flpUcak.ResumeLayout(false);
        ResumeLayout(false);
    }

    private GroupBox grpModeller;
    private DataGridView dgvModeller;
    private FlowLayoutPanel flpModel;
    private Button btnMarkaEkle;
    private Button btnModelEkle;
    private Label lblModelBilgi;
    private GroupBox grpUcaklar;
    private DataGridView dgvUcaklar;
    private FlowLayoutPanel flpUcak;
    private Button btnUcakEkle;
    private Button btnUcakDuzenle;
    private Label lblDurum;
    private ComboBox cmbDurum;
    private Button btnDurumDegistir;
}
