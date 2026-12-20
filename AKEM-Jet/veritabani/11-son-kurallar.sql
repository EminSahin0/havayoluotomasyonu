-- =====================================================================
-- Sefer akışı, geçmiş sefere bilet engeli, izin - görev devri,
-- ekip değişimi ve saatli vardiya planı
-- =====================================================================

-- ---------- 1) Sefer akışı: Planlandi -> Boarding -> Kalkti -> Indi ----------
-- Durum artık programın yerel dosyasında değil, sefer tablosunda tutulur.
create or replace function sefer_durum_degistir(p_sefer int, p_yeni text) returns text language plpgsql as $$
declare
    r record;
    diger text;
    kalkis timestamp;
begin
    select s.*, b.kuyruk_no, b.durum as ucak_durum, b.acheck_kalan, b.ucusa_engel into r
    from sefer s join bakim_durumu b on b.ucak_id = s.ucak_id where s.id = p_sefer for update of s;
    if not found then raise exception 'Sefer bulunamadı.' using errcode = 'P0001'; end if;
    kalkis := r.kalkis_zamani + make_interval(mins => r.gecikme_dakika);

    if p_yeni = 'Boarding' then
        if r.durum <> 'Planlandi' then
            raise exception 'Boarding yalnızca planlanmış bir sefer için başlatılabilir.' using errcode = 'P0001';
        end if;
        if kalkis > now() + interval '12 hours' then
            raise exception 'Boarding en erken kalkıştan 12 saat önce başlatılabilir (kalkış %).',
                to_char(kalkis, 'DD.MM.YYYY HH24:MI') using errcode = 'P0001';
        end if;
        update sefer set durum = 'Boarding' where id = p_sefer;
        return 'Boarding başladı. Havalimanı personeli yolcuları bindirebilir.';

    elsif p_yeni = 'Kalkti' then
        if r.durum <> 'Boarding' then
            raise exception 'Önce boarding başlatılmalı.' using errcode = 'P0001';
        end if;
        -- Bakım kontrolü kalkışta yapılır: uygun olmayan uçak havalanamaz
        if r.ucusa_engel then
            raise exception '% uçağında uçuşa engel açık arıza var. Önce bakım ekibi arızayı kapatmalı ya da uçak değiştirilmeli.',
                r.kuyruk_no using errcode = 'P0001';
        end if;
        if r.ucak_durum <> 'Aktif' then
            raise exception '% uçağı bakımda / hizmet dışı. Rötar Yönetimi ekranından uçağı değiştirin.', r.kuyruk_no using errcode = 'P0001';
        end if;
        if r.acheck_kalan <= 0 then
            raise exception '% uçağının A-check süresi dolmuş. Bakım yapılmadan kalkamaz.', r.kuyruk_no using errcode = 'P0001';
        end if;
        select sefer_no || ' ' || to_char(kalkis_zamani, 'DD.MM') into diger
        from sefer where ucak_id = r.ucak_id and durum = 'Kalkti' and id <> p_sefer limit 1;
        if diger is not null then
            raise exception '% uçağı hâlâ % seferinde havada görünüyor. Önce o seferin inişini kaydedin.',
                r.kuyruk_no, diger using errcode = 'P0001';
        end if;
        update sefer set durum = 'Kalkti', gercek_kalkis = now() where id = p_sefer;
        -- Kalkışa kadar karşılanmayan özel talepler açıkta kalmaz
        update yolcu_talebi t set durum = 'Reddedildi', aciklama = left(t.aciklama || ' (kalkışa kadar karşılanmadı)', 200)
        from bilet b where b.id = t.bilet_id and b.sefer_id = p_sefer and t.durum = 'Bekliyor';
        return 'Kalkış kaydedildi.';

    elsif p_yeni = 'Indi' then
        -- Havadaki uçağın inişi hiçbir bakım nedeniyle reddedilmez
        if r.durum <> 'Kalkti' then
            raise exception 'Yalnızca kalkmış bir seferin inişi kaydedilebilir.' using errcode = 'P0001';
        end if;
        update sefer set durum = 'Indi', gercek_inis = now() where id = p_sefer;
        update ucak set toplam_ucus_saati = toplam_ucus_saati + round(r.sure_dakika / 60.0, 1) where id = r.ucak_id;
        return format('İniş kaydedildi. %s uçuş saatine %s saat eklendi, A-check''e %s saat kaldı.', r.kuyruk_no,
                      round(r.sure_dakika / 60.0, 1), round(r.acheck_kalan - r.sure_dakika / 60.0, 1));
    end if;
    raise exception 'Geçersiz durum: %', p_yeni using errcode = 'P0001';
end $$;

create or replace function sefer_iptal_et(p_sefer int) returns int language plpgsql as $$
declare
    n int;
begin
    update sefer set durum = 'Iptal' where id = p_sefer and durum in ('Planlandi', 'Boarding');
    if not found then raise exception 'Kalkmış ya da kapanmış sefer iptal edilemez.' using errcode = 'P0001'; end if;
    update bilet set durum = 'Iptal', koltuk_no = null, check_in_yapildi = false, bindi = false,
           iptal_zamani = now(), iade_tutari = fiyat
    where sefer_id = p_sefer and durum = 'Aktif';
    get diagnostics n = row_count;
    insert into iocc_olay (tur, sefer_id, aciklama)
    values ('Iptal', p_sefer, format('Sefer iptal edildi, %s bilet iade edildi.', n));
    return n;
end $$;

-- Günü geçmiş ama kapatılmamış seferleri "Indi" yapar, check-in yapmış yolcularını bindi sayar (demo verisi için)
create or replace function gecmis_seferleri_kapat() returns int language plpgsql as $$
declare
    n int;
begin
    update bilet b set bindi = true from sefer s
    where s.id = b.sefer_id and b.durum = 'Aktif' and b.check_in_yapildi and not b.bindi
      and s.durum <> 'Iptal' and s.kalkis_zamani < current_date;
    update sefer set durum = 'Indi',
           gercek_kalkis = coalesce(gercek_kalkis, kalkis_zamani + make_interval(mins => gecikme_dakika)),
           gercek_inis = coalesce(gercek_inis, kalkis_zamani + make_interval(mins => gecikme_dakika + sure_dakika))
    where durum in ('Planlandi', 'Boarding', 'Kalkti') and kalkis_zamani < current_date
      and kalkis_zamani + make_interval(mins => gecikme_dakika + sure_dakika) < now();
    get diagnostics n = row_count;
    return n;
end $$;

-- ---------- 2) Geçmiş / kapanmış sefere bilet kesilemez ----------
create or replace function trg_bilet_satis_kontrol() returns trigger language plpgsql as $$
declare
    r record;
begin
    -- sunum verisi yüklenirken (10-sunum-verisi.sql) kontrol atlanır
    if current_setting('akem.veri_yukleme', true) = 'evet' then return new; end if;
    select sefer_no, durum, kalkis_zamani + make_interval(mins => gecikme_dakika) as kalkis into r
    from sefer where id = new.sefer_id;
    if r.durum <> 'Planlandi' then
        raise exception '% seferi satışa kapalı (durum: %).', r.sefer_no, r.durum using errcode = 'P0001';
    end if;
    if r.kalkis <= now() then
        raise exception '% seferinin kalkış saati geçti (%). Geçmiş sefere bilet kesilemez.', r.sefer_no,
            to_char(r.kalkis, 'DD.MM.YYYY HH24:MI') using errcode = 'P0001';
    end if;
    return new;
end $$;
drop trigger if exists bilet_satis_kontrol on bilet;
create trigger bilet_satis_kontrol before insert on bilet for each row execute function trg_bilet_satis_kontrol();

-- ---------- 3) Ekip değişimi ----------
-- 'Gorevlendirildi' 15 karakter; eski sütun 14 karakterdi ve yedek ataması hata veriyordu
alter table standby alter column durum type varchar(20);

-- Kişinin o günkü, henüz kalkmamış seferleri (değişiklik bu bloğun tamamına uygulanır)
create or replace function gunluk_gorev(p_calisan int, p_gun date) returns int[] language sql stable as $$
    select coalesce(array_agg(s.id order by s.kalkis_zamani), '{}')
    from sefer_ekibi se join sefer s on s.id = se.sefer_id
    where se.calisan_id = p_calisan and s.kalkis_zamani::date = p_gun and s.durum = 'Planlandi'
      and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
$$;

-- Aynı rütbedeki HERKESİ, uygun olup olmadığı ve nedeniyle listeler.
--   Uygun : o gün görevi yok, doğrudan atanabilir
--   Takas : o gün başka seferde; iki kişinin günlük görevleri yer değiştirir
--   Uygun değil : nedeni "aciklama" alanında
create or replace function ekip_degisim_adaylari(p_sefer int, p_calisan int)
returns table (calisan_id int, ad_soyad varchar, secenek text, aciklama text)
language plpgsql stable as $$
#variable_conflict use_column
declare
    gun date;
    model int;
    rol text;
    blok int[];
begin
    select s.kalkis_zamani::date, u.model_id, se.gorev into gun, model, rol
    from sefer_ekibi se join sefer s on s.id = se.sefer_id join ucak u on u.id = s.ucak_id
    where se.sefer_id = p_sefer and se.calisan_id = p_calisan;
    blok := gunluk_gorev(p_calisan, gun);

    return query
    with kisi as (
        select c.id, c.ad_soyad, p.calisan_id is not null as pilot,
               coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) as belge,
               gunluk_gorev(c.id, gun) as kendi,
               exists (select 1 from sefer_ekibi se join sefer s on s.id = se.sefer_id
                       where se.calisan_id = c.id and s.kalkis_zamani::date = gun and s.durum <> 'Iptal') as gorevli,
               exists (select 1 from sefer_ekibi se join sefer s on s.id = se.sefer_id
                       where se.calisan_id = c.id and s.kalkis_zamani::date = gun
                         and (s.durum in ('Boarding', 'Kalkti', 'Indi')
                              or s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) <= now())) as basladi,
               (select string_agg(s.sefer_no, ', ' order by s.kalkis_zamani) from sefer s
                where s.id = any (gunluk_gorev(c.id, gun))) as seferleri
        from calisan c
        left join pilot p on p.calisan_id = c.id
        left join kabin_memuru k on k.calisan_id = c.id
        where c.durum = 'Aktif' and c.id <> p_calisan and coalesce(p.rutbe, k.rutbe) = rol
    ), engel as (
        select k.*, case
            when exists (select 1 from izin i where i.calisan_id = k.id and i.durum = 'Onaylandi'
                         and gun between i.baslangic and i.bitis) then 'İzinli'
            when k.belge < gun then case when k.pilot then 'Sağlık raporu geçersiz' else 'Sertifika geçersiz' end
            when k.pilot and not exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = k.id and t.model_id = model)
                then 'Bu uçak tipine yetkisi yok'
            when k.basladi then 'Bugünkü görevine başladı'
            -- takasta diğer pilotun uçağına da yetki gerekir
            when k.gorevli and k.pilot and exists (
                select 1 from sefer s join ucak u on u.id = s.ucak_id where s.id = any (k.kendi)
                  and not exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = p_calisan and t.model_id = u.model_id))
                then 'Takas olmaz: mevcut pilotun ' || k.seferleri || ' uçağına yetkisi yok'
            end as neden
        from kisi k
    ), kural as (
        select e.*, case when e.neden is null then
                   coalesce(ftl_kontrol(e.id, blok, e.kendi),
                            case when e.gorevli then ftl_kontrol(p_calisan, e.kendi, blok) end) end as ftl
        from engel e
    )
    select q.id, q.ad_soyad,
           case when q.neden is not null or q.ftl is not null then 'Uygun değil' when q.gorevli then 'Takas' else 'Uygun' end,
           coalesce(q.neden, 'FTL: ' || q.ftl,
                    case when q.gorevli then q.seferleri || ' görevleriyle yer değiştirir'
                         when exists (select 1 from standby sb where sb.calisan_id = q.id and sb.tarih = gun and sb.durum = 'Bekliyor')
                         then 'Nöbetçi (standby)' else 'O gün görevi yok' end)
    from kural q
    order by case when q.neden is not null or q.ftl is not null then 3 when q.gorevli then 2 else 1 end, q.ad_soyad;
end $$;

create or replace function ekip_degistir(p_sefer int, p_eski int, p_yeni int) returns text language plpgsql as $$
declare
    gun date;
    rol text;
    blok int[];
    diger int[];
    secenek_ text;
    neden_ text;
begin
    select s.kalkis_zamani::date, se.gorev into gun, rol
    from sefer_ekibi se join sefer s on s.id = se.sefer_id where se.sefer_id = p_sefer and se.calisan_id = p_eski;
    if not found then raise exception 'Bu kişi artık seferin ekibinde değil. Listeyi yenileyin.' using errcode = 'P0001'; end if;
    blok := gunluk_gorev(p_eski, gun);
    if not p_sefer = any (blok) then
        raise exception 'Kalkış saati geçmiş ya da boarding başlamış seferin ekibi değiştirilemez.' using errcode = 'P0001';
    end if;
    select a.secenek, a.aciklama into secenek_, neden_ from ekip_degisim_adaylari(p_sefer, p_eski) a where a.calisan_id = p_yeni;
    if secenek_ is null or secenek_ = 'Uygun değil' then
        raise exception 'Bu değişiklik yapılamaz: %', coalesce(neden_, 'rütbe uyuşmuyor') using errcode = 'P0001';
    end if;
    diger := gunluk_gorev(p_yeni, gun);
    delete from sefer_ekibi where (calisan_id = p_eski and sefer_id = any (blok)) or (calisan_id = p_yeni and sefer_id = any (diger));
    insert into sefer_ekibi (sefer_id, calisan_id, gorev)
    select x, p_yeni, rol from unnest(blok) x union all select x, p_eski, rol from unnest(diger) x;
    update standby set durum = 'Gorevlendirildi', sefer_id = p_sefer where calisan_id = p_yeni and tarih = gun and durum = 'Bekliyor';
    insert into iocc_olay (tur, sefer_id, aciklama)
    values ('Ekip Degisimi', p_sefer, format('%s yerine %s (%s)%s.', (select ad_soyad from calisan where id = p_eski),
            (select ad_soyad from calisan where id = p_yeni), rol, case when secenek_ = 'Takas' then ', görevler takas edildi' else '' end));
    return format('%s sefer %s kişisine geçti.', cardinality(blok), (select ad_soyad from calisan where id = p_yeni))
           || case when secenek_ = 'Takas' then format(' Karşılığında %s sefer devralındı.', cardinality(diger)) else '' end;
end $$;

-- ---------- 4) İzin onayı: planlı uçuşlar yedeğe devredilir ----------
create or replace function izin_gorevleri(p_izin int)
returns table (gun date, seferler text, gorev text, blok int[]) language sql stable as $$
    select s.kalkis_zamani::date, string_agg(s.sefer_no, ', ' order by s.kalkis_zamani), min(se.gorev),
           array_agg(s.id order by s.kalkis_zamani)
    from izin i join sefer_ekibi se on se.calisan_id = i.calisan_id join sefer s on s.id = se.sefer_id
    where i.id = p_izin and s.kalkis_zamani::date between i.baslangic and i.bitis
      and s.durum = 'Planlandi' and s.kalkis_zamani > now()
    group by 1 order by 1
$$;

-- Yıllık / mazeret / eğitim: her görev günü için yedek bulunamazsa izin ONAYLANMAZ.
-- Rapor (hastalık): reddedilemez; yedek yoksa sefer eksik ekiple kalır ve IOCC alarmı oluşur.
create or replace function izin_onayla(p_izin int, p_onaylayan int) returns text language plpgsql as $$
declare
    i record;
    g record;
    aday record;
    yedek int;
    nobetci text;
    mesaj text := '';
begin
    select z.*, c.ad_soyad into i from izin z join calisan c on c.id = z.calisan_id
    where z.id = p_izin and z.durum = 'Bekliyor' and z.calisan_id <> p_onaylayan for update of z;
    if not found then
        raise exception 'Sadece başkasına ait ve onay bekleyen bir izin onaylanabilir.' using errcode = 'P0001';
    end if;
    delete from standby where calisan_id = i.calisan_id and tarih between i.baslangic and i.bitis and durum = 'Bekliyor';
    delete from vardiya where calisan_id = i.calisan_id and tarih between i.baslangic and i.bitis;

    for g in select * from izin_gorevleri(p_izin) loop
        yedek := null;
        for aday in select * from ekip_adaylari(g.blok, g.gorev, array[i.calisan_id]) loop
            if ftl_kontrol(aday.calisan_id, g.blok) is null then yedek := aday.calisan_id; exit; end if;
        end loop;
        -- Boşta kimse yoksa nöbetçiler (standby) denenir; nöbetçi görevin tamamını devralmalıdır
        if yedek is null then
            nobetci := standby_devreye_al(g.blok[1], i.calisan_id, 'izin');
            if nobetci is not null and not exists (select 1 from sefer_ekibi se where se.calisan_id = i.calisan_id and se.sefer_id = any (g.blok)) then
                mesaj := mesaj || format(E'\n%s %s → %s (nöbetçi)', to_char(g.gun, 'DD.MM'), g.seferler, nobetci);
                continue;
            end if;
        end if;
        if yedek is null and i.tur <> 'Rapor' then
            raise exception 'İzin onaylanmadı: % tarihli % görevi için uygun yedek yok. Önce Ekip Planlama ekranından ekip değiştirilmeli.',
                to_char(g.gun, 'DD.MM.YYYY'), g.seferler using errcode = 'P0001';
        end if;
        delete from sefer_ekibi where calisan_id = i.calisan_id and sefer_id = any (g.blok);
        delete from ekip_checkin where calisan_id = i.calisan_id and gun = g.gun;
        if yedek is null then
            insert into iocc_olay (tur, sefer_id, aciklama)
            values ('Eksik Ekip', g.blok[1], format('%s raporlu, %s %s görevi için yedek bulunamadı.', i.ad_soyad, to_char(g.gun, 'DD.MM'), g.seferler));
            mesaj := mesaj || format(E'\n%s %s: yedek bulunamadı, IOCC''ye bildirildi', to_char(g.gun, 'DD.MM'), g.seferler);
        else
            insert into sefer_ekibi (sefer_id, calisan_id, gorev) select x, yedek, g.gorev from unnest(g.blok) x;
            insert into iocc_olay (tur, sefer_id, aciklama)
            values ('Izin Devri', g.blok[1], format('%s izinli, %s %s görevi %s kişisine devredildi.', i.ad_soyad,
                    to_char(g.gun, 'DD.MM'), g.seferler, (select ad_soyad from calisan where id = yedek)));
            mesaj := mesaj || format(E'\n%s %s → %s', to_char(g.gun, 'DD.MM'), g.seferler, (select ad_soyad from calisan where id = yedek));
        end if;
    end loop;
    update izin set durum = 'Onaylandi', onaylayan_id = p_onaylayan where id = p_izin;
    return case when mesaj = '' then 'İzin onaylandı. Bu tarihlerde planlı uçuşu yoktu.' else 'İzin onaylandı. Devredilen görevler:' || mesaj end;
end $$;

-- ---------- 5) Saatli vardiya planı ----------
create or replace function vardiya_baslangici(p_tarih date, p_tur text) returns timestamp language sql immutable as $$
    select p_tarih + case p_tur when 'Sabah' then time '05:00' when 'Aksam' then time '13:00' else time '21:00' end
$$;

-- Kurallar: izinliye vardiya yok, iki vardiya arası en az 11 saat, 7 günde en fazla 6 vardiya (her vardiya 8 saat)
create or replace function vardiya_uygun_mu(p_calisan int, p_tarih date, p_tur text, p_haric int default 0)
returns text language sql stable as $$
    select case
        when exists (select 1 from izin i where i.calisan_id = p_calisan and i.durum = 'Onaylandi'
                     and p_tarih between i.baslangic and i.bitis) then 'Bu tarihte izinli'
        when exists (select 1 from vardiya v where v.calisan_id = p_calisan and v.id <> p_haric and v.tarih = p_tarih)
            then 'Bu tarihte zaten vardiyası var'
        when exists (select 1 from vardiya v where v.calisan_id = p_calisan and v.id <> p_haric
                     and v.tarih between p_tarih - 1 and p_tarih + 1
                     and abs(extract(epoch from vardiya_baslangici(v.tarih, v.tur) - vardiya_baslangici(p_tarih, p_tur))) < 19 * 3600)
            then 'İki vardiya arasında en az 11 saat dinlenme olmalı'
        when (select count(*) from vardiya v where v.calisan_id = p_calisan and v.id <> p_haric
              and date_trunc('week', v.tarih) = date_trunc('week', p_tarih)) >= 6 then 'Haftada en fazla 6 vardiya verilebilir'
    end
$$;

create or replace function trg_vardiya_kural() returns trigger language plpgsql as $$
declare
    hata text := vardiya_uygun_mu(new.calisan_id, new.tarih, new.tur, new.id);
begin
    if hata is not null then
        raise exception '% (%): %', (select ad_soyad from calisan where id = new.calisan_id),
            to_char(new.tarih, 'DD.MM.YYYY'), hata using errcode = 'P0001';
    end if;
    return new;
end $$;
drop trigger if exists vardiya_kural on vardiya;
create trigger vardiya_kural before insert or update on vardiya for each row execute function trg_vardiya_kural();

-- Boş günleri doldurur: herkes hafta boyunca aynı vardiyada, haftada bir gün izinli, vardiya her hafta döner
create or replace function vardiya_planla(p_departman int, p_ilk date, p_son date) returns int language plpgsql as $$
declare
    r record;
    toplam int := 0;
begin
    for r in
        select c.id, g::date as tarih,
               (array['Sabah', 'Aksam', 'Gece'])[1 + ((c.sira + extract(week from g)::int) % 3)] as tur
        from (select id, row_number() over (order by id)::int as sira from calisan
              where departman_id = p_departman and durum = 'Aktif') c
        cross join generate_series(p_ilk, p_son, interval '1 day') g
        where extract(isodow from g)::int <> 1 + c.sira % 7
        order by 2, 1
    loop
        if vardiya_uygun_mu(r.id, r.tarih, r.tur) is null then
            insert into vardiya (calisan_id, tarih, tur) values (r.id, r.tarih, r.tur);
            toplam := toplam + 1;
        end if;
    end loop;
    return toplam;
end $$;
