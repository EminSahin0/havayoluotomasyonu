namespace proje;

// Ekip mobil portalı: uçucu personel görevlerini, rapor ve transfer saatini, otelini görür,
// "Göreve hazırım" (check-in) bildirimi yapar ve uçak içi arıza bildirir.
// Telefon ekranı görünümünde dar bir sütun olarak tasarlandı.
internal sealed class UcEkipPortali : UserControl, IYenilenen
{
    private readonly Hesap hesap;
    private readonly FlowLayoutPanel kartlar = new()
    {
        Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoScroll = true,
        BackColor = Color.FromArgb(235, 239, 244), Padding = new Padding(10)
    };

    public UcEkipPortali(Hesap hesap)
    {
        this.hesap = hesap;
        BackColor = EkranStili.Krem;
        var telefon = new Panel { Width = 400, Dock = DockStyle.Left, BackColor = EkranStili.Lacivert, Padding = new Padding(8, 8, 8, 8) };
        var ust = new Panel { Dock = DockStyle.Top, Height = 64, BackColor = EkranStili.Lacivert };
        ust.Controls.Add(new Label
        {
            Text = "AKEM Jet Ekip", ForeColor = Color.White, Font = new Font("Segoe UI", 14F, FontStyle.Bold),
            AutoSize = true, Location = new Point(8, 6)
        });
        ust.Controls.Add(new Label
        {
            Text = hesap.AdSoyad, ForeColor = Color.FromArgb(183, 199, 217), AutoSize = true, Location = new Point(10, 38)
        });
        var alt = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 46, BackColor = EkranStili.Lacivert, Padding = new Padding(4) };
        alt.Controls.Add(EkranStili.YeniDugme("Yenile", Yenile, anaIslem: false));
        alt.Controls.Add(EkranStili.YeniDugme("Arıza Bildir", ArizaBildir));
        telefon.Controls.Add(kartlar);
        telefon.Controls.Add(alt);
        telefon.Controls.Add(ust);
        var bosluk = new Panel { Dock = DockStyle.Left, Width = 40 };
        Controls.Add(telefon);
        Controls.Add(bosluk);
        Padding = new Padding(0, 12, 0, 12);
    }

    public void Yenile()
    {
        kartlar.SuspendLayout();
        foreach (Control eski in kartlar.Controls.Cast<Control>().ToArray()) eski.Dispose();
        var gorevler = Veritabani.Oku("""
            select g.gun, g.seferler, g.rapor_saati, g.transfer_saati, g.checkin_zamani, g.otel, g.otel_adres, g.otel_telefon,
                   s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) as ilk_kalkis,
                   (select string_agg(x.sefer_no || ' ' || k.kod || '→' || v.kod || ' ' || to_char(x.kalkis_zamani + make_interval(mins => x.gecikme_dakika), 'HH24:MI')
                                      || coalesce(' • Kapı ' || x.kapi, '') || ' • ' || u.kuyruk_no
                                      || case when x.gecikme_dakika > 0 then ' • +' || x.gecikme_dakika || ' dk rötar' else '' end, E'\n' order by x.kalkis_zamani)
                    from sefer_ekibi se2 join sefer x on x.id = se2.sefer_id
                    join havalimani k on k.id = x.kalkis_id join havalimani v on v.id = x.varis_id join ucak u on u.id = x.ucak_id
                    where se2.calisan_id = g.calisan_id and x.kalkis_zamani::date = g.gun),
                   (select count(*) from yolcu_talebi t join bilet b on b.id = t.bilet_id join sefer_ekibi se3 on se3.sefer_id = b.sefer_id
                    join sefer x on x.id = b.sefer_id
                    where se3.calisan_id = g.calisan_id and x.kalkis_zamani::date = g.gun and b.durum = 'Aktif')::int,
                   (select se4.gorev from sefer_ekibi se4 where se4.sefer_id = g.ilk_sefer and se4.calisan_id = g.calisan_id)
            from ekip_gorev_gunu g
            join sefer s on s.id = g.ilk_sefer
            where g.calisan_id = @c and g.gun between current_date and current_date + 6
            order by g.gun
            """, ("c", hesap.CalisanId));
        var nobet = Veritabani.Oku("""
            select tarih, case yer when 'Ev' then 'Evde' else 'Havalimanında' end, to_char(baslangic, 'HH24:MI') || '-' || to_char(bitis, 'HH24:MI'), durum
            from standby where calisan_id = @c and tarih between current_date and current_date + 6 order by tarih
            """, ("c", hesap.CalisanId));

        if (gorevler.Count == 0 && nobet.Count == 0)
            kartlar.Controls.Add(Kart("Önümüzdeki 7 günde görevin yok.", "", null));
        foreach (var n in nobet)
            kartlar.Controls.Add(Kart($"{(DateOnly)n[0]:dd.MM.yyyy ddd} • Nöbetçi (standby)",
                $"{n[1]} nöbet, {n[2]}\nDurum: {((string)n[3] == "Bekliyor" ? "Çağrı bekleniyor" : "Göreve çağrıldın")}", null));
        foreach (var g in gorevler)
        {
            var gun = (DateOnly)g[0];
            var rapor = (DateTime)g[2];
            var ilkKalkis = (DateTime)g[8];
            bool hazir = g[4] is DateTime;
            string metin = $"Rapor: {rapor:HH:mm} • Servis: {(DateTime)g[3]:HH:mm}\n{g[9]}\n" +
                (g[5] is string otel ? $"Konaklama: {otel}\n{g[6]} • {g[7]}" : "Gece konaklama yok, üsse dönüş.") +
                ((int)g[10] > 0 ? $"\nÖzel yolcu talebi: {g[10]}" : "") +
                (hazir ? $"\n✔ Göreve hazır bildirimi: {(DateTime)g[4]:dd.MM HH:mm}" : "");
            Button? dugme = null;
            if (!hazir && ilkKalkis > DateTime.Now)
            {
                bool acik = DateTime.Now >= rapor.AddHours(-12);
                dugme = EkranStili.YeniDugme(acik ? "Göreve Hazırım" : $"Check-in {rapor.AddHours(-12):dd.MM HH:mm}'de açılır", () =>
                {
                    Veritabani.Calistir("""
                        insert into ekip_checkin (calisan_id, gun) values (@c, @g) on conflict do nothing
                        """, ("c", hesap.CalisanId), ("g", gun));
                    Yenile();
                });
                dugme.Enabled = acik;
            }
            var kart = Kart($"{gun:dd.MM.yyyy ddd} • {g[11]}", metin, dugme);
            if (!hazir && DateTime.Now >= rapor.AddMinutes(-90) && ilkKalkis > DateTime.Now)
                kart.BackColor = EkranStili.Kirmizi;
            kartlar.Controls.Add(kart);
        }
        kartlar.ResumeLayout();
    }

    private Panel Kart(string baslik, string metin, Button? dugme)
    {
        var kart = new Panel { Width = 350, BackColor = Color.White, Margin = new Padding(0, 0, 0, 10), Padding = new Padding(10) };
        var b = new Label { Text = baslik, AutoSize = true, Font = new Font("Segoe UI", 10F, FontStyle.Bold), ForeColor = EkranStili.Lacivert, Location = new Point(10, 8) };
        var m = new Label { Text = metin, AutoSize = true, MaximumSize = new Size(330, 0), Location = new Point(10, 32), ForeColor = Color.FromArgb(57, 77, 100) };
        kart.Controls.Add(b);
        kart.Controls.Add(m);
        int yukseklik = 32 + m.PreferredHeight + 10;
        if (dugme is not null)
        {
            dugme.Location = new Point(10, yukseklik);
            kart.Controls.Add(dugme);
            yukseklik += 42;
        }
        kart.Height = yukseklik;
        return kart;
    }

    private void ArizaBildir()
    {
        var seferler = Veritabani.Oku("""
            select s.id, s.sefer_no || ' ' || to_char(s.kalkis_zamani, 'DD.MM HH24:MI') || ' • ' || u.kuyruk_no
            from sefer_ekibi se join sefer s on s.id = se.sefer_id join ucak u on u.id = s.ucak_id
            where se.calisan_id = @c and s.kalkis_zamani between now() - interval '2 days' and now() + interval '1 day'
            order by s.kalkis_zamani
            """, ("c", hesap.CalisanId));
        if (seferler.Count == 0)
        {
            MessageBox.Show(this, "Arıza bildirebileceğin yakın tarihli bir uçuşun yok.");
            return;
        }
        var degerler = EkranStili.SecimFormu(this, "Uçak İçi Arıza Bildirimi",
            ("Uçuş", seferler.Select(s => (string)s[1]).ToArray(), (string)seferler[^1][1]),
            ("Bölüm", ["Kabin", "Kokpit", "Motor", "Govde", "Elektrik"], "Kabin"),
            ("Açıklama", null, ""),
            ("Uçuşa engel mi?", ["Hayır", "Evet"], "Hayır"));
        if (degerler is null) return;
        int seferId = (int)seferler.First(s => (string)s[1] == degerler[0])[0];
        // Elektrik / kokpit (avionik) işleri B2, diğerleri B1 lisansı gerektirir
        string kategori = degerler[1] is "Elektrik" or "Kokpit" ? "B2" : "B1";
        Veritabani.Calistir("""
            insert into ariza_kaydi (ucak_id, sefer_id, bildiren_id, bolum, kategori, aciklama, ucusa_engel)
            select ucak_id, id, @c, @bolum, @kat, @aciklama, @engel from sefer where id = @s
            """, ("c", hesap.CalisanId), ("bolum", degerler[1]), ("kat", kategori), ("aciklama", degerler[2]),
            ("engel", degerler[3] == "Evet"), ("s", seferId));
        MessageBox.Show(this, "Arıza kaydı oluşturuldu. Bakım birimine iletildi.");
    }
}
