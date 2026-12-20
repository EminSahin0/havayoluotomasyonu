namespace proje
{
    partial class frmPanel
    {
        /// <summary>
        /// Required designer variable.
        /// </summary>
        private System.ComponentModel.IContainer components = null;

        /// <summary>
        /// Clean up any resources being used.
        /// </summary>
        /// <param name="disposing">true if managed resources should be disposed; otherwise, false.</param>
        protected override void Dispose(bool disposing)
        {
            if (disposing && (components != null))
            {
                components.Dispose();
            }
            base.Dispose(disposing);
        }

        #region Windows Form Designer generated code

        /// <summary>
        /// Required method for Designer support - do not modify
        /// the contents of this method with the code editor.
        /// </summary>
        private void InitializeComponent()
        {
            pnlust = new Panel();
            lblKarsilama = new Label();
            lblJet = new Label();
            btnCikis = new Button();
            label1 = new Label();
            tabana = new TabControl();
            tabPage1 = new TabPage();
            ucfilo1 = new ucfilo();
            tabPage2 = new TabPage();
            ucUcuslar1 = new UcUcuslar();
            tabPage3 = new TabPage();
            ucCheckIn1 = new UcCheckIn();
            pnlust.SuspendLayout();
            tabana.SuspendLayout();
            tabPage1.SuspendLayout();
            tabPage2.SuspendLayout();
            tabPage3.SuspendLayout();
            SuspendLayout();
            // 
            // pnlust
            // 
            pnlust.BackColor = Color.FromArgb(11, 37, 69);
            pnlust.Controls.Add(lblKarsilama);
            pnlust.Controls.Add(lblJet);
            pnlust.Controls.Add(btnCikis);
            pnlust.Controls.Add(label1);
            pnlust.Dock = DockStyle.Top;
            pnlust.Location = new Point(0, 0);
            pnlust.Name = "pnlust";
            pnlust.Size = new Size(800, 60);
            pnlust.TabIndex = 0;
            // 
            // lblKarsilama
            // 
            lblKarsilama.Anchor = AnchorStyles.Top | AnchorStyles.Left | AnchorStyles.Right;
            lblKarsilama.AutoEllipsis = true;
            lblKarsilama.Font = new Font("Segoe UI", 11F);
            lblKarsilama.ForeColor = Color.WhiteSmoke;
            lblKarsilama.Location = new Point(123, 13);
            lblKarsilama.Name = "lblKarsilama";
            lblKarsilama.Size = new Size(575, 28);
            lblKarsilama.TabIndex = 0;
            lblKarsilama.Text = "Hoş geldiniz...";
            lblKarsilama.TextAlign = ContentAlignment.MiddleLeft;
            lblKarsilama.Click += lblKarsilama_Click;
            // 
            // lblJet
            // 
            lblJet.AutoSize = true;
            lblJet.Font = new Font("Segoe UI", 13F, FontStyle.Bold);
            lblJet.ForeColor = Color.FromArgb(230, 126, 34);
            lblJet.Location = new Point(76, 15);
            lblJet.Name = "lblJet";
            lblJet.Size = new Size(37, 25);
            lblJet.TabIndex = 1;
            lblJet.Text = "Jet";
            // 
            // btnCikis
            // 
            btnCikis.Anchor = AnchorStyles.Top | AnchorStyles.Right;
            btnCikis.BackColor = Color.FromArgb(230, 126, 34);
            btnCikis.FlatAppearance.BorderSize = 0;
            btnCikis.FlatStyle = FlatStyle.Flat;
            btnCikis.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
            btnCikis.ForeColor = Color.FromArgb(11, 37, 69);
            btnCikis.Location = new Point(708, 10);
            btnCikis.Name = "btnCikis";
            btnCikis.Size = new Size(76, 36);
            btnCikis.TabIndex = 1;
            btnCikis.Text = "Çıkış";
            btnCikis.UseVisualStyleBackColor = false;
            btnCikis.Click += btnCikis_Click;
            // 
            // label1
            // 
            label1.AutoSize = true;
            label1.Font = new Font("Segoe UI", 13F, FontStyle.Bold);
            label1.ForeColor = Color.WhiteSmoke;
            label1.Location = new Point(15, 15);
            label1.Name = "label1";
            label1.Size = new Size(64, 25);
            label1.TabIndex = 0;
            label1.Text = "AKEM";
            // 
            // tabana
            // 
            tabana.Controls.Add(tabPage1);
            tabana.Controls.Add(tabPage2);
            tabana.Controls.Add(tabPage3);
            tabana.Dock = DockStyle.Fill;
            tabana.DrawMode = TabDrawMode.OwnerDrawFixed;
            tabana.Font = new Font("Segoe UI", 11F);
            tabana.ItemSize = new Size(126, 35);
            tabana.Location = new Point(0, 60);
            tabana.Name = "tabana";
            tabana.Padding = new Point(14, 5);
            tabana.SelectedIndex = 0;
            tabana.Size = new Size(800, 390);
            tabana.SizeMode = TabSizeMode.Fixed;
            tabana.TabIndex = 1;
            tabana.DrawItem += Tabana_DrawItem;
            // 
            // tabPage1
            // 
            tabPage1.Controls.Add(ucfilo1);
            tabPage1.Location = new Point(4, 39);
            tabPage1.Name = "tabPage1";
            tabPage1.Padding = new Padding(3);
            tabPage1.Size = new Size(792, 347);
            tabPage1.TabIndex = 0;
            tabPage1.Text = "Filo";
            tabPage1.UseVisualStyleBackColor = true;
            // 
            // ucfilo1
            // 
            ucfilo1.Dock = DockStyle.Fill;
            ucfilo1.Location = new Point(3, 3);
            ucfilo1.Name = "ucfilo1";
            ucfilo1.Size = new Size(786, 341);
            ucfilo1.TabIndex = 0;
            ucfilo1.Load += ucfilo1_Load;
            // 
            // tabPage2
            // 
            tabPage2.Controls.Add(ucUcuslar1);
            tabPage2.Location = new Point(4, 39);
            tabPage2.Name = "tabPage2";
            tabPage2.Padding = new Padding(3);
            tabPage2.Size = new Size(192, 57);
            tabPage2.TabIndex = 1;
            tabPage2.Text = "Seferler";
            tabPage2.UseVisualStyleBackColor = true;
            // 
            // ucUcuslar1
            // 
            ucUcuslar1.Dock = DockStyle.Fill;
            ucUcuslar1.Location = new Point(3, 3);
            ucUcuslar1.Name = "ucUcuslar1";
            ucUcuslar1.Size = new Size(186, 51);
            ucUcuslar1.TabIndex = 0;
            // 
            // tabPage3
            // 
            tabPage3.Controls.Add(ucCheckIn1);
            tabPage3.Location = new Point(4, 39);
            tabPage3.Name = "tabPage3";
            tabPage3.Size = new Size(192, 57);
            tabPage3.TabIndex = 2;
            tabPage3.Text = "Check-in";
            tabPage3.UseVisualStyleBackColor = true;
            // 
            // ucCheckIn1
            // 
            ucCheckIn1.Dock = DockStyle.Fill;
            ucCheckIn1.Location = new Point(0, 0);
            ucCheckIn1.Name = "ucCheckIn1";
            ucCheckIn1.Size = new Size(192, 57);
            ucCheckIn1.TabIndex = 0;
            // 
            // frmPanel
            // 
            AutoScaleDimensions = new SizeF(7F, 15F);
            AutoScaleMode = AutoScaleMode.Font;
            BackColor = Color.White;
            ClientSize = new Size(800, 450);
            Controls.Add(tabana);
            Controls.Add(pnlust);
            FormBorderStyle = FormBorderStyle.None;
            MinimumSize = new Size(800, 450);
            Name = "frmPanel";
            StartPosition = FormStartPosition.CenterScreen;
            Text = "AKEM Jet";
            pnlust.ResumeLayout(false);
            pnlust.PerformLayout();
            tabana.ResumeLayout(false);
            tabPage1.ResumeLayout(false);
            tabPage2.ResumeLayout(false);
            tabPage3.ResumeLayout(false);
            ResumeLayout(false);
        }

        #endregion

        private Panel pnlust;
        private Label label1;
        private Label lblJet;
        private Label lblKarsilama;
        private TabControl tabana;
        private TabPage tabPage1;
        private TabPage tabPage2;
        private TabPage tabPage3;
        private ucfilo ucfilo1;
        private UcUcuslar ucUcuslar1;
        private UcCheckIn ucCheckIn1;
        private Button btnCikis;
    }
}