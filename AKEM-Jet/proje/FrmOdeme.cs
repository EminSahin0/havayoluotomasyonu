namespace proje;

// Müşterinin bilet alırken gördüğü GÖSTERMELİK ödeme ekranı.
// Gerçek ödeme alınmaz, hiçbir bankaya bağlanılmaz; kart bilgisi veritabanına yazılmaz,
// pencere kapanınca bellekten de silinir. Yalnızca biçim kontrolü yapılır (Luhn, son kullanma tarihi, CVV).
internal sealed class FrmOdeme : Form
{
    private readonly TextBox kartSahibi = new() { Width = 332 };
    private readonly TextBox kartNo = new() { Width = 332, MaxLength = 19, PlaceholderText = "0000 0000 0000 0000" };
    private readonly TextBox sonKullanma = new() { Width = 150, MaxLength = 5, PlaceholderText = "AA/YY" };
    private readonly TextBox cvv = new() { Width = 150, MaxLength = 3, UseSystemPasswordChar = true, PlaceholderText = "•••" };

    private FrmOdeme(string ozet, string tutar)
    {
        Text = "Ödeme";
        StartPosition = FormStartPosition.CenterParent;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        BackColor = EkranStili.Krem;
        ClientSize = new Size(380, 486);
        Font = new Font("Segoe UI", 9.5F);

        var ust = new Panel { Dock = DockStyle.Top, Height = 92, BackColor = EkranStili.Lacivert };
        ust.Controls.Add(new Label { Text = ozet, ForeColor = Color.FromArgb(183, 199, 217), AutoSize = true, Location = new Point(22, 14) });
        ust.Controls.Add(new Label
        {
            Text = tutar, ForeColor = Color.White, AutoSize = true, Location = new Point(20, 40),
            Font = new Font("Segoe UI", 20F, FontStyle.Bold)
        });
        var uyari = new Label
        {
            Dock = DockStyle.Top, Height = 62, BackColor = EkranStili.Sari, ForeColor = EkranStili.Lacivert,
            Padding = new Padding(14, 0, 8, 0), TextAlign = ContentAlignment.MiddleLeft,
            Text = "Bu ekran gösterme amaçlıdır: gerçek ödeme alınmaz, kart bilgisi kaydedilmez.\nDeneme kartı: 4111 1111 1111 1111"
        };

        int y = 172;
        Alan("Kart üzerindeki ad soyad", kartSahibi, 24, ref y);
        Alan("Kart numarası", kartNo, 24, ref y);
        int satir = y;
        Alan("Son kullanma (AA/YY)", sonKullanma, 24, ref y);
        y = satir;
        Alan("Güvenlik kodu (CVV)", cvv, 206, ref y);

        // Kart numarası yazılırken dörtlü gruplara ayrılır
        kartNo.TextChanged += (_, _) =>
        {
            string rakam = new(kartNo.Text.Where(char.IsAsciiDigit).Take(16).ToArray());
            string bicim = string.Join(" ", Enumerable.Range(0, (rakam.Length + 3) / 4).Select(i => rakam.Substring(i * 4, Math.Min(4, rakam.Length - i * 4))));
            if (bicim == kartNo.Text) return;
            kartNo.Text = bicim;
            kartNo.SelectionStart = bicim.Length;
        };
        sonKullanma.TextChanged += (_, _) =>
        {
            string rakam = new(sonKullanma.Text.Where(char.IsAsciiDigit).Take(4).ToArray());
            string bicim = rakam.Length > 2 ? rakam[..2] + "/" + rakam[2..] : rakam;
            if (bicim == sonKullanma.Text) return;
            sonKullanma.Text = bicim;
            sonKullanma.SelectionStart = bicim.Length;
        };

        var ode = EkranStili.YeniDugme($"{tutar} Öde", Ode);
        ode.AutoSize = false;
        ode.Size = new Size(190, 40);
        ode.Location = new Point(166, y + 10);
        var vazgec = EkranStili.YeniDugme("Vazgeç", () => DialogResult = DialogResult.Cancel, anaIslem: false);
        vazgec.AutoSize = false;
        vazgec.Size = new Size(130, 40);
        vazgec.Location = new Point(24, y + 10);
        Controls.AddRange([ode, vazgec]);
        Controls.Add(uyari);
        Controls.Add(ust);
        AcceptButton = ode;
        // Kapanınca girilen kart bilgisi temizlenir
        FormClosed += (_, _) => { foreach (var k in new[] { kartSahibi, kartNo, sonKullanma, cvv }) k.Clear(); };
    }

    // Ödeme "onaylanırsa" true döner
    internal static bool Goster(IWin32Window sahip, string ozet, string tutar)
    {
        using var form = new FrmOdeme(ozet, tutar);
        return form.ShowDialog(sahip) == DialogResult.OK;
    }

    private void Alan(string baslik, TextBox kutu, int x, ref int y)
    {
        Controls.Add(new Label { Text = baslik, AutoSize = true, ForeColor = EkranStili.Lacivert, Location = new Point(x, y) });
        kutu.Location = new Point(x, y + 22);
        kutu.AccessibleName = baslik;
        Controls.Add(kutu);
        y += 64;
    }

    private void Ode()
    {
        string rakam = new(kartNo.Text.Where(char.IsAsciiDigit).ToArray());
        if (kartSahibi.Text.Trim().Length < 3) { Uyar("Kart üzerindeki adı yazın.", kartSahibi); return; }
        if (rakam.Length != 16 || !LuhnGecerli(rakam)) { Uyar("Kart numarası geçersiz.", kartNo); return; }
        if (!SonKullanmaGecerli(sonKullanma.Text)) { Uyar("Son kullanma tarihi geçersiz ya da geçmiş.", sonKullanma); return; }
        if (cvv.Text.Length != 3 || !cvv.Text.All(char.IsAsciiDigit)) { Uyar("Güvenlik kodu 3 rakam olmalı.", cvv); return; }

        // Banka yanıtı beklenir gibi kısa bir bekleme; gerçekte hiçbir yere bağlanılmaz
        UseWaitCursor = true;
        Enabled = false;
        Application.DoEvents();
        Thread.Sleep(900);
        UseWaitCursor = false;
        Enabled = true;
        MessageBox.Show(this, $"Ödeme onaylandı.\nKart: **** **** **** {rakam[^4..]}", "Ödeme", MessageBoxButtons.OK, MessageBoxIcon.Information);
        DialogResult = DialogResult.OK;
    }

    // Kart numarasının yazım hatası kontrolü (Luhn algoritması); kartın gerçekten var olduğunu göstermez
    private static bool LuhnGecerli(string rakam)
    {
        int toplam = 0;
        for (int i = 0; i < rakam.Length; i++)
        {
            int d = rakam[rakam.Length - 1 - i] - '0';
            if (i % 2 == 1 && (d *= 2) > 9) d -= 9;
            toplam += d;
        }
        return toplam % 10 == 0;
    }

    private static bool SonKullanmaGecerli(string metin)
    {
        if (metin.Length != 5 || !int.TryParse(metin[..2], out int ay) || !int.TryParse(metin[3..], out int yil) || ay is < 1 or > 12)
            return false;
        var bitis = new DateTime(2000 + yil, ay, 1).AddMonths(1);
        return bitis > DateTime.Today;
    }

    private void Uyar(string mesaj, Control kutu)
    {
        MessageBox.Show(this, mesaj, "Ödeme", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        kutu.Focus();
    }
}
