namespace proje
{
    partial class ucfilo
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
            grpModeller = new GroupBox();
            dgvModeller = new DataGridView();
            grpucaklar = new GroupBox();
            dgvUcaklar = new DataGridView();
            grpModeller.SuspendLayout();
            ((System.ComponentModel.ISupportInitialize)dgvModeller).BeginInit();
            grpucaklar.SuspendLayout();
            ((System.ComponentModel.ISupportInitialize)dgvUcaklar).BeginInit();
            SuspendLayout();
            // 
            // grpModeller
            // 
            grpModeller.Controls.Add(dgvModeller);
            grpModeller.Dock = DockStyle.Top;
            grpModeller.Location = new Point(0, 0);
            grpModeller.Name = "grpModeller";
            grpModeller.Size = new Size(780, 230);
            grpModeller.TabIndex = 0;
            grpModeller.TabStop = false;
            grpModeller.Text = "Modeller";
            grpModeller.Enter += grpModeller_Enter;
            // 
            // dgvModeller
            // 
            dgvModeller.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.AutoSize;
            dgvModeller.Dock = DockStyle.Fill;
            dgvModeller.Location = new Point(3, 19);
            dgvModeller.Name = "dgvModeller";
            dgvModeller.Size = new Size(774, 208);
            dgvModeller.TabIndex = 1;
            // 
            // grpucaklar
            // 
            grpucaklar.Controls.Add(dgvUcaklar);
            grpucaklar.Dock = DockStyle.Fill;
            grpucaklar.Location = new Point(0, 230);
            grpucaklar.Name = "grpucaklar";
            grpucaklar.Size = new Size(780, 130);
            grpucaklar.TabIndex = 0;
            grpucaklar.TabStop = false;
            grpucaklar.Text = "Uçaklar";
            // 
            // dgvUcaklar
            // 
            dgvUcaklar.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.AutoSize;
            dgvUcaklar.Dock = DockStyle.Fill;
            dgvUcaklar.Location = new Point(3, 19);
            dgvUcaklar.Name = "dgvUcaklar";
            dgvUcaklar.Size = new Size(774, 108);
            dgvUcaklar.TabIndex = 0;
            // 
            // ucfilo
            // 
            AutoScaleDimensions = new SizeF(7F, 15F);
            AutoScaleMode = AutoScaleMode.Font;
            Controls.Add(grpucaklar);
            Controls.Add(grpModeller);
            Name = "ucfilo";
            Size = new Size(780, 360);
            grpModeller.ResumeLayout(false);
            ((System.ComponentModel.ISupportInitialize)dgvModeller).EndInit();
            grpucaklar.ResumeLayout(false);
            ((System.ComponentModel.ISupportInitialize)dgvUcaklar).EndInit();
            ResumeLayout(false);
        }

        #endregion

        private GroupBox grpModeller;
        private DataGridView dgvModeller;
        private GroupBox grpucaklar;
        private DataGridView dgvUcaklar;
    }
}
