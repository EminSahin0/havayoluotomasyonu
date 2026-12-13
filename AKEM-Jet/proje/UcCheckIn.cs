using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Data;
using System.Drawing;
using System.Text;
using System.Windows.Forms;

namespace proje
{
    public partial class UcCheckIn : UserControl
    {
        private Bilet? aktifBilet;
        private readonly List<(int Sira, Button Dugme)> koltuklar = new();

        private void KoltuklariGuncelle()
        {
            var bilet = aktifBilet;
            pnlKoltuklar.SuspendLayout();
            foreach (var (sira, dugme) in koltuklar)
            {
                bool business = bilet?.Paket == "Business";
                bool uygun = bilet is not null && (sira <= 2) == business;
                dugme.Visible = uygun;
                if (!uygun || bilet is null) continue;

                dugme.Top = pnlKoltuklar.AutoScrollPosition.Y + 8 + (sira - (business ? 1 : 3)) * 36;
                bool dolu = Bilet.Kayitlar.Any(b => !b.IptalEdildi && b != bilet &&
                    b.Sefer == bilet.Sefer && b.Koltuk == dugme.Text);
                dugme.Enabled = !dolu && !bilet.BoardingBasladi;
                dugme.UseVisualStyleBackColor = false;
                dugme.BackColor = dolu ? Color.Gainsboro
                    : bilet.Koltuk == dugme.Text ? EkranStili.Turuncu : Color.White;
            }
            pnlKoltuklar.ResumeLayout();
        }

        internal void BiletAramasiniAc()
        {
            var arama = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 38, Padding = new Padding(6) };
            var pnr = new TextBox { PlaceholderText = "PNR", Width = 140 };
            var bul = new Button { Text = "Bileti Bul", AutoSize = true };
            EkranStili.Dugme(bul);
            var bagaj = new NumericUpDown { Minimum = 0, Maximum = 32, DecimalPlaces = 1, Width = 66,
                AccessibleName = "Teslim edilen bagaj (kg)" };
            var bagajKaydet = new Button { Text = "Bagajı Kaydet", AutoSize = true };
            EkranStili.Dugme(bagajKaydet);
            bagajKaydet.Click += (_, _) =>
            {
                if (aktifBilet is not { Koltuk: not null, IptalEdildi: false, BoardingBasladi: false } bilet ||
                    EkEkranlar.KaraListe.Contains(bilet.KimlikNo))
                {
                    MessageBox.Show(this, "Bagaj kaydı için geçerli bir bilet ve koltuk seçin.");
                    return;
                }
                bilet.BagajKg = bagaj.Value;
                lblSeciliKoltuk.Text = $"Koltuk {bilet.Koltuk} • Bagaj {bilet.BagajKg:N1} kg • Fazla bagaj {bilet.FazlaBagajUcreti:N2} TL";
            };
            var kart = new Button { Text = "Biniş Kartı", AutoSize = true };
            EkranStili.Dugme(kart, anaIslem: false);
            kart.Click += (_, _) =>
            {
                if (aktifBilet is { Koltuk: not null, IptalEdildi: false } bilet &&
                    !EkEkranlar.KaraListe.Contains(bilet.KimlikNo))
                    BinisKarti.Goster(this, bilet);
                else
                    MessageBox.Show(this, "Önce geçerli bir bilet bulup koltuk seçin.");
            };
            BackColor = EkranStili.Krem;
            Padding = new Padding(12);
            lblSeciliKoltuk.ForeColor = EkranStili.Lacivert;
            pnr.TextChanged += (_, _) =>
            {
                aktifBilet = null;
                KoltuklariGuncelle();
                lblSeciliKoltuk.Text = "Koltuk seçmek için PNR bulun.";
            };
            bul.Click += (_, _) =>
            {
                aktifBilet = Bilet.Kayitlar.FirstOrDefault(b =>
                    string.Equals(b.Pnr, pnr.Text.Trim(), StringComparison.OrdinalIgnoreCase));
                if (aktifBilet is { } bilet && (bilet.IptalEdildi || EkEkranlar.KaraListe.Contains(bilet.KimlikNo)))
                {
                    aktifBilet = null;
                    KoltuklariGuncelle();
                    lblSeciliKoltuk.Text = "Bu bilet için check-in yapılamaz.";
                    return;
                }
                pnlKoltuklar.AutoScrollPosition = Point.Empty;
                KoltuklariGuncelle();
                bagaj.Value = aktifBilet?.BagajKg ?? 0;
                lblSeciliKoltuk.Text = aktifBilet is null
                    ? "Bilet bulunamadı."
                    : $"{aktifBilet.Yolcu} | {aktifBilet.Sefer} | {aktifBilet.Paket} | Koltuk: {aktifBilet.Koltuk ?? "Seçilmedi"}";
            };
            arama.Controls.Add(pnr);
            arama.Controls.Add(bul);
            arama.Controls.Add(new Label { Text = "Bagaj (kg)", AutoSize = true, Margin = new Padding(8, 6, 0, 0) });
            arama.Controls.Add(bagaj);
            arama.Controls.Add(bagajKaydet);
            arama.Controls.Add(kart);
            Controls.Add(arama);
            arama.SendToBack();
            lblSeciliKoltuk.AutoSize = false;
            lblSeciliKoltuk.Height = 24;
            KoltuklariGuncelle();
            lblSeciliKoltuk.Text = "Koltuk seçmek için PNR bulun.";
        }

        public UcCheckIn()
        {
            InitializeComponent();
            const string harfler = "ABCDEF";

            for (int sira = 1; sira <= 30; sira++)
            {
                for (int sutun = 0; sutun < harfler.Length; sutun++)
                {
                    var koltuk = new Button
                    {
                        Text = $"{sira}{harfler[sutun]}",
                        Width = 44,
                        Height = 32,
                        Left = 12 + sutun * 48 + (sutun >= 3 ? 24 : 0),
                        Top = 8 + (sira - 1) * 36
                    };

                    koltuk.Click += (_, _) =>
                    {
                        if (aktifBilet is null)
                        {
                            lblSeciliKoltuk.Text = "Önce biletin PNR kodunu bulun.";
                            return;
                        }

                        if (aktifBilet.IptalEdildi || EkEkranlar.KaraListe.Contains(aktifBilet.KimlikNo))
                        {
                            lblSeciliKoltuk.Text = "Bu bilet için check-in yapılamaz.";
                            return;
                        }

                        if (aktifBilet.BoardingBasladi)
                        {
                            lblSeciliKoltuk.Text = "Boarding başladığı için check-in kapalı.";
                            return;
                        }

                        if (Bilet.Kayitlar.Any(b => !b.IptalEdildi && b != aktifBilet &&
                            b.Sefer == aktifBilet.Sefer && b.Koltuk == koltuk.Text))
                        {
                            lblSeciliKoltuk.Text = $"Koltuk dolu: {koltuk.Text}";
                            return;
                        }

                        aktifBilet.Koltuk = koltuk.Text;
                        KoltuklariGuncelle();
                        lblSeciliKoltuk.Text = $"{aktifBilet.Yolcu} | Seçilen koltuk: {koltuk.Text}";
                    };

                    koltuklar.Add((sira, koltuk));
                    pnlKoltuklar.Controls.Add(koltuk);
                }
            }
        }
    }
}
