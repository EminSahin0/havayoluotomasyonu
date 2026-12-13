namespace proje
{
    partial class FrmBiletAl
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
            lblAdSoyad = new Label();
            txtAdSoyad = new TextBox();
            btnBiletKes = new Button();
            btnVazgec = new Button();
            SuspendLayout();
            // 
            // lblAdSoyad
            // 
            lblAdSoyad.AutoSize = true;
            lblAdSoyad.Location = new Point(24, 24);
            lblAdSoyad.Name = "lblAdSoyad";
            lblAdSoyad.Size = new Size(57, 15);
            lblAdSoyad.TabIndex = 0;
            lblAdSoyad.Text = "Ad Soyad";
            lblAdSoyad.Click += lblAdSoyad_Click;
            // 
            // txtAdSoyad
            // 
            txtAdSoyad.Location = new Point(24, 49);
            txtAdSoyad.Name = "txtAdSoyad";
            txtAdSoyad.Size = new Size(309, 23);
            txtAdSoyad.TabIndex = 1;
            // 
            // btnBiletKes
            // 
            btnBiletKes.Location = new Point(198, 101);
            btnBiletKes.Name = "btnBiletKes";
            btnBiletKes.Size = new Size(135, 36);
            btnBiletKes.TabIndex = 2;
            btnBiletKes.Text = "Bileti Onayla";
            btnBiletKes.UseVisualStyleBackColor = true;
            btnBiletKes.Click += btnBiletKes_Click;
            // 
            // btnVazgec
            // 
            btnVazgec.DialogResult = DialogResult.Cancel;
            btnVazgec.Location = new Point(24, 101);
            btnVazgec.Name = "btnVazgec";
            btnVazgec.Size = new Size(135, 36);
            btnVazgec.TabIndex = 3;
            btnVazgec.Text = "Vazgeç";
            btnVazgec.UseVisualStyleBackColor = true;
            btnVazgec.Click += btnVazgec_Click;
            // 
            // FrmBiletAl
            // 
            AcceptButton = btnBiletKes;
            AutoScaleDimensions = new SizeF(7F, 15F);
            AutoScaleMode = AutoScaleMode.Font;
            CancelButton = btnVazgec;
            BackColor = Color.FromArgb(242, 237, 230);
            ClientSize = new Size(357, 161);
            Controls.Add(btnVazgec);
            Controls.Add(btnBiletKes);
            Controls.Add(txtAdSoyad);
            Controls.Add(lblAdSoyad);
            Name = "FrmBiletAl";
            StartPosition = FormStartPosition.CenterParent;
            Text = "FrmBiletAl";
            ResumeLayout(false);
            PerformLayout();
        }

        #endregion

        private Label lblAdSoyad;
        private TextBox txtAdSoyad;
        private Button btnBiletKes;
        private Button btnVazgec;
    }
}