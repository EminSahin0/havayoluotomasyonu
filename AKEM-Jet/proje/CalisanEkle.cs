using Npgsql;

namespace proje;

// İnsan Kaynakları'nın yeni çalışan eklediği pencere.
// Uçuş Ekibi seçilirse pilot bilgileri, Kabin seçilirse kabin bilgileri de istenir.
internal static class CalisanEkle
{
    private sealed record Secenek(int Id, string Kod, string Ad)
    {
        public override string ToString() => Ad;
    }

    internal static bool Goster(Control sahip)
    {
        var departmanlar = Veritabani.Oku("select id, kod, ad from departman order by ad")
            .Select(s => new Secenek((int)s[0], (string)s[1], (string)s[2])).ToArray();
        var modeller = Veritabani.Oku("""
            select m.id, m.ad, mk.ad || ' ' || m.ad from ucak_model m join ucak_marka mk on mk.id = m.marka_id order by 3
            """).Select(s => new Secenek((int)s[0], (string)s[1], (string)s[2])).ToArray();

        using var form = new Form
        {
            Text = "Çalışan Ekle", StartPosition = FormStartPosition.CenterParent,
            FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false,
            BackColor = EkranStili.Krem, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Padding = new Padding(16)
        };
        var alan = new FlowLayoutPanel
        {
            AutoSize = true, FlowDirection = FlowDirection.TopDown, WrapContents = false, Dock = DockStyle.Fill
        };
        form.Controls.Add(alan);

        // Genel bilgiler
        var genel = Grup(alan, "Genel bilgiler");
        var adSoyad = Ekle(genel, "Ad soyad", new TextBox());
        var departman = Ekle(genel, "Departman", new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList });
        departman.Items.AddRange(departmanlar);
        var unvan = Ekle(genel, "Unvan", new TextBox());
        var giris = Ekle(genel, "İşe giriş tarihi", new DateTimePicker { Format = DateTimePickerFormat.Short });
        var kullaniciAdi = Ekle(genel, "Kullanıcı adı (isteğe bağlı)", new TextBox());
        Not(genel, "Kullanıcı adı yazılırsa giriş hesabı açılır, ilk şifre: calisan123");

        // Pilot bilgileri
        var pilot = Grup(alan, "Pilot bilgileri");
        var pilotRutbe = Ekle(pilot, "Rütbe", new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList });
        pilotRutbe.Items.AddRange(["Kaptan", "Birinci Subay"]);
        pilotRutbe.SelectedIndex = 1;
        var lisansNo = Ekle(pilot, "Lisans no", new TextBox { PlaceholderText = "TR-ATPL-1234" });
        var lisansTuru = Ekle(pilot, "Lisans türü", new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList });
        lisansTuru.Items.AddRange(["ATPL", "CPL"]);
        lisansTuru.SelectedIndex = 0;
        var saglik = Ekle(pilot, "Sağlık raporu bitişi",
            new DateTimePicker { Format = DateTimePickerFormat.Short, Value = DateTime.Today.AddYears(1) });
        var egitim = Ekle(pilot, "Son eğitim tarihi", new DateTimePicker { Format = DateTimePickerFormat.Short });
        var ucusSaati = Ekle(pilot, "Toplam uçuş saati", new NumericUpDown { Maximum = 40000 });
        var tipler = Ekle(pilot, "Tip yetkileri", new CheckedListBox { CheckOnClick = true, Height = 80 });
        tipler.Items.AddRange(modeller);

        // Kabin bilgileri
        var kabin = Grup(alan, "Kabin bilgileri");
        var kabinRutbe = Ekle(kabin, "Rütbe", new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList });
        kabinRutbe.Items.AddRange(["Kabin Memuru", "Kabin Amiri"]);
        kabinRutbe.SelectedIndex = 0;
        var sertifika = Ekle(kabin, "Sertifika bitişi",
            new DateTimePicker { Format = DateTimePickerFormat.Short, Value = DateTime.Today.AddYears(1) });
        var diller = Ekle(kabin, "Diller", new TextBox { Text = "İngilizce" });

        var kaydet = new Button { Text = "Kaydet", AutoSize = true, Height = 34, Margin = new Padding(3, 12, 3, 3) };
        EkranStili.Dugme(kaydet);
        alan.Controls.Add(kaydet);
        form.AcceptButton = kaydet;

        departman.SelectedIndexChanged += (_, _) =>
        {
            var kod = (departman.SelectedItem as Secenek)?.Kod;
            pilot.Visible = kod == "UCUS";
            kabin.Visible = kod == "KABIN";
            if (unvan.Text.Length == 0 || unvan.Text is "Birinci Subay" or "Kaptan Pilot" or "Kabin Memuru" or "Kabin Amiri")
                unvan.Text = kod switch { "UCUS" => "Birinci Subay", "KABIN" => "Kabin Memuru", _ => unvan.Text };
        };
        pilotRutbe.SelectedIndexChanged += (_, _) => unvan.Text = pilotRutbe.Text == "Kaptan" ? "Kaptan Pilot" : "Birinci Subay";
        kabinRutbe.SelectedIndexChanged += (_, _) => unvan.Text = kabinRutbe.Text;
        pilot.Visible = kabin.Visible = false;

        kaydet.Click += (_, _) =>
        {
            string? hata = null;
            var secilenDepartman = departman.SelectedItem as Secenek;
            if (adSoyad.Text.Trim().Length < 3) hata = "Ad soyad girin.";
            else if (secilenDepartman is null) hata = "Departman seçin.";
            else if (unvan.Text.Trim().Length == 0) hata = "Unvan girin.";
            else if (kullaniciAdi.Text.Trim().Contains(' ')) hata = "Kullanıcı adında boşluk olamaz.";
            else if (pilot.Visible && lisansNo.Text.Trim().Length == 0) hata = "Pilotun lisans numarasını girin.";
            else if (pilot.Visible && tipler.CheckedItems.Count == 0) hata = "Pilot için en az bir tip yetkisi seçin.";
            if (hata is not null)
            {
                MessageBox.Show(form, hata, "Çalışan Ekle", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }

            try
            {
                using var baglanti = Veritabani.Ac();
                using var islem = baglanti.BeginTransaction();
                int calisanId = (int)Komut("""
                    insert into calisan (ad_soyad, departman_id, unvan, ise_giris_tarihi)
                    values (@ad, @departman, @unvan, @giris) returning id
                    """, ("ad", adSoyad.Text.Trim()), ("departman", secilenDepartman!.Id), ("unvan", unvan.Text.Trim()),
                    ("giris", DateOnly.FromDateTime(giris.Value))).ExecuteScalar()!;

                if (pilot.Visible)
                {
                    Komut("""
                        insert into pilot (calisan_id, rutbe, lisans_no, lisans_turu, saglik_rapor_bitis, son_egitim_tarihi, toplam_ucus_saati)
                        values (@id, @rutbe, @lisans, @tur, @saglik, @egitim, @saat)
                        """, ("id", calisanId), ("rutbe", pilotRutbe.Text), ("lisans", lisansNo.Text.Trim()),
                        ("tur", lisansTuru.Text), ("saglik", DateOnly.FromDateTime(saglik.Value)),
                        ("egitim", DateOnly.FromDateTime(egitim.Value)), ("saat", ucusSaati.Value)).ExecuteNonQuery();
                    Komut("insert into pilot_tip_yetkisi (pilot_id, model_id) select @id, unnest(@modeller)",
                        ("id", calisanId), ("modeller", tipler.CheckedItems.Cast<Secenek>().Select(m => m.Id).ToArray()))
                        .ExecuteNonQuery();
                }
                if (kabin.Visible)
                    Komut("""
                        insert into kabin_memuru (calisan_id, rutbe, sertifika_bitis, diller)
                        values (@id, @rutbe, @sertifika, @diller)
                        """, ("id", calisanId), ("rutbe", kabinRutbe.Text),
                        ("sertifika", DateOnly.FromDateTime(sertifika.Value)), ("diller", diller.Text.Trim())).ExecuteNonQuery();
                if (kullaniciAdi.Text.Trim().Length > 0)
                    Komut("insert into kullanici (calisan_id, kullanici_adi, sifre_hash) values (@id, @ad, @sifre)",
                        ("id", calisanId), ("ad", kullaniciAdi.Text.Trim().ToLowerInvariant()),
                        ("sifre", BCrypt.Net.BCrypt.HashPassword("calisan123", 8))).ExecuteNonQuery();
                islem.Commit();

                NpgsqlCommand Komut(string sql, params (string Ad, object Deger)[] parametreler)
                {
                    var komut = new NpgsqlCommand(sql, baglanti, islem);
                    foreach (var (ad, deger) in parametreler) komut.Parameters.AddWithValue(ad, deger);
                    return komut;
                }
            }
            catch (PostgresException e) when (e.SqlState == "23505")
            {
                MessageBox.Show(form, "Bu kullanıcı adı veya lisans numarası zaten kayıtlı.", "Çalışan Ekle",
                    MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            form.DialogResult = DialogResult.OK;
        };

        if (form.ShowDialog(sahip) != DialogResult.OK) return false;
        Hesap.Yenile();
        return true;
    }

    private static TableLayoutPanel Grup(Control alan, string baslik)
    {
        var grup = new TableLayoutPanel { AutoSize = true, ColumnCount = 2, Margin = new Padding(0, 0, 0, 10) };
        var etiket = new Label
        {
            Text = baslik, AutoSize = true, ForeColor = EkranStili.Lacivert,
            Font = new Font("Segoe UI", 10.5F, FontStyle.Bold), Margin = new Padding(3, 0, 3, 6)
        };
        grup.Controls.Add(etiket);
        grup.SetColumnSpan(etiket, 2);
        alan.Controls.Add(grup);
        return grup;
    }

    private static T Ekle<T>(TableLayoutPanel grup, string etiket, T kontrol) where T : Control
    {
        kontrol.Width = 260;
        kontrol.Margin = new Padding(3, 3, 3, 5);
        grup.Controls.Add(new Label { Text = etiket, AutoSize = true, Margin = new Padding(3, 7, 14, 3) });
        grup.Controls.Add(kontrol);
        return kontrol;
    }

    private static void Not(TableLayoutPanel grup, string metin)
    {
        var etiket = new Label { Text = metin, AutoSize = true, ForeColor = Color.DimGray, Margin = new Padding(3, 0, 3, 3) };
        grup.Controls.Add(etiket);
        grup.SetColumnSpan(etiket, 2);
    }
}
