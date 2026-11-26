namespace havayoluotomasyonu.Forms;

partial class UcUcuslar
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
        lblGun = new Label();
        dtpGun = new DateTimePicker();
        lblNereden = new Label();
        cmbNereden = new ComboBox();
        lblNereye = new Label();
        cmbNereye = new ComboBox();
        btnYenile = new Button();
        lblSayi = new Label();
        dgvUcuslar = new DataGridView();
        flpUst.SuspendLayout();
        ((System.ComponentModel.ISupportInitialize)dgvUcuslar).BeginInit();
        SuspendLayout();
        //
        // flpUst
        //
        flpUst.Controls.Add(lblGun);
        flpUst.Controls.Add(dtpGun);
        flpUst.Controls.Add(lblNereden);
        flpUst.Controls.Add(cmbNereden);
        flpUst.Controls.Add(lblNereye);
        flpUst.Controls.Add(cmbNereye);
        flpUst.Controls.Add(btnYenile);
        flpUst.Controls.Add(lblSayi);
        flpUst.Dock = DockStyle.Top;
        flpUst.Name = "flpUst";
        flpUst.Size = new Size(1100, 48);
        flpUst.TabIndex = 0;
        //
        // lblGun
        //
        lblGun.Name = "lblGun";
        lblGun.Size = new Size(46, 40);
        lblGun.TabIndex = 0;
        lblGun.Text = "Tarih:";
        lblGun.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dtpGun
        //
        dtpGun.Format = DateTimePickerFormat.Long;
        dtpGun.Margin = new Padding(3, 9, 12, 3);
        dtpGun.Name = "dtpGun";
        dtpGun.Size = new Size(210, 25);
        dtpGun.TabIndex = 1;
        dtpGun.ValueChanged += Filtre_Changed;
        //
        // lblNereden
        //
        lblNereden.Name = "lblNereden";
        lblNereden.Size = new Size(66, 40);
        lblNereden.TabIndex = 2;
        lblNereden.Text = "Nereden:";
        lblNereden.TextAlign = ContentAlignment.MiddleLeft;
        //
        // cmbNereden
        //
        cmbNereden.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbNereden.Margin = new Padding(3, 9, 12, 3);
        cmbNereden.Name = "cmbNereden";
        cmbNereden.Size = new Size(150, 25);
        cmbNereden.TabIndex = 3;
        cmbNereden.SelectedIndexChanged += Filtre_Changed;
        //
        // lblNereye
        //
        lblNereye.Name = "lblNereye";
        lblNereye.Size = new Size(58, 40);
        lblNereye.TabIndex = 4;
        lblNereye.Text = "Nereye:";
        lblNereye.TextAlign = ContentAlignment.MiddleLeft;
        //
        // cmbNereye
        //
        cmbNereye.DropDownStyle = ComboBoxStyle.DropDownList;
        cmbNereye.Margin = new Padding(3, 9, 12, 3);
        cmbNereye.Name = "cmbNereye";
        cmbNereye.Size = new Size(150, 25);
        cmbNereye.TabIndex = 5;
        cmbNereye.SelectedIndexChanged += Filtre_Changed;
        //
        // btnYenile
        //
        btnYenile.Name = "btnYenile";
        btnYenile.Size = new Size(90, 36);
        btnYenile.TabIndex = 6;
        btnYenile.Text = "Yenile";
        btnYenile.UseVisualStyleBackColor = true;
        btnYenile.Click += btnYenile_Click;
        //
        // lblSayi
        //
        lblSayi.ForeColor = Color.Gray;
        lblSayi.Margin = new Padding(12, 0, 3, 0);
        lblSayi.Name = "lblSayi";
        lblSayi.Size = new Size(120, 40);
        lblSayi.TabIndex = 7;
        lblSayi.TextAlign = ContentAlignment.MiddleLeft;
        //
        // dgvUcuslar
        //
        dgvUcuslar.Dock = DockStyle.Fill;
        dgvUcuslar.Name = "dgvUcuslar";
        dgvUcuslar.TabIndex = 1;
        dgvUcuslar.CellContentClick += dgvUcuslar_CellContentClick;
        //
        // UcUcuslar
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        Controls.Add(dgvUcuslar);
        Controls.Add(flpUst);
        Name = "UcUcuslar";
        Size = new Size(1100, 560);
        flpUst.ResumeLayout(false);
        ((System.ComponentModel.ISupportInitialize)dgvUcuslar).EndInit();
        ResumeLayout(false);
    }

    private FlowLayoutPanel flpUst;
    private Label lblGun;
    private DateTimePicker dtpGun;
    private Label lblNereden;
    private ComboBox cmbNereden;
    private Label lblNereye;
    private ComboBox cmbNereye;
    private Button btnYenile;
    private Label lblSayi;
    private DataGridView dgvUcuslar;
}
