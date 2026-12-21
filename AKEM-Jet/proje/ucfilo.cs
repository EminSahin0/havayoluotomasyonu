using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Data;
using System.Drawing;
using System.Text;
using System.Windows.Forms;

namespace proje
{
    public partial class ucfilo : UserControl, IYenilenen
    {

        internal void DurumDuzenlemeyiAc()
        {
            var araclar = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 48, Padding = new Padding(6) };
            var durum = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 140, Margin = new Padding(3, 5, 8, 3) };
            durum.Items.AddRange(["Aktif", "Bakımda", "Hizmet dışı"]);
            durum.SelectedIndex = 0;
            var uygula = new Button
            {
                AutoSize = true,
                Height = 32,
                Text = "Durumu Güncelle",
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(230, 126, 34),
                ForeColor = Color.FromArgb(11, 37, 69),
                UseVisualStyleBackColor = false
            };
            uygula.FlatAppearance.BorderSize = 0;
            uygula.Click += (_, _) =>
            {
                if (dgvUcaklar.CurrentRow is not { } satir || durum.SelectedItem is not string yeniDurum ||
                    satir.Cells["KuyrukNo"].Value is not string kuyruk) return;
                string vtDurum = yeniDurum switch
                {
                    "Bakımda" => "Bakimda",
                    "Hizmet dışı" => "HizmetDisi",
                    _ => "Aktif"
                };
                // Veritabanı kuralı (ucak_aktif_kontrol): açık bakım, uçuşa engel arıza ya da süresi geçmiş
                // A/C-check varsa uçak Aktif yapılamaz; neden mesaj olarak gösterilir
                if (!Veritabani.Dene(this, () => Veritabani.Calistir("update ucak set durum = @durum where kuyruk_no = @kuyruk",
                        ("durum", vtDurum), ("kuyruk", kuyruk)))) return;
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
            // Visual Studio tasarım ekranında veritabanına bağlanma
            if (LicenseManager.UsageMode == LicenseUsageMode.Designtime) return;
            BackColor = Color.White;
            Padding = new Padding(14, 10, 14, 12);
            grpModeller.Height = 155;
            grpModeller.ForeColor = Color.FromArgb(11, 37, 69);
            grpucaklar.ForeColor = grpModeller.ForeColor;
            dgvUcaklar.ReadOnly = true;
            dgvUcaklar.AllowUserToAddRows = false;
            dgvUcaklar.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;

            dgvUcaklar.Columns.Add("KuyrukNo", "Kuyruk No");
            dgvUcaklar.Columns.Add("Model", "Model");
            dgvUcaklar.Columns.Add("Yil", "Üretim Yılı");
            dgvUcaklar.Columns.Add("Saat", "Uçuş Saati");
            dgvUcaklar.Columns.Add("Durum", "Durum");

            dgvUcaklar.Columns.Add("Ariza", "Arıza");
            dgvUcaklar.Columns["Ariza"]!.FillWeight = 150;
            dgvUcaklar.RowTemplate.Height = 26;
            Yenile();

            dgvModeller.ReadOnly = true;
            dgvModeller.AllowUserToAddRows = false;
            dgvModeller.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;

            dgvModeller.Columns.Add("Model", "Model");
            dgvModeller.Columns.Add("Marka", "Marka");
            dgvModeller.Columns.Add("Koltuk", "Koltuk (Business / Ekonomi)");
            dgvModeller.Columns.Add("Menzil", "Menzil (km)");
            dgvModeller.Columns.Add("Adet", "Uçak Sayısı");

            foreach (var satir in Veritabani.Oku("""
                select m.ad, mk.ad, m.business_koltuk || ' / ' || m.ekonomi_koltuk, m.menzil_km,
                       (select count(*) from ucak u where u.model_id = m.id)
                from ucak_model m
                join ucak_marka mk on mk.id = m.marka_id
                order by mk.ad, m.ad
                """))
                dgvModeller.Rows.Add(satir);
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

        // Açık arıza kaydı olan uçak ünlemle gösterilir: kırmızı uçuşa engel, sarı uçuşa engel değil
        public void Yenile()
        {
            var secili = dgvUcaklar.CurrentRow?.Cells["KuyrukNo"].Value;
            dgvUcaklar.Rows.Clear();
            foreach (var s in Veritabani.Oku("""
                select u.kuyruk_no, mk.ad || ' ' || m.ad, u.uretim_yili, round(u.toplam_ucus_saati)::int,
                       case u.durum when 'Bakimda' then 'Bakımda' when 'HizmetDisi' then 'Hizmet dışı' else 'Aktif' end,
                       a.adet::int, coalesce(a.engel, false), coalesce(a.liste, '')
                from ucak u
                join ucak_model m on m.id = u.model_id
                join ucak_marka mk on mk.id = m.marka_id
                cross join lateral (select count(*) as adet, bool_or(ucusa_engel) as engel,
                                           string_agg(bolum || ': ' || aciklama, E'\n' order by ucusa_engel desc, bildirim_zamani) as liste
                                    from ariza_kaydi where ucak_id = u.id and durum = 'Acik') a
                order by u.kuyruk_no
                """))
            {
                int adet = (int)s[5];
                bool engel = (bool)s[6];
                var satir = dgvUcaklar.Rows[dgvUcaklar.Rows.Add(s[0], s[1], s[2], s[3], s[4],
                    adet == 0 ? "-" : $"⚠ {adet} açık arıza" + (engel ? " (uçuşa engel)" : ""))];
                if (adet > 0)
                {
                    var hucre = satir.Cells["Ariza"];
                    hucre.Style.BackColor = engel ? EkranStili.Kirmizi : EkranStili.Sari;
                    hucre.Style.ForeColor = engel ? Color.FromArgb(178, 34, 34) : EkranStili.Lacivert;
                    hucre.ToolTipText = satir.Cells["KuyrukNo"].ToolTipText = (string)s[7];
                }
                if (Equals(s[0], secili)) dgvUcaklar.CurrentCell = satir.Cells[0];
            }
        }

        private void grpModeller_Enter(object sender, EventArgs e)
        {

        }
    }
}
