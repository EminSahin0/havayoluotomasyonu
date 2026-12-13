namespace proje;

partial class FrmMusteri
{
    private Panel ustBant;
    private Label baslik;
    private Label jet;
    private Label karsilama;
    private Button cikis;
    private TabControl sekmeler;
    private TabPage ucusAra;
    private TabPage biletlerim;
    private UcUcuslar ucuslar;
    private DataGridView biletTablosu;

    private void InitializeComponent()
    {
        ustBant = new Panel();
        baslik = new Label();
        jet = new Label();
        karsilama = new Label();
        cikis = new Button();
        sekmeler = new TabControl();
        ucusAra = new TabPage();
        biletlerim = new TabPage();
        ucuslar = new UcUcuslar();
        biletTablosu = new DataGridView();
        ((System.ComponentModel.ISupportInitialize)biletTablosu).BeginInit();
        SuspendLayout();

        ustBant.Dock = DockStyle.Top;
        ustBant.Height = 60;
        ustBant.Size = new Size(800, 60);
        ustBant.BackColor = Color.FromArgb(11, 37, 69);
        baslik.Text = "AKEM";
        baslik.AutoSize = true;
        baslik.Location = new Point(15, 15);
        baslik.Font = new Font("Segoe UI", 13F, FontStyle.Bold);
        baslik.ForeColor = Color.WhiteSmoke;
        jet.Text = "Jet";
        jet.AutoSize = true;
        jet.Location = new Point(76, 15);
        jet.Font = new Font("Segoe UI", 13F, FontStyle.Bold);
        jet.ForeColor = Color.FromArgb(230, 126, 34);
        karsilama.Text = "Hoş geldiniz...";
        karsilama.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
        karsilama.AutoEllipsis = true;
        karsilama.Location = new Point(123, 13);
        karsilama.Size = new Size(575, 28);
        karsilama.TextAlign = ContentAlignment.MiddleLeft;
        karsilama.Font = new Font("Segoe UI", 11F);
        karsilama.ForeColor = Color.WhiteSmoke;
        cikis.Text = "Çıkış";
        cikis.Anchor = AnchorStyles.Top | AnchorStyles.Right;
        cikis.Location = new Point(708, 10);
        cikis.Size = new Size(76, 36);
        cikis.FlatStyle = FlatStyle.Flat;
        cikis.FlatAppearance.BorderSize = 0;
        cikis.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
        cikis.BackColor = Color.FromArgb(230, 126, 34);
        cikis.ForeColor = Color.FromArgb(11, 37, 69);
        cikis.UseVisualStyleBackColor = false;
        cikis.Click += Cikis_Click;
        ustBant.Controls.Add(baslik);
        ustBant.Controls.Add(jet);
        ustBant.Controls.Add(karsilama);
        ustBant.Controls.Add(cikis);

        sekmeler.Dock = DockStyle.Fill;
        sekmeler.Font = new Font("Segoe UI", 11F);
        sekmeler.SizeMode = TabSizeMode.Fixed;
        sekmeler.ItemSize = new Size(126, 35);
        sekmeler.DrawMode = TabDrawMode.OwnerDrawFixed;
        sekmeler.DrawItem += frmPanel.Tabana_DrawItem;
        ucusAra.Text = "Uçuş Ara";
        biletlerim.Text = "Biletlerim";
        ucuslar.Dock = DockStyle.Fill;
        ucusAra.Controls.Add(ucuslar);
        biletTablosu.Dock = DockStyle.Fill;
        biletTablosu.ReadOnly = true;
        biletTablosu.AllowUserToResizeRows = false;
        biletTablosu.AllowUserToResizeColumns = false;
        biletTablosu.RowTemplate.Height = 26;
        biletTablosu.BorderStyle = BorderStyle.None;
        biletTablosu.EnableHeadersVisualStyles = false;
        biletTablosu.ColumnHeadersDefaultCellStyle.BackColor = Color.FromArgb(11, 37, 69);
        biletTablosu.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        biletlerim.Padding = new Padding(16);
        biletTablosu.AllowUserToAddRows = false;
        biletTablosu.RowHeadersVisible = false;
        biletTablosu.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
        biletTablosu.BackgroundColor = Color.FromArgb(242, 237, 230);
        biletlerim.Controls.Add(biletTablosu);
        sekmeler.Controls.Add(ucusAra);
        sekmeler.Controls.Add(biletlerim);

        Controls.Add(sekmeler);
        Controls.Add(ustBant);
        FormBorderStyle = FormBorderStyle.None;
        BackColor = Color.White;
        ClientSize = new Size(800, 460);
        StartPosition = FormStartPosition.CenterScreen;
        Text = "AKEM Jet - Müşteri";
        ((System.ComponentModel.ISupportInitialize)biletTablosu).EndInit();
        ResumeLayout(false);
    }
}
