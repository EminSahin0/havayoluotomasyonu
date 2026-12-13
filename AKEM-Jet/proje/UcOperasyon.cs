namespace proje;

internal sealed class UcOperasyon : UserControl
{
    public UcOperasyon(bool duzenleyebilir)
    {
        var sefer = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 170 };
        sefer.Items.AddRange(EkEkranlar.Seferler.Select(ucus => (object)ucus.No).ToArray());
        sefer.SelectedIndex = 0;
        var durum = new Label { AutoSize = true, ForeColor = EkranStili.Lacivert };
        var dakika = new NumericUpDown { Minimum = 0, Maximum = 1440, Width = 85 };
        var alan = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, Padding = new Padding(18), BackColor = EkranStili.Krem,
            FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true
        };
        alan.Controls.Add(new Label { Text = "Sefer", AutoSize = true });
        alan.Controls.Add(sefer);
        alan.Controls.Add(durum);
        Action? ekraniYenile = null;
        string Kod() => (string)sefer.SelectedItem!;
        var baslat = Dugme("Boarding Başlat", () => Bilet.BoardingSeferleri.Add(Kod()));
        var kalkis = Dugme("Kalkışı Kaydet", () => EkEkranlar.KalkanSeferler.Add(Kod()));
        var inis = Dugme("İnişi Kaydet", () =>
        {
            if (!EkEkranlar.InisiKaydet(Kod())) MessageBox.Show(this, "İniş kaydedilemedi. Uçağın bakım durumunu kontrol edin.");
        });
        if (duzenleyebilir)
        {
            alan.Controls.Add(new Label { Text = "Rötar (dakika)", AutoSize = true });
            alan.Controls.Add(dakika);
        }
        var rotar = Dugme("Rötarı Kaydet", () => EkEkranlar.Rotarlar[Kod()] = (int)dakika.Value);
        var iptal = Dugme("Seferi İptal Et", () =>
        {
            string kod = Kod();
            if (MessageBox.Show(this, $"{kod} seferi ve ilgili biletler iptal edilsin mi?",
                    "Sefer iptali", MessageBoxButtons.YesNo) != DialogResult.Yes) return;
            EkEkranlar.IptalSeferler.Add(kod);
            foreach (var bilet in Bilet.Kayitlar.Where(bilet => bilet.Sefer == kod))
            {
                bilet.IptalEdildi = true;
                bilet.Koltuk = null;
                bilet.Bindi = false;
            }
        });
        Controls.Add(alan);
        ekraniYenile = Yenile;
        sefer.SelectedIndexChanged += (_, _) => Yenile();
        Yenile();

        Button Dugme(string metin, Action islem)
        {
            var dugme = new Button { Text = metin, AutoSize = true, Height = 32, Visible = duzenleyebilir };
            EkranStili.Dugme(dugme);
            dugme.Click += (_, _) => { islem(); YerelKayit.Kaydet(); ekraniYenile?.Invoke(); };
            alan.Controls.Add(dugme);
            return dugme;
        }

        void Yenile()
        {
            string kod = Kod();
            bool iptalEdildi = EkEkranlar.IptalSeferler.Contains(kod);
            bool kalkti = EkEkranlar.KalkanSeferler.Contains(kod);
            bool indi = EkEkranlar.InenSeferler.Contains(kod);
            bool boarding = Bilet.BoardingSeferleri.Contains(kod);
            durum.Text = EkEkranlar.SeferDurumu(kod);
            dakika.Value = EkEkranlar.Rotarlar.GetValueOrDefault(kod);
            baslat.Enabled = !iptalEdildi && !boarding;
            kalkis.Enabled = !iptalEdildi && boarding && !kalkti;
            inis.Enabled = kalkti && !indi;
            rotar.Enabled = !iptalEdildi && !kalkti;
            iptal.Enabled = !iptalEdildi && !kalkti;
        }
    }
}
