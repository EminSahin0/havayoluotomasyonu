namespace havayoluotomasyonu.Forms;

partial class FrmPanel
{
    private System.ComponentModel.IContainer components = null;

    protected override void Dispose(bool disposing)
    {
        if (disposing && (components != null)) components.Dispose();
        base.Dispose(disposing);
    }

    private void InitializeComponent()
    {
        pnlUst = new Panel();
        lblHosgeldin = new Label();
        btnCikis = new Button();
        tabAna = new TabControl();
        pnlUst.SuspendLayout();
        SuspendLayout();
        //
        // pnlUst
        //
        pnlUst.BackColor = Color.FromArgb(11, 37, 69);
        pnlUst.Controls.Add(lblHosgeldin);
        pnlUst.Controls.Add(btnCikis);
        pnlUst.Dock = DockStyle.Top;
        pnlUst.Location = new Point(0, 0);
        pnlUst.Name = "pnlUst";
        pnlUst.Padding = new Padding(190, 12, 12, 12);
        pnlUst.Size = new Size(1184, 60);
        pnlUst.TabIndex = 0;
        pnlUst.Paint += pnlUst_Paint;
        //
        // lblHosgeldin
        //
        lblHosgeldin.Dock = DockStyle.Fill;
        lblHosgeldin.Font = new Font("Segoe UI", 11F, FontStyle.Bold);
        lblHosgeldin.ForeColor = Color.White;
        lblHosgeldin.Name = "lblHosgeldin";
        lblHosgeldin.TabIndex = 0;
        lblHosgeldin.Text = "Hoş geldiniz";
        lblHosgeldin.TextAlign = ContentAlignment.MiddleLeft;
        //
        // btnCikis
        //
        btnCikis.BackColor = Color.FromArgb(230, 126, 34);
        btnCikis.Dock = DockStyle.Right;
        btnCikis.FlatAppearance.BorderSize = 0;
        btnCikis.FlatStyle = FlatStyle.Flat;
        btnCikis.Font = new Font("Segoe UI", 9.5F, FontStyle.Bold);
        btnCikis.ForeColor = Color.White;
        btnCikis.Name = "btnCikis";
        btnCikis.Size = new Size(110, 36);
        btnCikis.TabIndex = 1;
        btnCikis.Text = "Çıkış Yap";
        btnCikis.UseVisualStyleBackColor = false;
        btnCikis.Click += btnCikis_Click;
        //
        // tabAna (sekmeler yetkiye göre kodda eklenir)
        //
        tabAna.Dock = DockStyle.Fill;
        tabAna.Font = new Font("Segoe UI", 10F);
        tabAna.Location = new Point(0, 60);
        tabAna.Name = "tabAna";
        tabAna.Padding = new Point(14, 6);
        tabAna.SelectedIndex = 0;
        tabAna.Size = new Size(1184, 641);
        tabAna.TabIndex = 1;
        tabAna.SelectedIndexChanged += tabAna_SelectedIndexChanged;
        //
        // FrmPanel
        //
        AutoScaleDimensions = new SizeF(7F, 15F);
        AutoScaleMode = AutoScaleMode.Font;
        ClientSize = new Size(1184, 701);
        Controls.Add(tabAna);
        Controls.Add(pnlUst);
        MinimumSize = new Size(1000, 640);
        Name = "FrmPanel";
        StartPosition = FormStartPosition.CenterScreen;
        Text = "AKEM Jet";
        Load += FrmPanel_Load;
        pnlUst.ResumeLayout(false);
        ResumeLayout(false);
    }

    private Panel pnlUst;
    private Label lblHosgeldin;
    private Button btnCikis;
    private TabControl tabAna;
}
