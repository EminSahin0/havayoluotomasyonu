using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Data;
using System.Drawing;
using System.Text;
using System.Windows.Forms;

namespace proje
{
    public partial class frmPanel : Form
    {
        private Action<TabPage>? sayfaGoster;
        public bool CikisYapildi { get; private set; }
        public frmPanel()

        {
            InitializeComponent();
        }

        internal frmPanel(Hesap hesap) : this()
        {
            lblKarsilama.Text = $"Hoş geldiniz, {hesap.AdSoyad}";
            ClientSize = new Size(1100, 680);
            var benimSayfam = new TabPage("Benim Sayfam");
            tabana.TabPages.Insert(0, benimSayfam);

            bool yonetici = hesap.Tur == HesapTuru.Admin;
            bool operasyon = hesap.Departman == "Uçuş Operasyonları";
            bool satis = hesap.Departman == "Satış";
            if (!(yonetici || operasyon)) tabana.TabPages.Remove(tabPage1);
            if (!(yonetici || operasyon || satis)) tabana.TabPages.Remove(tabPage2);
            bool havalimani = hesap.Departman == "Havalimanı";
            if (satis || havalimani)
                ucCheckIn1.BiletAramasiniAc();
            else
                tabana.TabPages.Remove(tabPage3);
            if (satis)
            {
                tabPage2.Text = "Uçuşlar";
                var yolcuIslemleri = new TabPage("Yolcu İşlemleri");
                yolcuIslemleri.Controls.Add(new UcYolcuIslemleri { Dock = DockStyle.Fill });
                tabana.TabPages.Add(yolcuIslemleri);
            }
            ucUcuslar1.SatisiAyarla(satis);
            if (havalimani)
            {
                var boarding = new TabPage("Boarding");
                boarding.Controls.Add(new UcBoarding { Dock = DockStyle.Fill });
                tabana.TabPages.Add(boarding);
            }

            if (yonetici || operasyon)
            {
                var kontrol = new TabPage("Operasyon Kontrol");
                kontrol.Controls.Add(new UcOperasyon(operasyon) { Dock = DockStyle.Fill });
                tabana.TabPages.Add(kontrol);
            }
            if (yonetici)
            {
                tabana.TabPages.Insert(1, YonetimSekmeleri.GenelBakis());
                tabana.TabPages.Add(YonetimSekmeleri.Calisanlar(sefAtayabilir: true, ekleyebilir: false));
                ucfilo1.DurumDuzenlemeyiAc();
            }
            if (hesap.Departman == "İnsan Kaynakları")
                tabana.TabPages.Add(YonetimSekmeleri.Calisanlar(sefAtayabilir: false, ekleyebilir: true));

            EkEkranlar.Ekle(tabana, hesap);
            BenimSayfamiHazirla(benimSayfam, hesap);
            tabana.SelectedTab = benimSayfam;
            sayfaGoster = PanelGezinme.Uygula(this, pnlust, tabana);
        }

        private void BenimSayfamiHazirla(TabPage sayfa, Hesap hesap)
        {
            var icerik = new Panel
            {
                Dock = DockStyle.Fill,
                Padding = new Padding(16, 12, 16, 12),
                BackColor = Color.FromArgb(242, 237, 230)
            };
            var kisayollar = new FlowLayoutPanel
            {
                Dock = DockStyle.Fill,
                WrapContents = true
            };
            foreach (TabPage hedef in tabana.TabPages)
            {
                if (hedef == sayfa) continue;
                var dugme = new Button
                {
                    Text = hedef.Text,
                    Size = new Size(176, 38),
                    Margin = new Padding(0, 0, 8, 8),
                    FlatStyle = FlatStyle.Flat,
                    BackColor = Color.White,
                    ForeColor = Color.FromArgb(11, 37, 69),
                    UseVisualStyleBackColor = false
                };
                dugme.FlatAppearance.BorderColor = Color.FromArgb(183, 199, 217);
                dugme.Click += (_, _) => sayfaGoster?.Invoke(hedef);
                kisayollar.Controls.Add(dugme);
            }

            var profil = new Panel { Dock = DockStyle.Top, Height = 72, BackColor = Color.FromArgb(11, 37, 69) };
            profil.Controls.Add(new Label
            {
                AutoSize = true,
                Location = new Point(16, 8),
                Text = hesap.AdSoyad,
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 17F, FontStyle.Bold)
            });
            profil.Controls.Add(new Label
            {
                AutoSize = true,
                Location = new Point(18, 42),
                ForeColor = Color.FromArgb(183, 199, 217),
                Text = hesap.Sef ? $"{hesap.Departman} • Departman şefi" : hesap.Departman
            });
            if (kisayollar.Controls.Count > 0)
            {
                var baslik = new Label
                {
                    Text = "Hızlı Erişim",
                    Dock = DockStyle.Top,
                    Height = 34,
                    TextAlign = ContentAlignment.MiddleLeft,
                    ForeColor = Color.FromArgb(11, 37, 69),
                    Font = new Font("Segoe UI", 12F, FontStyle.Bold)
                };
                icerik.Controls.Add(kisayollar);
                icerik.Controls.Add(baslik);
            }
            else
            {
                kisayollar.Dispose();
            }

            // Sayfa her açıldığında yenilenir: admin gelir onaylarını, uçucu personel kendi uyarılarını görür
            if (hesap.Tur == HesapTuru.Admin)
            {
                var onay = new UcGelirOnay(hesap, kararVerebilir: true) { Dock = DockStyle.Top };
                icerik.Controls.Add(onay);
                sayfa.Tag = (Action)onay.Yenile;
            }
            else if (hesap.Departman is "Uçuş Ekibi" or "Kabin Ekibi")
            {
                var uyarilar = new Panel { Dock = DockStyle.Top };
                icerik.Controls.Add(uyarilar);
                sayfa.Tag = (Action)(() => UyarilariGoster(uyarilar, hesap));
            }

            icerik.Controls.Add(profil);
            sayfa.Controls.Add(icerik);
        }

        // Sağlık raporu / sertifika bitişi ve FTL sınırına yaklaşma uyarıları (veritabanı: ucucu_uyarilari)
        private static void UyarilariGoster(Panel alan, Hesap hesap)
        {
            foreach (Control eski in alan.Controls.Cast<Control>().ToArray()) eski.Dispose();
            var uyarilar = Veritabani.Oku("select seviye, mesaj from ucucu_uyarilari(@c) order by seviye, mesaj desc", ("c", hesap.CalisanId));
            foreach (var u in uyarilar)
                alan.Controls.Add(new Label
                {
                    Text = "⚠  " + u[1], Dock = DockStyle.Top, Height = 36, Padding = new Padding(12, 0, 0, 0),
                    TextAlign = ContentAlignment.MiddleLeft, ForeColor = EkranStili.Lacivert,
                    Font = new Font("Segoe UI", 10.5F, FontStyle.Bold),
                    BackColor = (int)u[0] == 2 ? EkranStili.Kirmizi : EkranStili.Sari
                });
            alan.Height = 36 * uyarilar.Count;
        }

        internal static void Tabana_DrawItem(object? sender, DrawItemEventArgs e)
        {
            if (sender is not TabControl tabana || e.Index < 0 || e.Index >= tabana.TabPages.Count)
                return;

            bool secili = e.Index == tabana.SelectedIndex;
            using var zemin = new SolidBrush(secili ? Color.White : Color.FromArgb(235, 239, 244));
            e.Graphics.FillRectangle(zemin, e.Bounds);
            TextRenderer.DrawText(e.Graphics, tabana.TabPages[e.Index].Text, tabana.Font,
                e.Bounds, secili ? Color.FromArgb(11, 37, 69) : Color.FromArgb(72, 87, 106),
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPrefix);
            e.DrawFocusRectangle();
        }

        private void btnCikis_Click(object sender, EventArgs e)
        {
            CikisYapildi = true;
            Close();
        }

        private void ucfilo1_Load(object sender, EventArgs e)
        {

        }

        private void lblKarsilama_Click(object sender, EventArgs e)
        {

        }
    }
}
