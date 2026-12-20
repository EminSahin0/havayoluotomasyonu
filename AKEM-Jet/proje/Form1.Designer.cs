namespace proje
{
    partial class Form1
    {
        /// <summary>
        ///  Required designer variable.
        /// </summary>
        private System.ComponentModel.IContainer components = null;

        /// <summary>
        ///  Clean up any resources being used.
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
        ///  Required method for Designer support - do not modify
        ///  the contents of this method with the code editor.
        /// </summary>
        private void InitializeComponent()
        {
            panel = new Panel();
            baslik = new Label();
            lblJet = new Label();
            btnKapat = new Button();
            lblkullaniciadi = new Label();
            txtkullaniciadi = new TextBox();
            lblSifre = new Label();
            txtsifre = new TextBox();
            btnGiris = new Button();
            lblhata = new Label();
            panel.SuspendLayout();
            SuspendLayout();
            // 
            // panel
            // 
            panel.BackColor = Color.FromArgb(11, 37, 69);
            panel.Controls.Add(baslik);
            panel.Controls.Add(lblJet);
            panel.Controls.Add(btnKapat);
            panel.Dock = DockStyle.Top;
            panel.Location = new Point(0, 0);
            panel.Name = "panel";
            panel.Size = new Size(360, 94);
            panel.TabIndex = 0;
            panel.Paint += panel_Paint;
            // 
            // baslik
            // 
            baslik.AutoSize = true;
            baslik.BackColor = Color.FromArgb(11, 37, 69);
            baslik.Font = new Font("Segoe UI", 18F, FontStyle.Bold);
            baslik.ForeColor = Color.White;
            baslik.Location = new Point(89, 27);
            baslik.Name = "baslik";
            baslik.Size = new Size(83, 32);
            baslik.TabIndex = 0;
            baslik.Text = "AKEM";
            baslik.Click += baslik_Click;
            // 
            // lblJet
            // 
            lblJet.AutoSize = true;
            lblJet.Font = new Font("Segoe UI", 18F, FontStyle.Bold);
            lblJet.ForeColor = Color.FromArgb(230, 126, 34);
            lblJet.Location = new Point(178, 27);
            lblJet.Name = "lblJet";
            lblJet.Size = new Size(47, 32);
            lblJet.TabIndex = 1;
            lblJet.Text = "Jet";
            // 
            // btnKapat
            // 
            btnKapat.AccessibleName = "Pencereyi kapat";
            btnKapat.DialogResult = DialogResult.Cancel;
            btnKapat.FlatAppearance.BorderSize = 0;
            btnKapat.FlatAppearance.MouseOverBackColor = Color.FromArgb(177, 83, 15);
            btnKapat.FlatStyle = FlatStyle.Flat;
            btnKapat.Font = new Font("Segoe UI", 13F);
            btnKapat.ForeColor = Color.White;
            btnKapat.Location = new Point(310, 12);
            btnKapat.Name = "btnKapat";
            btnKapat.Size = new Size(36, 34);
            btnKapat.TabIndex = 0;
            btnKapat.Text = "×";
            // 
            // lblkullaniciadi
            // 
            lblkullaniciadi.AutoSize = true;
            lblkullaniciadi.ForeColor = Color.FromArgb(11, 37, 69);
            lblkullaniciadi.Location = new Point(27, 119);
            lblkullaniciadi.Name = "lblkullaniciadi";
            lblkullaniciadi.Size = new Size(73, 15);
            lblkullaniciadi.TabIndex = 1;
            lblkullaniciadi.Text = "Kullanıcı Adı";
            // 
            // txtkullaniciadi
            // 
            txtkullaniciadi.Font = new Font("Segoe UI", 11F);
            txtkullaniciadi.Location = new Point(27, 143);
            txtkullaniciadi.Name = "txtkullaniciadi";
            txtkullaniciadi.Size = new Size(306, 27);
            txtkullaniciadi.TabIndex = 2;
            // 
            // lblSifre
            // 
            lblSifre.AutoSize = true;
            lblSifre.Location = new Point(27, 187);
            lblSifre.Name = "lblSifre";
            lblSifre.Size = new Size(30, 15);
            lblSifre.TabIndex = 3;
            lblSifre.Text = "Şifre";
            // 
            // txtsifre
            // 
            txtsifre.Font = new Font("Segoe UI", 11F);
            txtsifre.Location = new Point(27, 211);
            txtsifre.Name = "txtsifre";
            txtsifre.Size = new Size(306, 27);
            txtsifre.TabIndex = 4;
            txtsifre.UseSystemPasswordChar = true;
            // 
            // btnGiris
            // 
            btnGiris.BackColor = Color.FromArgb(230, 126, 34);
            btnGiris.FlatAppearance.BorderSize = 0;
            btnGiris.FlatStyle = FlatStyle.Flat;
            btnGiris.Font = new Font("Segoe UI", 10F, FontStyle.Bold);
            btnGiris.ForeColor = Color.FromArgb(11, 37, 69);
            btnGiris.Location = new Point(27, 280);
            btnGiris.Name = "btnGiris";
            btnGiris.Size = new Size(306, 42);
            btnGiris.TabIndex = 5;
            btnGiris.Text = "Giriş Yap";
            btnGiris.UseVisualStyleBackColor = false;
            btnGiris.Click += btnGiris_Click;
            // 
            // lblhata
            // 
            lblhata.AutoSize = true;
            lblhata.ForeColor = Color.FromArgb(192, 57, 43);
            lblhata.Location = new Point(27, 249);
            lblhata.Name = "lblhata";
            lblhata.Size = new Size(0, 15);
            lblhata.TabIndex = 6;
            // 
            // Form1
            // 
            AcceptButton = btnGiris;
            AutoScaleDimensions = new SizeF(7F, 15F);
            AutoScaleMode = AutoScaleMode.Font;
            BackColor = Color.FromArgb(242, 237, 230);
            CancelButton = btnKapat;
            ClientSize = new Size(360, 349);
            Controls.Add(lblhata);
            Controls.Add(btnGiris);
            Controls.Add(txtsifre);
            Controls.Add(lblSifre);
            Controls.Add(txtkullaniciadi);
            Controls.Add(lblkullaniciadi);
            Controls.Add(panel);
            FormBorderStyle = FormBorderStyle.None;
            Name = "Form1";
            StartPosition = FormStartPosition.CenterScreen;
            Text = "AKEM Jet Giriş";
            Load += Form1_Load_1;
            panel.ResumeLayout(false);
            panel.PerformLayout();
            ResumeLayout(false);
            PerformLayout();
        }

        #endregion

        private Panel panel;
        private Label baslik;
        private Label lblJet;
        private Button btnKapat;
        private Label lblkullaniciadi;
        private TextBox txtkullaniciadi;
        private Label lblSifre;
        private TextBox txtsifre;
        private Button btnGiris;
        private Label lblhata;
    }
}
