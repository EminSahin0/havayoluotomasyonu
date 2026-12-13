namespace proje
{
    partial class UcCheckIn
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

        #region Component Designer generated code

        /// <summary> 
        /// Required method for Designer support - do not modify 
        /// the contents of this method with the code editor.
        /// </summary>
        private void InitializeComponent()
        {
            lblSeciliKoltuk = new Label();
            pnlKoltuklar = new Panel();
            SuspendLayout();
            // 
            // lblSeciliKoltuk
            // 
            lblSeciliKoltuk.AutoSize = true;
            lblSeciliKoltuk.Dock = DockStyle.Top;
            lblSeciliKoltuk.Location = new Point(0, 0);
            lblSeciliKoltuk.Name = "lblSeciliKoltuk";
            lblSeciliKoltuk.Size = new Size(72, 15);
            lblSeciliKoltuk.TabIndex = 0;
            lblSeciliKoltuk.Text = "Koltuk Seçin";
            // 
            // pnlKoltuklar
            // 
            pnlKoltuklar.AutoScroll = true;
            pnlKoltuklar.Dock = DockStyle.Fill;
            pnlKoltuklar.Location = new Point(0, 15);
            pnlKoltuklar.Name = "pnlKoltuklar";
            pnlKoltuklar.Size = new Size(150, 135);
            pnlKoltuklar.TabIndex = 1;
            // 
            // UcCheckIn
            // 
            AutoScaleDimensions = new SizeF(7F, 15F);
            AutoScaleMode = AutoScaleMode.Font;
            Controls.Add(pnlKoltuklar);
            Controls.Add(lblSeciliKoltuk);
            Name = "UcCheckIn";
            ResumeLayout(false);
            PerformLayout();
        }

        #endregion

        private Label lblSeciliKoltuk;
        private Panel pnlKoltuklar;
    }
}
