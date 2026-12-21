namespace proje;
using Npgsql;


internal static class EkEkranlar
{
    internal static readonly HashSet<string> KaraListe =
     Veritabani.Oku("select coz(tc) from yolcu where kara_liste").Select(s => (string)s[0]).ToHashSet();

    public static void Ekle(TabControl sekmeler, Hesap hesap)
    {
        bool admin = hesap.Tur == HesapTuru.Admin;
        bool operasyon = hesap.Departman == "Uçuş Operasyonları";
        bool ik = hesap.Departman == "İnsan Kaynakları";
        bool pilot = hesap.Sef && hesap.Departman == "Uçuş Ekibi";
        bool kabin = hesap.Sef && hesap.Departman == "Kabin Ekibi";
        bool bakim = hesap.Departman == "Bakım";
        if (hesap.Departman is "Uçuş Ekibi" or "Kabin Ekibi")
            sekmeler.TabPages.Add(UcuslarimSayfasi(hesap)); if (admin) sekmeler.TabPages.Add(KaraListeSayfasi());
        if (admin)
            sekmeler.TabPages.Add(ListeSayfasi("Pilotlar", PilotSorgusu, "Ad soyad", "Lisans no", "Tip yetkisi", "Sağlık raporu bitişi", "Uyarı"));
        if (admin || kabin)
            sekmeler.TabPages.Add(ListeSayfasi("Kabin Ekibi", KabinSorgusu, "Ad soyad", "Görev", "Sertifika bitişi", "Diller"));
        bool havalimani = hesap.Departman == "Havalimanı";
        bool satis = hesap.Departman == "Satış";
        bool gelir = hesap.Departman == "Gelir Yönetimi";
        bool ucucu = hesap.Departman is "Uçuş Ekibi" or "Kabin Ekibi";
        if (ucucu)
            sekmeler.TabPages.Add(Sayfa("Ekip Portalı", new UcEkipPortali(hesap)));
        if (admin || operasyon)
        {
            sekmeler.TabPages.Add(Sayfa("IOCC", new UcIocc(operasyon)));
            sekmeler.TabPages.Add(Sayfa("Rötar Yönetimi", new UcRotarYonetimi(operasyon)));
        }
        if (admin || operasyon || havalimani)
            sekmeler.TabPages.Add(Sayfa("Kapı Planı", new UcKapiPlani(operasyon || havalimani)));
        if (admin || operasyon || pilot || kabin)
            sekmeler.TabPages.Add(Sayfa("FTL Takip", new UcFtlTakip(hesap.Departman)));
        if (admin || bakim || operasyon)
        {
            sekmeler.TabPages.Add(BakimSayfasi(bakim, hesap));
            sekmeler.TabPages.Add(Sayfa("Arıza Kayıtları", new UcArizaKayitlari(hesap)));
        }
        if (operasyon || gelir)
            sekmeler.TabPages.Add(UcusProgramiSayfasi(operasyon));
        if (admin || gelir)
            sekmeler.TabPages.Add(Sayfa("Gelir ve Network", new UcGelirYonetimi(hesap, gelir)));
        // Pilot şefi (baş pilot) ekip planlamaz; yalnızca FTL ve dinlenme takibini görür
        if (admin || operasyon || kabin)
            sekmeler.TabPages.Add(Sayfa("Ekip Planlama", new UcEkipPlanlama(operasyon)));
        if (admin || satis || havalimani || kabin)
            sekmeler.TabPages.Add(Sayfa("Özel Yolcu Talepleri", new UcYolcuTalepleri(hesap, ekleyebilir: satis || havalimani,
                karsilayabilir: havalimani || kabin)));
        if (hesap.Sef && (bakim || hesap.Departman is "Satış" or "Havalimanı"))
            sekmeler.TabPages.Add(Sayfa("Vardiya Planı", new UcVardiya(hesap)));
        sekmeler.TabPages.Add(Izinler(hesap, tumu: admin || ik, sef: hesap.Sef, onaylayabilir: ik));
    }

    private static TabPage Sayfa(string ad, Control icerik)
    {
        var sayfa = new TabPage(ad) { BackColor = EkranStili.Krem };
        icerik.Dock = DockStyle.Fill;
        sayfa.Controls.Add(icerik);
        return sayfa;
    }

    private static TabPage BakimSayfasi(bool yazabilir, Hesap hesap)
    {
        var sayfa = Tablo("Bakım", ["Kuyruk no", "Toplam uçuş saati", "A-check'ten beri uçulan", "A-check'e kalan saat", "C-check'e kalan saat", "Açık arıza", "Bakım kaydı"], out var tablo, out var islem);
        if (yazabilir)
        {
            Dugme(islem, "Bakım Kaydı Aç", () => Islem(false));
            Dugme(islem, "Bakımı Tamamla", () => Islem(true));
        }
        sayfa.Tag = (Action)Yenile;
        return sayfa;

        void Islem(bool kapat)
        {
            if (tablo.CurrentRow?.Cells[0].Value is not string kuyruk) return;
            bool acikKayitVar = Veritabani.Oku("""
                select 1 from bakim_kaydi b join ucak u on u.id = b.ucak_id
                where u.kuyruk_no = @kuyruk and b.bitis is null
                """, ("kuyruk", kuyruk)).Count > 0;
            if (kapat)
            {
                if (!acikKayitVar) return;
                // Kaydı giriş yapan teknisyen kapatır. Lisansı (uçak modeli + B1/B2) yoksa
                // veritabanı tetikleyicisi işlemi reddeder ve neden mesaj olarak gösterilir.
                if (!Veritabani.Dene(tablo, () => Veritabani.Calistir("""
                    with kapanan as (
                        update bakim_kaydi b set bitis = current_date, kapatan_id = @kapatan
                        from ucak u
                        where u.id = b.ucak_id and u.kuyruk_no = @kuyruk and b.bitis is null
                        returning b.ucak_id, b.tur, b.aciklama)
                    update ucak u set durum = 'Aktif', son_bakim_tarihi = current_date,
                        son_acheck_saati = case when k.tur = 'Periyodik' then u.toplam_ucus_saati else u.son_acheck_saati end,
                        son_ccheck_saati = case when k.tur = 'Periyodik' and k.aciklama ilike 'C-check%' then u.toplam_ucus_saati
                                                else u.son_ccheck_saati end
                    from kapanan k
                    where u.id = k.ucak_id
                    """, ("kuyruk", kuyruk), ("kapatan", hesap.CalisanId)))) return;
                MessageBox.Show(tablo, "Bakım tamamlandı, uçak hizmete alındı.");
            }
            else
            {
                if (acikKayitVar)
                {
                    MessageBox.Show(tablo, "Bu uçağın açık bakım kaydı var.");
                    return;
                }
                // Gereken lisans seçilen işten belirlenir: B1 mekanik, B2 elektrik / elektronik
                string[] isler = ["A-check (B1)", "C-check (B1)", "Mekanik arıza (B1)", "Elektrik / elektronik arıza (B2)"];
                var secim = EkranStili.SecimFormu(tablo, $"Bakım Kaydı • {kuyruk} • Yapılacak iş", ("Yapılacak iş", isler, isler[0]));
                if (secim is null) return;
                string kategori = secim[0].Contains("(B2)") ? "B2" : "B1";
                bool ariza = secim[0].Contains("arıza");
                // Yalnızca bu uçak modeli ve kategori için geçerli lisansı olan teknisyenler listelenir
                var teknisyenler = Veritabani.Oku("""
                    select c.ad_soyad, c.id from calisan c join departman d on d.id = c.departman_id
                    cross join ucak u
                    where d.kod = 'BAKIM' and u.kuyruk_no = @kuyruk and teknisyen_yetkili(c.id, u.id, @kategori)
                    order by c.ad_soyad
                    """, ("kuyruk", kuyruk), ("kategori", kategori));
                if (teknisyenler.Count == 0)
                {
                    MessageBox.Show(tablo, $"{kuyruk} için geçerli {kategori} lisansı olan teknisyen yok.");
                    return;
                }
                var kayit = EkranStili.SecimFormu(tablo, $"Bakım Kaydı • {kuyruk} • {secim[0]}",
                    ($"Teknisyen ({kategori} lisanslı)", teknisyenler.Select(t => (string)t[0]).ToArray(), hesap.AdSoyad),
                    ("Açıklama", null, "-"));
                if (kayit is null) return;
                if (!Veritabani.Dene(tablo, () => Veritabani.Calistir("""
                    insert into bakim_kaydi (ucak_id, tur, baslangic, teknisyen_id, aciklama, kategori)
                    select id, @tur, current_date, @teknisyen, @aciklama, @kategori from ucak where kuyruk_no = @kuyruk
                    """, ("tur", ariza ? "Ariza" : "Periyodik"), ("teknisyen", (int)teknisyenler.First(t => (string)t[0] == kayit[0])[1]),
                    ("aciklama", secim[0].StartsWith("C-check") ? "C-check " + kayit[1] : kayit[1]),
                    ("kategori", kategori), ("kuyruk", kuyruk)))) return;
                Veritabani.Calistir("update ucak set durum = 'Bakimda' where kuyruk_no = @kuyruk", ("kuyruk", kuyruk));
            }
            Yenile();
        }

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var satir in Veritabani.Oku("""
                select u.kuyruk_no,
                       round(u.toplam_ucus_saati, 1),
                       round(u.toplam_ucus_saati - u.son_acheck_saati, 1),
                       round(bd.acheck_kalan, 1),
                       round(bd.ccheck_kalan, 1),
                       bd.acik_ariza || case when bd.ucusa_engel then ' (uçuşa engel)' else '' end,
                       coalesce('Açık • ' || case b.tur when 'Ariza' then 'Arıza' else 'Periyodik' end || ' ' || b.kategori
                                || ' • ' || c.ad_soyad, 'Açık kayıt yok')
                from ucak u
                join bakim_durumu bd on bd.ucak_id = u.id
                left join bakim_kaydi b on b.ucak_id = u.id and b.bitis is null
                left join calisan c on c.id = b.teknisyen_id
                where u.durum <> 'HizmetDisi'
                order by u.kuyruk_no
                """))
            {
                int indeks = tablo.Rows.Add(satir);
                decimal kalan = (decimal)satir[3];
                if (kalan < 50) tablo.Rows[indeks].Cells[3].Style.BackColor = kalan <= 0 ? Color.MistyRose : Color.PeachPuff;
                if ((decimal)satir[4] < 500) tablo.Rows[indeks].Cells[4].Style.BackColor = Color.PeachPuff;
                if (((string)satir[5]).Contains("engel")) tablo.Rows[indeks].Cells[5].Style.BackColor = Color.MistyRose;
            }
        }
    }

    private static TabPage KaraListeSayfasi()
    {
        var sayfa = Tablo("Yolcular / Kara Liste", ["Ad soyad", "Kimlik no", "Telefon", "Durum"], out var tablo, out var islem);
        Dugme(islem, "Kara Liste Durumunu Değiştir", () =>
        {
            if (tablo.CurrentRow?.Cells[1].Value is not string kimlik) return;
            // Bellekteki liste, veritabanının döndürdüğü yeni duruma göre güncellenir
            bool karaListede = Veritabani.Deger<bool>(
                "update yolcu set kara_liste = not kara_liste where tc = tc_sifrele(@tc) returning kara_liste", ("tc", kimlik));
            if (karaListede) KaraListe.Add(kimlik); else KaraListe.Remove(kimlik);
            Yenile();
        });
        sayfa.Tag = (Action)Yenile;
        return sayfa;

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var satir in Veritabani.Oku("""
                select ad_soyad, coz(tc), coz(telefon), case when kara_liste then 'Kara listede' else 'Aktif' end
                from yolcu
                order by kara_liste desc, ad_soyad
                """))
                tablo.Rows.Add(satir);
        }
    }
    

    // tumu: admin ve İK herkesin iznini görür. sef: şef kendi departmanının izinlerini görür.
    // onaylayabilir: onay / ret yetkisi sadece İnsan Kaynakları'ndadır.
    private static TabPage Izinler(Hesap hesap, bool tumu, bool sef, bool onaylayabilir)
    {
        string[] sutunlar = ["Çalışan", "Departman", "Başlangıç", "Bitiş", "Tür", "Açıklama", "Durum", "Onaylayan"];
        var sayfa = Tablo("İzinler", sutunlar, out var tablo, out var islem);
        var ben = Veritabani.Oku("""
            select c.id, c.departman_id from kullanici k join calisan c on c.id = k.calisan_id
            where k.kullanici_adi = @ad
            """, ("ad", hesap.Ad)).FirstOrDefault();
        int benimId = ben is null ? 0 : (int)ben[0];
        int departmanId = ben is null ? 0 : (int)ben[1];

        Dugme(islem, "İzin Talep Et", () =>
        {
            var degerler = FormAc(sayfa, "İzin Talebi", ["Başlangıç", "Bitiş", "Tür (Yıllık, Rapor, Mazeret, Eğitim)", "Açıklama"],
                [DateTime.Today.AddDays(1).ToShortDateString(), DateTime.Today.AddDays(1).ToShortDateString(), "Yıllık", "-"]);
            if (degerler is null) return;
            if (!DateTime.TryParse(degerler[0], out var baslangic) || !DateTime.TryParse(degerler[1], out var bitis) ||
                baslangic.Date < DateTime.Today || bitis.Date < baslangic.Date)
            {
                MessageBox.Show(sayfa, "İzin tarih aralığını kontrol edin.");
                return;
            }
            string? tur = degerler[2].ToLower(new System.Globalization.CultureInfo("tr-TR")) switch
            {
                "yıllık" => "Yillik",
                "rapor" => "Rapor",
                "mazeret" => "Mazeret",
                "eğitim" => "Egitim",
                _ => null
            };
            if (tur is null)
            {
                MessageBox.Show(sayfa, "İzin türü Yıllık, Rapor, Mazeret veya Eğitim olmalıdır.");
                return;
            }
            Veritabani.Calistir("""
                insert into izin (calisan_id, tur, baslangic, bitis, aciklama)
                values (@calisan, @tur, @baslangic, @bitis, @aciklama)
                """, ("calisan", benimId), ("tur", tur), ("baslangic", DateOnly.FromDateTime(baslangic)),
                ("bitis", DateOnly.FromDateTime(bitis)), ("aciklama", degerler[3] == "-" ? "" : degerler[3]));
            Yenile();
        });
        if (onaylayabilir)
        {
            Dugme(islem, "Onayla", () => Karar("Onaylandi"));
            Dugme(islem, "Reddet", () => Karar("Reddedildi"));
        }
        sayfa.Tag = (Action)Yenile;
        return sayfa;

        void Karar(string durum)
        {
            if (tablo.CurrentRow?.Tag is not int izinId) return;
            if (durum == "Onaylandi")
            {
                // Planlı uçuş varsa kullanıcıya gösterilir; onayda veritabanı görevleri uygun yedeğe devreder
                var gorevler = Veritabani.Oku("select to_char(gun, 'DD.MM.YYYY'), seferler from izin_gorevleri(@id)", ("id", izinId));
                if (gorevler.Count > 0 && MessageBox.Show(sayfa.FindForm(), "Bu kişinin izin tarihlerinde planlı uçuşları var:\n\n" +
                        string.Join("\n", gorevler.Select(g => $"{g[0]}  •  {g[1]}")) +
                        "\n\nOnaylanırsa bu görevler kurallara uygun yedek personele devredilecek. Devam edilsin mi?",
                        "İzin onayı", MessageBoxButtons.YesNo, MessageBoxIcon.Warning) != DialogResult.Yes) return;
                Veritabani.Dene(tablo, () => MessageBox.Show(tablo,
                    Veritabani.Deger<string>("select izin_onayla(@id, @onaylayan)", ("id", izinId), ("onaylayan", benimId)), "İzin onayı"));
                Yenile();
                return;
            }
            int guncellenen = Veritabani.Calistir("""
                update izin set durum = @durum, onaylayan_id = @onaylayan
                where id = @id and durum = 'Bekliyor' and calisan_id <> @onaylayan
                """, ("durum", durum), ("onaylayan", benimId), ("id", izinId));
            if (guncellenen == 0)
                MessageBox.Show(sayfa, "Sadece başkasına ait ve onay bekleyen bir izin seçin.");
            Yenile();
        }

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var satir in Veritabani.Oku("""
                select c.ad_soyad, d.ad, to_char(i.baslangic, 'DD.MM.YYYY'), to_char(i.bitis, 'DD.MM.YYYY'),
                       case i.tur when 'Yillik' then 'Yıllık' when 'Egitim' then 'Eğitim' else i.tur end,
                       i.aciklama,
                       case i.durum when 'Onaylandi' then 'Onaylandı' else i.durum end,
                       coalesce(o.ad_soyad, ''), i.id
                from izin i
                join calisan c on c.id = i.calisan_id
                join departman d on d.id = c.departman_id
                left join calisan o on o.id = i.onaylayan_id
                where @tumu or i.calisan_id = @ben or (@sef and c.departman_id = @departman)
                order by (i.durum = 'Bekliyor') desc, i.baslangic desc
                """, ("tumu", tumu), ("ben", benimId), ("sef", sef), ("departman", departmanId)))
                tablo.Rows[tablo.Rows.Add(satir[..8])].Tag = (int)satir[8];
        }
    }
    private const string PilotSorgusu = """
    select c.ad_soyad, p.lisans_no,
           coalesce(string_agg(m.ad, ', ' order by m.ad), ''),
           to_char(p.saglik_rapor_bitis, 'DD.MM.YYYY'), max(w.mesaj)
    from pilot p
    left join (select calisan_id, max(seviye) as seviye, '⚠ ' || string_agg(mesaj, ' ' order by seviye desc, mesaj desc) as mesaj
               from ucucu_uyarilari() group by calisan_id) w on w.calisan_id = p.calisan_id
    join calisan c on c.id = p.calisan_id
    left join pilot_tip_yetkisi t on t.pilot_id = p.calisan_id
    left join ucak_model m on m.id = t.model_id
    where c.durum = 'Aktif'
    group by c.ad_soyad, p.lisans_no, p.saglik_rapor_bitis
    order by max(w.seviye) desc nulls last, p.saglik_rapor_bitis > current_date + 30, c.ad_soyad
    """;

    private const string KabinSorgusu = """
    select c.ad_soyad, k.rutbe, to_char(k.sertifika_bitis, 'DD.MM.YYYY'), k.diller
    from kabin_memuru k
    join calisan c on c.id = k.calisan_id
    where c.durum = 'Aktif'
    order by c.ad_soyad
    """;

    private const string UcuslarimSorgusu = """
    select to_char(s.kalkis_zamani, 'DD.MM.YYYY'), s.sefer_no,
           k.kod || ' → ' || v.kod, to_char(s.kalkis_zamani, 'HH24:MI'),
           u.kuyruk_no, se.gorev, s.durum
    from sefer_ekibi se
    join sefer s on s.id = se.sefer_id
    join havalimani k on k.id = s.kalkis_id
    join havalimani v on v.id = s.varis_id
    join ucak u on u.id = s.ucak_id
    join kullanici ku on ku.calisan_id = se.calisan_id
    where ku.kullanici_adi = @ad and s.kalkis_zamani >= current_date - 7
    order by s.kalkis_zamani
    """;


    private static TabPage UcusProgramiSayfasi(bool yazabilir)
    {
        var sayfa = Tablo("Uçuş Programı",
            ["Sefer no", "Kalkış", "Varış", "Saat", "Süre", "Uçuş günleri", "Uçak", "Ekonomi", "Business", "Geçerlilik", "Durum"],
            out var tablo, out var islem);
        var arama = new TextBox { Width = 90, PlaceholderText = "AK101", Margin = new Padding(3, 7, 3, 3) };
        var nereden = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 140, Margin = new Padding(3, 7, 3, 3) };
        var nereye = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 140, Margin = new Padding(3, 7, 3, 3) };
        var durum = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 90, Margin = new Padding(3, 7, 3, 3) };
        var sehirler = Veritabani.Oku("select sehir || ' (' || kod || ')' from havalimani order by sehir").Select(s => s[0]).ToArray();
        nereden.Items.AddRange(["Tümü", .. sehirler]);
        nereye.Items.AddRange(["Tümü", .. sehirler]);
        durum.Items.AddRange(["Tümü", "Aktif", "Pasif"]);
        foreach (var (etiket, kutu) in new (string, Control)[] { ("Sefer no", arama), ("Nereden", nereden), ("Nereye", nereye), ("Durum", durum) })
        {
            islem.Controls.Add(EkranStili.Etiket(etiket));
            islem.Controls.Add(kutu);
            if (kutu is ComboBox secim)
            {
                secim.SelectedIndex = 0;
                secim.SelectedIndexChanged += (_, _) => Yenile();
            }
        }
        arama.TextChanged += (_, _) => Yenile();
        if (yazabilir)
            Dugme(islem, "Aktif / Pasif Yap", () =>
            {
                if (tablo.CurrentRow?.Cells[0].Value is not string seferNo) return;
                Veritabani.Calistir("update sefer_programi set aktif = not aktif where sefer_no = @no", ("no", seferNo));
                Yenile();
            });
        sayfa.Tag = (Action)Yenile;
        return sayfa;

        void Yenile()
        {
            tablo.Rows.Clear();
            foreach (var satir in Veritabani.Oku("""
                select p.sefer_no, k.sehir || ' (' || k.kod || ')', v.sehir || ' (' || v.kod || ')',
                       to_char(p.kalkis_saati, 'HH24:MI'), p.sure_dakika || ' dk',
                       case when p.gunler = '1234567' then 'Her gün'
                            else array_to_string(array(
                                select (array['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'])[g::int]
                                from regexp_split_to_table(p.gunler, '') g), ', ') end,
                       coalesce(u.kuyruk_no || ' • ', '') || m.ad,
                       p.fiyat::int || ' TL', p.business_fiyat::int || ' TL',
                       to_char(p.gecerlilik_bas, 'DD.MM.YYYY') || ' – ' || to_char(p.gecerlilik_bit, 'DD.MM.YYYY'),
                       case when p.aktif then 'Aktif' else 'Pasif' end
                from sefer_programi p
                join havalimani k on k.id = p.kalkis_id
                join havalimani v on v.id = p.varis_id
                join ucak_model m on m.id = p.model_id
                left join ucak u on u.id = p.tercih_ucak_id
                where p.sefer_no ilike '%' || @no || '%' and (@k = 'Tümü' or k.sehir || ' (' || k.kod || ')' = @k)
                  and (@v = 'Tümü' or v.sehir || ' (' || v.kod || ')' = @v) and (@d = 'Tümü' or p.aktif = (@d = 'Aktif'))
                order by p.sefer_no
                """, ("no", arama.Text.Trim()), ("k", nereden.Text), ("v", nereye.Text), ("d", durum.Text)))
                tablo.Rows.Add(satir);
        }
    }

    private static TabPage UcuslarimSayfasi(Hesap hesap)
    {
        var sayfa = Tablo("Uçuşlarım", ["Tarih", "Sefer no", "Rota", "Kalkış", "Uçak", "Görev", "Durum"],
            out var tablo, out _);
        foreach (var satir in VeritabanindanOku(UcuslarimSorgusu, hesap.Ad))
            tablo.Rows.Add(satir.Cast<object>().ToArray());
        return sayfa;
    }

    private static List<string[]> VeritabanindanOku(string sorgu, string? ad = null)
    {
        using var baglanti = Veritabani.Ac();
        using var komut = new NpgsqlCommand(sorgu, baglanti);
        if (ad is not null) komut.Parameters.AddWithValue("ad", ad);
        using var okuyucu = komut.ExecuteReader();
        var liste = new List<string[]>();
        while (okuyucu.Read())
        {
            var satir = new string[okuyucu.FieldCount];
            for (int i = 0; i < satir.Length; i++)
                satir[i] = okuyucu.IsDBNull(i) ? "" : okuyucu.GetValue(i).ToString()!;
            liste.Add(satir);
        }
        return liste;
    }

    // Veritabanındaki bir listeyi salt okunur gösterir
    private static TabPage ListeSayfasi(string ad, string sorgu, params string[] sutunlar)
    {
        var sayfa = Tablo(ad, sutunlar, out var tablo, out _);
        if (sutunlar[^1] == "Uyarı") tablo.Columns[sutunlar.Length - 1].FillWeight = 260;
        sayfa.Tag = (Action)(() =>
        {
            tablo.Rows.Clear();
            foreach (var satir in VeritabanindanOku(sorgu))
            {
                int no = tablo.Rows.Add(satir.Cast<object>().ToArray());
                if (!satir[^1].StartsWith('⚠')) continue;
                tablo.Rows[no].DefaultCellStyle.BackColor = satir[^1].Contains(" bitti") ? EkranStili.Kirmizi : EkranStili.Sari;
                tablo.Rows[no].Cells[satir.Length - 1].ToolTipText = satir[^1];
            }
            tablo.ClearSelection();
        });
        return sayfa;
    }

    internal static TabPage Tablo(string ad, string[] sutunlar, out DataGridView tablo, out FlowLayoutPanel islem)
    {
        var sayfa = new TabPage(ad) { Padding = new Padding(16), BackColor = EkranStili.Krem };
        tablo = new DataGridView
        {
            Dock = DockStyle.Fill, ReadOnly = true, AllowUserToAddRows = false,
            AllowUserToResizeRows = false, AllowUserToResizeColumns = false,
            RowHeadersVisible = false, MultiSelect = false, BorderStyle = BorderStyle.None,
            BackgroundColor = Color.White, EnableHeadersVisualStyles = false,
            SelectionMode = DataGridViewSelectionMode.FullRowSelect,
            AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill
        };
        tablo.ColumnHeadersDefaultCellStyle.BackColor = EkranStili.Lacivert;
        tablo.ColumnHeadersDefaultCellStyle.ForeColor = Color.White;
        tablo.AlternatingRowsDefaultCellStyle.BackColor = Color.FromArgb(235, 239, 244);
        foreach (string baslik in sutunlar) tablo.Columns.Add(baslik, baslik);
        islem = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        sayfa.Controls.Add(tablo);
        sayfa.Controls.Add(islem);
        return sayfa;
    }

    internal static void Dugme(FlowLayoutPanel alan, string metin, Action tikla)
    {
        var dugme = new Button { Text = metin, AutoSize = true, Height = 34 };
        EkranStili.Dugme(dugme);
        dugme.Click += (_, _) => tikla();
        alan.Controls.Add(dugme);
    }

    internal static string[]? FormAc(Control sahip, string baslik, string[] etiketler, string[]? degerler = null)
    {
        using var form = new Form
        {
            Text = baslik, StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog,
            MaximizeBox = false, MinimizeBox = false, ClientSize = new Size(360, 57 * etiketler.Length + 58),
            BackColor = EkranStili.Krem
        };
        var alan = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, Padding = new Padding(14), FlowDirection = FlowDirection.TopDown, WrapContents = false
        };
        var kutular = new List<TextBox>();
        for (int i = 0; i < etiketler.Length; i++)
        {
            alan.Controls.Add(new Label { Text = etiketler[i], AutoSize = true });
            var kutu = new TextBox { Width = 312, Text = degerler?[i] ?? "", AccessibleName = etiketler[i] };
            kutular.Add(kutu);
            alan.Controls.Add(kutu);
        }
        Dugme(alan, "Kaydet", () =>
        {
            if (kutular.Any(k => string.IsNullOrWhiteSpace(k.Text)))
                MessageBox.Show(form, "Tüm alanları doldurun.");
            else
                form.DialogResult = DialogResult.OK;
        });
        form.Controls.Add(alan);
        return form.ShowDialog(sahip) == DialogResult.OK ? kutular.Select(k => k.Text.Trim()).ToArray() : null;
    }
}
