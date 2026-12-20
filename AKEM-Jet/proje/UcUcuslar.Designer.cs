namespace proje
{
    partial class UcUcuslar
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
            btnBiletAl = new Button();
            dgvUcuslar = new DataGridView();
            ((System.ComponentModel.ISupportInitialize)dgvUcuslar).BeginInit();
            SuspendLayout();
            // 
            // btnBiletAl
            // 
            btnBiletAl.Dock = DockStyle.Top;
            btnBiletAl.Location = new Point(0, 0);
            btnBiletAl.Name = "btnBiletAl";
            btnBiletAl.Size = new Size(150, 23);
            btnBiletAl.TabIndex = 0;
            btnBiletAl.Text = "Bilet Al";
            btnBiletAl.UseVisualStyleBackColor = true;
            btnBiletAl.Click += btnBiletAl_Click;
            // 
            // dgvUcuslar
            // 
            dgvUcuslar.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.AutoSize;
            dgvUcuslar.Dock = DockStyle.Fill;
            dgvUcuslar.Location = new Point(0, 23);
            dgvUcuslar.Name = "dgvUcuslar";
            dgvUcuslar.Size = new Size(150, 127);
            dgvUcuslar.TabIndex = 1;
            // 
            // UcUcuslar
            // 
            AutoScaleDimensions = new SizeF(7F, 15F);
            AutoScaleMode = AutoScaleMode.Font;
            Controls.Add(dgvUcuslar);
            Controls.Add(btnBiletAl);
            Name = "UcUcuslar";
            ((System.ComponentModel.ISupportInitialize)dgvUcuslar).EndInit();
            ResumeLayout(false);
        }

        #endregion

        private Button btnBiletAl;
        private DataGridView dgvUcuslar;
    }
}
