namespace proje;

// IOCC (Entegre Operasyon Kontrol Merkezi): alarmlar ve olay günlüğü.
// Her dakika yenilenir; "Otomatik yedek" açıksa rapor saatine 30 dk kala
// "göreve hazırım" bildirimi yapmamış personelin yerine nöbetçi atanır.
internal sealed class UcIocc : UserControl, IYenilenen
{
    private readonly DataGridView alarmlar = EkranStili.YeniTablo("Zaman", "Seviye", "Tür", "Açıklama");
    private readonly DataGridView olaylar = EkranStili.YeniTablo("Zaman", "Tür", "Açıklama");
    private readonly CheckBox otomatik = new() { Text = "Otomatik yedek ekip", AutoSize = true, Checked = true, Margin = new Padding(12, 9, 3, 3) };
    private readonly Label ozet = new() { AutoSize = true, Margin = new Padding(12, 10, 3, 3), ForeColor = EkranStili.Lacivert };
    private readonly System.Windows.Forms.Timer zamanlayici = new() { Interval = 60_000 };
    private readonly bool duzenleyebilir;

    public UcIocc(bool duzenleyebilir)
    {
        this.duzenleyebilir = duzenleyebilir;
        BackColor = EkranStili.Krem;
        Padding = new Padding(16);
        alarmlar.Columns[0].FillWeight = 22;
        alarmlar.Columns[1].FillWeight = 14;
        alarmlar.Columns[2].FillWeight = 20;
        olaylar.Columns[0].FillWeight = 20;
        olaylar.Columns[1].FillWeight = 18;

        var ust = new FlowLayoutPanel { Dock = DockStyle.Top, AutoSize = true };
        ust.Controls.Add(EkranStili.YeniDugme("Yenile", Yenile, anaIslem: false));
        if (duzenleyebilir)
        {
            ust.Controls.Add(EkranStili.YeniDugme("Seçili Personel İçin Yedek Ata", YedekAta));
            ust.Controls.Add(otomatik);
        }
        ust.Controls.Add(ozet);

        var bolme = new SplitContainer
        {
            Dock = DockStyle.Fill, Orientation = Orientation.Horizontal, SplitterDistance = 300, BackColor = EkranStili.Krem
        };
        bolme.Panel1.Controls.Add(alarmlar);
        bolme.Panel1.Controls.Add(EkranStili.Baslik("Aktif alarmlar"));
        bolme.Panel2.Controls.Add(olaylar);
        bolme.Panel2.Controls.Add(EkranStili.Baslik("Olay günlüğü (son 48 saat)"));
        Controls.Add(bolme);
        Controls.Add(ust);

        // Başka sayfaya geçilince zamanlayıcı durur, sayfa açılınca Yenile() yeniden başlatır
        zamanlayici.Tick += (_, _) => { if (Visible) Yenile(); else zamanlayici.Stop(); };
        Disposed += (_, _) => zamanlayici.Dispose();
    }

    public void Yenile()
    {
        zamanlayici.Start();
        if (duzenleyebilir && otomatik.Checked)
        {
            int atanan = Veritabani.Deger<int>("select iocc_otomatik_yedek()");
            if (atanan > 0) ozet.Tag = $"{DateTime.Now:HH:mm} itibarıyla {atanan} nöbetçi otomatik devreye alındı.";
        }

        alarmlar.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select to_char(zaman, 'DD.MM HH24:MI'), seviye, tur, mesaj, sefer_id, calisan_id
            from iocc_alarm order by seviye = 'Kritik' desc, zaman
            """))
        {
            int satir = alarmlar.Rows.Add(s[0], s[1], s[2], s[3]);
            alarmlar.Rows[satir].Tag = (s[4] as int?, s[5] as int?, (string)s[2]);
            alarmlar.Rows[satir].DefaultCellStyle.BackColor = (string)s[1] == "Kritik" ? EkranStili.Kirmizi : EkranStili.Sari;
        }

        olaylar.Rows.Clear();
        foreach (var s in Veritabani.Oku("""
            select to_char(zaman, 'DD.MM HH24:MI'), tur, aciklama from iocc_olay
            where zaman > now() - interval '48 hours' order by zaman desc limit 200
            """))
            olaylar.Rows.Add(s);

        int kritik = alarmlar.Rows.Cast<DataGridViewRow>().Count(r => Equals(r.Cells[1].Value, "Kritik"));
        ozet.Text = $"{kritik} kritik, {alarmlar.Rows.Count - kritik} uyarı • Son yenileme {DateTime.Now:HH:mm}"
            + (ozet.Tag is string bilgi ? "  •  " + bilgi : "");
        alarmlar.ClearSelection();
    }

    private void YedekAta()
    {
        if (alarmlar.SelectedRows.Count == 0 || alarmlar.SelectedRows[0].Tag is not (int sefer, int calisan, "Check-in yok" or "FTL ihlali"))
        {
            MessageBox.Show(this, "Listeden bir \"Check-in yok\" ya da \"FTL ihlali\" alarmı seçin.");
            return;
        }
        Veritabani.Dene(this, () =>
        {
            string? yeni = Veritabani.Deger<string>("select standby_devreye_al(@s, @c, 'IOCC tarafından elle')",
                ("s", sefer), ("c", calisan));
            MessageBox.Show(this, yeni is null ? "Uygun nöbetçi bulunamadı. Rötar Yönetimi ekranından ekip takası deneyin."
                                                : $"{yeni} göreve atandı.");
        });
        Yenile();
    }
}
