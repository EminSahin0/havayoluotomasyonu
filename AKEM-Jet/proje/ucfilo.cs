using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Data;
using System.Drawing;
using System.Text;
using System.Windows.Forms;

namespace proje
{
    public partial class ucfilo : UserControl
    {
        internal static readonly Dictionary<string, string> Durumlar = new();

        internal void DurumDuzenlemeyiAc()
        {
            var araclar = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 48, Padding = new Padding(6) };
            var durum = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 140, Margin = new Padding(3, 5, 8, 3) };
            durum.Items.AddRange(["Aktif", "Bakımda", "Hizmet dışı"]);
            durum.SelectedIndex = 0;
            var uygula = new Button
            {
                AutoSize = true, Height = 32, Text = "Durumu Güncelle",
                FlatStyle = FlatStyle.Flat, BackColor = Color.FromArgb(230, 126, 34),
                ForeColor = Color.FromArgb(11, 37, 69), UseVisualStyleBackColor = false
            };
            uygula.FlatAppearance.BorderSize = 0;
            uygula.Click += (_, _) =>
            {
                if (dgvUcaklar.CurrentRow is not { } satir || durum.SelectedItem is not string yeniDurum ||
                    satir.Cells["KuyrukNo"].Value is not string kuyruk) return;
                Durumlar[kuyruk] = yeniDurum;
                satir.Cells["Durum"].Value = yeniDurum;
            };
            araclar.Controls.Add(durum);
            araclar.Controls.Add(uygula);
            grpucaklar.Controls.Add(araclar);
            dgvUcaklar.BringToFront();
        }

        public ucfilo()
        {
            InitializeComponent();
            BackColor = Color.White;
            Padding = new Padding(14, 10, 14, 12);
            grpModeller.Height = 132;
            grpModeller.ForeColor = Color.FromArgb(11, 37, 69);
            grpucaklar.ForeColor = grpModeller.ForeColor;
            dgvUcaklar.ReadOnly = true;
            dgvUcaklar.AllowUserToAddRows = false;
            dgvUcaklar.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;

            dgvUcaklar.Columns.Add("KuyrukNo", "Kuyruk No");
            dgvUcaklar.Columns.Add("Model", "Model");
            dgvUcaklar.Columns.Add("Durum", "Durum");

            dgvUcaklar.Rows.Add("TC-AKA", "Airbus A320neo", Durumlar.GetValueOrDefault("TC-AKA", "Aktif"));
            dgvUcaklar.Rows.Add("TC-AKE", "Boeing 737-800", Durumlar.GetValueOrDefault("TC-AKE", "Bakımda"));
            dgvModeller.ReadOnly = true;
            dgvModeller.AllowUserToAddRows = false;
            dgvModeller.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;

            dgvModeller.Columns.Add("Model", "Model");

            dgvModeller.Rows.Add("Airbus A320neo");
            dgvModeller.Rows.Add("Boeing 737-800");
            foreach (DataGridView tablo in new[] { dgvModeller, dgvUcaklar })
            {
                tablo.BackgroundColor = Color.FromArgb(242, 237, 230);
                tablo.BorderStyle = BorderStyle.None;
                tablo.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
                tablo.GridColor = Color.FromArgb(220, 225, 231);
                tablo.RowHeadersVisible = false;
                tablo.AllowUserToResizeRows = false;
                tablo.AllowUserToResizeColumns = false;
                tablo.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;
                foreach (DataGridViewRow satir in tablo.Rows)
                    satir.Height = 26;
                tablo.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
                tablo.EnableHeadersVisualStyles = false;
                tablo.ColumnHeadersDefaultCellStyle.BackColor = Color.FromArgb(27, 46, 75);
                tablo.ColumnHeadersDefaultCellStyle.ForeColor = Color.FromArgb(242, 237, 230);
                tablo.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(183, 199, 217);
                tablo.DefaultCellStyle.SelectionBackColor = Color.FromArgb(230, 126, 34);
                tablo.DefaultCellStyle.SelectionForeColor = Color.FromArgb(11, 37, 69);

                tablo.ColumnHeadersDefaultCellStyle.SelectionBackColor = Color.FromArgb(27, 46, 75);
                tablo.ColumnHeadersDefaultCellStyle.SelectionForeColor = Color.FromArgb(242, 237, 230);
            }
        }
    }
}
