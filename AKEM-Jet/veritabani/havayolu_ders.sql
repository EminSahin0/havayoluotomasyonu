--
-- PostgreSQL database dump
--

\restrict HEDT2fZImMGXzPu8sLBG64FBcwGTRKVlq6RM1EuTdwV1mwfg6RIlqyJkWOayfUq

-- Dumped from database version 17.10
-- Dumped by pg_dump version 17.10

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- Name: akem_anahtar(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.akem_anahtar() RETURNS bytea
    LANGUAGE plpgsql STABLE
    AS $$
declare
    a text := current_setting('akem.anahtar', true);
begin
    if coalesce(a, '') = '' then
        raise exception 'Kişisel veri anahtarı tanımlı değil (set akem.anahtar = ...)' using errcode = 'P0001';
    end if;
    return digest(a, 'sha256');
end $$;


--
-- Name: FUNCTION akem_anahtar(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.akem_anahtar() IS 'Oturumdaki akem.anahtar ayarından AES anahtarı üretir; yoksa hata verir';


--
-- Name: coz(bytea); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.coz(p bytea) RETURNS text
    LANGUAGE sql STABLE STRICT
    AS $$
    select convert_from(decrypt_iv(p, akem_anahtar(),
                        substring(hmac('akem-iv', akem_anahtar(), 'sha256') from 1 for 16), 'aes-cbc/pad:pkcs'), 'UTF8')
$$;


--
-- Name: FUNCTION coz(p bytea); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.coz(p bytea) IS 'Şifreyi çözer. Önce: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; sonra select coz(tc) from yolcu;';


--
-- Name: ekip_adaylari(integer[], text, integer[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_adaylari(p_blok integer[], p_gorev text, p_haric integer[] DEFAULT '{}'::integer[]) RETURNS TABLE(calisan_id integer, ad_soyad character varying, yuk integer)
    LANGUAGE plpgsql STABLE
    AS $$
#variable_conflict use_column
begin
    return query
    with b as (
        select min(s.kalkis_zamani)::date as gun, min(u.model_id) as model
        from sefer s join ucak u on u.id = s.ucak_id where s.id = any (p_blok)
    ), yakin as (
        -- bloğun gününden ±6 gün içindeki görevler: iş yükü ve aynı gün meşguliyet
        select se.calisan_id, count(distinct s.kalkis_zamani::date)::int as yuk,
               bool_or(s.kalkis_zamani::date = b.gun and s.id <> all (p_blok)) as mesgul
        from b join sefer s on s.kalkis_zamani >= b.gun - 6 and s.kalkis_zamani < b.gun + 7
        join sefer_ekibi se on se.sefer_id = s.id
        group by se.calisan_id
    )
    select c.id, c.ad_soyad, coalesce(y.yuk, 0)
    from calisan c cross join b
    left join yakin y on y.calisan_id = c.id
    left join pilot p on p.calisan_id = c.id
    left join kabin_memuru k on k.calisan_id = c.id
    where c.durum = 'Aktif' and c.id <> all (p_haric)
      and coalesce(p.rutbe, k.rutbe) = p_gorev
      and coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) >= b.gun
      and (p.calisan_id is null or exists (
            select 1 from pilot_tip_yetkisi t where t.pilot_id = c.id and t.model_id = b.model))
      and not exists (select 1 from izin i where i.calisan_id = c.id and i.durum = 'Onaylandi'
                      and b.gun between i.baslangic and i.bitis)
      and not coalesce(y.mesgul, false)
      and not exists (select 1 from standby sb where sb.calisan_id = c.id and sb.tarih = b.gun
                      and sb.durum = 'Bekliyor')
    order by 3, c.id
    ;
end $$;


--
-- Name: ekip_blok_ata(integer[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_blok_ata(p_blok integer[]) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
    kabin int;
    rol record;
    aday record;
    secilen int[] := '{}';
    gorevler text[] := '{}';
    n int;
begin
    select m.min_kabin_memuru into kabin
    from sefer s join ucak u on u.id = s.ucak_id join ucak_model m on m.id = u.model_id
    where s.id = p_blok[1];

    for rol in select * from (values ('Kaptan', 1, 1), ('Birinci Subay', 1, 2),
                                     ('Kabin Amiri', 1, 3), ('Kabin Memuru', kabin - 1, 4)) v(gorev, adet, sira)
               order by sira loop
        n := 0;
        continue when rol.adet <= 0;
        for aday in select * from ekip_adaylari(p_blok, rol.gorev, secilen) loop
            if ftl_kontrol(aday.calisan_id, p_blok) is null then
                secilen := secilen || aday.calisan_id;
                gorevler := gorevler || rol.gorev;
                n := n + 1;
                exit when n = rol.adet;
            end if;
        end loop;
        if n < rol.adet then return 0; end if;
    end loop;

    perform set_config('akem.ftl_denetlendi', 'evet', true);
    insert into sefer_ekibi (sefer_id, calisan_id, gorev)
    select s, c.id, c.gorev
    from unnest(p_blok) s cross join unnest(secilen, gorevler) c(id, gorev);
    perform set_config('akem.ftl_denetlendi', 'hayir', true);
    return cardinality(secilen) * cardinality(p_blok);
end $$;


--
-- Name: ekip_degisim_adaylari(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_degisim_adaylari(p_sefer integer, p_calisan integer) RETURNS TABLE(calisan_id integer, ad_soyad character varying, secenek text, aciklama text)
    LANGUAGE plpgsql STABLE
    AS $$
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


--
-- Name: ekip_degistir(integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_degistir(p_sefer integer, p_eski integer, p_yeni integer) RETURNS text
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: ekip_gorevleri(integer, integer[], integer[], integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_gorevleri(p_calisan integer DEFAULT NULL::integer, p_ek integer[] DEFAULT '{}'::integer[], p_haric integer[] DEFAULT '{}'::integer[], p_rotar_sefer integer DEFAULT NULL::integer, p_rotar_dk integer DEFAULT 0) RETURNS TABLE(calisan_id integer, gun date, gorev_bas timestamp without time zone, gorev_bit timestamp without time zone, sektor integer, fdp_dk integer, ucus_dk integer, dinlenme_dk integer, gerekli_dinlenme_dk integer, gorev_7g_dk integer, ucus_28g_dk integer, ucus_365g_dk integer, ihlal text)
    LANGUAGE plpgsql STABLE
    AS $$
#variable_conflict use_column
begin
    return query
    with atama as (
        -- iki ayrı dal: tek kişi sorgulanınca calisan_id indeksi kullanılsın
        select se.calisan_id, se.sefer_id
        from sefer_ekibi se
        where p_calisan is not null and se.calisan_id = p_calisan and se.sefer_id <> all (p_haric)
        union
        select se.calisan_id, se.sefer_id
        from sefer_ekibi se
        where p_calisan is null
        union
        select p_calisan, x from unnest(p_ek) x where p_calisan is not null
    ), ucus as (
        select a.calisan_id,
               -- varsayımsal rötar: o sefer ve aynı uçağın o günkü sonraki seferleri gecikir
               s.kalkis_zamani + make_interval(mins =>
                   case when s.id = r.id then p_rotar_dk
                        -- rötar zaten kaydedildiyse gerçek (zincirleme) gecikmeler kullanılır
                        when r.id is not null and r.gecikme_dakika <> p_rotar_dk and s.ucak_id = r.ucak_id
                             and s.kalkis_zamani::date = r.kalkis_zamani::date and s.kalkis_zamani > r.kalkis_zamani
                        then greatest(s.gecikme_dakika, p_rotar_dk)
                        else s.gecikme_dakika end) as kalkis,
               s.sure_dakika
        from atama a join sefer s on s.id = a.sefer_id
        left join sefer r on r.id = p_rotar_sefer
        where s.durum <> 'Iptal'
    ), gunluk as (
        select u.calisan_id, u.kalkis::date as gun,
               min(u.kalkis) - interval '60 minutes' as bas,
               max(u.kalkis + make_interval(mins => u.sure_dakika)) + interval '30 minutes' as bit,
               count(*)::int as sektor, sum(u.sure_dakika)::int as ucus
        from ucus u group by 1, 2
    ), sureli as (
        select g.*, (extract(epoch from g.bit - g.bas) / 60)::int as fdp from gunluk g
    ), pencere as (
        select s.*,
               (extract(epoch from s.bas - lag(s.bit) over w) / 60)::int as dinlenme,
               greatest(720, lag(s.fdp) over w) as gerekli,
               sum(s.fdp) over (partition by s.calisan_id order by s.gun
                                range between interval '6 days' preceding and current row)::int as g7,
               sum(s.ucus) over (partition by s.calisan_id order by s.gun
                                 range between interval '27 days' preceding and current row)::int as u28,
               sum(s.ucus) over (partition by s.calisan_id order by s.gun
                                 range between interval '364 days' preceding and current row)::int as u365
        from sureli s
        window w as (partition by s.calisan_id order by s.gun)
    )
    select p.calisan_id, p.gun, p.bas, p.bit, p.sektor, p.fdp, p.ucus, p.dinlenme, p.gerekli,
           p.g7, p.u28, p.u365,
           nullif(concat_ws('; ',
               case when p.fdp > 780 then 'Görev süresi 13 saati aşıyor' end,
               case when p.dinlenme < p.gerekli then 'Yasal dinlenme süresi yetersiz' end,
               case when p.g7 > 3600 then '7 günde 60 görev saati aşıldı' end,
               case when p.u28 > 6000 then '28 günde 100 uçuş saati aşıldı' end,
               case when p.u365 > 54000 then 'Yılda 900 uçuş saati aşıldı' end), '')
    from pencere p
    ;
end $$;


--
-- Name: ekip_kaydirma_adaylari(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_kaydirma_adaylari(p_sefer integer, p_calisan integer) RETURNS TABLE(calisan_id integer, ad_soyad character varying, tur text, diger_sefer integer, aciklama text)
    LANGUAGE plpgsql STABLE
    AS $$
#variable_conflict use_column
declare
    blok int[] := sefer_blogu(p_sefer, p_calisan);
    rol text;
    gun date;
    model int;
begin
    select se.gorev, s.kalkis_zamani::date, u.model_id into rol, gun, model
    from sefer_ekibi se join sefer s on s.id = se.sefer_id join ucak u on u.id = s.ucak_id
    where se.sefer_id = p_sefer and se.calisan_id = p_calisan;

    return query
    select sb.calisan_id, c.ad_soyad, 'Nöbetçi'::text, null::int,
           case sb.yer when 'Ev' then 'Evde nöbetçi' else 'Havalimanında nöbetçi' end
           || ' ' || to_char(sb.baslangic, 'HH24:MI') || '-' || to_char(sb.bitis, 'HH24:MI')
    from standby sb
    join calisan c on c.id = sb.calisan_id
    left join pilot p on p.calisan_id = c.id
    left join kabin_memuru k on k.calisan_id = c.id
    where sb.tarih = gun and sb.durum = 'Bekliyor' and coalesce(p.rutbe, k.rutbe) = rol
      and (select (min(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) - interval '60 minutes')::time
           from sefer s where s.id = any (blok)) between sb.baslangic and sb.bitis
      and (p.calisan_id is null or exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = c.id and t.model_id = model))
      and ftl_kontrol(sb.calisan_id, blok) is null
    order by (sb.yer = 'Havalimani') desc;

    return query
    select x.calisan_id, c.ad_soyad, 'Takas'::text, x.sefer_id, x.sefer_no || ' ' || to_char(x.kalkis_zamani, 'HH24:MI') || ' ekibinden'
    from (
        select distinct on (se.calisan_id) se.calisan_id, s.id as sefer_id, s.sefer_no, s.kalkis_zamani
        from sefer_ekibi se join sefer s on s.id = se.sefer_id
        join sefer h on h.id = p_sefer
        where se.gorev = rol and se.calisan_id <> p_calisan and s.id <> all (blok)
          and s.kalkis_zamani::date = gun and s.kalkis_id = h.kalkis_id and s.durum = 'Planlandi'
          and s.kalkis_zamani > now()
        order by se.calisan_id, s.kalkis_zamani
    ) x
    join calisan c on c.id = x.calisan_id
    join sefer s2 on s2.id = x.sefer_id join ucak u2 on u2.id = s2.ucak_id
    where (rol not in ('Kaptan', 'Birinci Subay')
           or (exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = x.calisan_id and t.model_id = model)
               and exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = p_calisan and t.model_id = u2.model_id)))
      and ftl_kontrol(x.calisan_id, blok, sefer_blogu(x.sefer_id, x.calisan_id)) is null
      and ftl_kontrol(p_calisan, sefer_blogu(x.sefer_id, x.calisan_id), blok) is null
    limit 8;
end $$;


--
-- Name: ekip_planla(date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_planla(p_ilk date, p_son date) RETURNS TABLE(eklenen integer, eksik integer)
    LANGUAGE plpgsql
    AS $$
declare
    g record;
    blok int[];
    rota int[];
    blok_bas timestamp;
    rota_bas timestamp;
    rota_bit timestamp;
    i int;
    sonuc int;
begin
    eklenen := 0; eksik := 0;
    for g in
        select s.ucak_id, s.kalkis_zamani::date as gun,
               array_agg(s.id order by s.kalkis_zamani) as seferler,
               array_agg(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) order by s.kalkis_zamani) as kalkislar,
               array_agg(s.sure_dakika order by s.kalkis_zamani) as sureler,
               array_agg(h.sehir = 'İstanbul' order by s.kalkis_zamani) as ussten
        from sefer s join havalimani h on h.id = s.kalkis_id
        where s.kalkis_zamani::date between p_ilk and p_son and s.durum <> 'Iptal'
          and not exists (select 1 from sefer_ekibi se where se.sefer_id = s.id)
        group by 1, 2
        order by 2, min(s.kalkis_zamani)
    loop
        blok := '{}';
        rota := '{}';
        for i in 1 .. cardinality(g.seferler) + 1 loop
            -- yeni rotasyon üsten kalkışla başlar (i = n + 1: günün sonu)
            if cardinality(rota) > 0 and (i > cardinality(g.seferler) or g.ussten[i]) then
                if cardinality(blok) > 0 and (cardinality(blok) + cardinality(rota) > 4
                                              or rota_bit - blok_bas > interval '13 hours') then
                    sonuc := ekip_blok_ata(blok);
                    if sonuc = 0 then eksik := eksik + cardinality(blok); else eklenen := eklenen + sonuc; end if;
                    blok := '{}';
                end if;
                if cardinality(blok) = 0 then blok_bas := rota_bas; end if;
                blok := blok || rota;
                rota := '{}';
            end if;
            exit when i > cardinality(g.seferler);
            if cardinality(rota) = 0 then rota_bas := g.kalkislar[i] - interval '60 minutes'; end if;
            rota := rota || g.seferler[i];
            rota_bit := g.kalkislar[i] + make_interval(mins => g.sureler[i]) + interval '30 minutes';
        end loop;
        if cardinality(blok) > 0 then
            sonuc := ekip_blok_ata(blok);
            if sonuc = 0 then eksik := eksik + cardinality(blok); else eklenen := eklenen + sonuc; end if;
        end if;
    end loop;
    return next;
end $$;


--
-- Name: ekip_takas(integer, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ekip_takas(p_sefer integer, p_calisan integer, p_diger_sefer integer, p_diger integer) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
    blok1 int[] := sefer_blogu(p_sefer, p_calisan);
    blok2 int[] := sefer_blogu(p_diger_sefer, p_diger);
    rol text;
begin
    select gorev into rol from sefer_ekibi where sefer_id = p_sefer and calisan_id = p_calisan;
    delete from sefer_ekibi where (calisan_id = p_calisan and sefer_id = any (blok1))
                               or (calisan_id = p_diger and sefer_id = any (blok2));
    insert into sefer_ekibi (sefer_id, calisan_id, gorev)
    select x, p_diger, rol from unnest(blok1) x
    union all
    select x, p_calisan, rol from unnest(blok2) x;
    insert into iocc_olay (tur, sefer_id, aciklama)
    select 'Ekip Takasi', p_sefer,
           format('%s (%s) ile %s (%s) görevleri değiştirildi.',
                  (select ad_soyad from calisan where id = p_calisan), (select sefer_no from sefer where id = p_sefer),
                  (select ad_soyad from calisan where id = p_diger), (select sefer_no from sefer where id = p_diger_sefer));
end $$;


--
-- Name: ftl_kontrol(integer, integer[], integer[], integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ftl_kontrol(p_calisan integer, p_ek integer[] DEFAULT '{}'::integer[], p_haric integer[] DEFAULT '{}'::integer[], p_rotar_sefer integer DEFAULT NULL::integer, p_rotar_dk integer DEFAULT 0) RETURNS text
    LANGUAGE plpgsql STABLE
    AS $$
declare
    sonuc text;
begin
    with gunler as (
        select kalkis_zamani::date as gun from sefer
        where id = any (p_ek || p_haric) or id = p_rotar_sefer
    ), aralik as (select min(gun) as ilk, max(gun) + 27 as son from gunler),
    yeni as (select * from ekip_gorevleri(p_calisan, p_ek, p_haric, p_rotar_sefer, p_rotar_dk)),
    eski as (select * from ekip_gorevleri(p_calisan))
    select string_agg(distinct to_char(y.gun, 'DD.MM') || ': ' || y.ihlal, ' | ') into sonuc
    from yeni y cross join aralik a
    left join eski e on e.gun = y.gun
    where y.gun between a.ilk and a.son and y.ihlal is not null
      and (e.ihlal is null or y.ihlal <> e.ihlal
           or y.fdp_dk > e.fdp_dk or y.ucus_28g_dk > e.ucus_28g_dk
           or coalesce(y.dinlenme_dk, 99999) < coalesce(e.dinlenme_dk, 99999))
    ;
    return sonuc;
end $$;


--
-- Name: FUNCTION ftl_kontrol(p_calisan integer, p_ek integer[], p_haric integer[], p_rotar_sefer integer, p_rotar_dk integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.ftl_kontrol(p_calisan integer, p_ek integer[], p_haric integer[], p_rotar_sefer integer, p_rotar_dk integer) IS 'Bir kişiye seferler eklenirse/çıkarılırsa FTL ihlali olur mu';


--
-- Name: gecmis_seferleri_kapat(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gecmis_seferleri_kapat() RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: gelir_analizi(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gelir_analizi(p_sezon integer) RETURNS TABLE(id integer, sefer_no text, rota text, model text, kapasite integer, gunluk_talep integer, gecmis_ort numeric, tahmin integer, doluluk integer, onerilen_model text, fiyat numeric, sezon_fiyati numeric, onerilen_fiyat numeric, satilan integer, satis_geliri numeric, sezon text, sezon_carpani numeric, rota_uzun text)
    LANGUAGE sql STABLE
    AS $$
    with sezon as (
        select coalesce(max(z.ad), 'Tanımsız') as ad, coalesce(max(z.carpan), 1) as fiyat, coalesce(max(z.talep_carpani), 1) as talep,
               case when p_sezon is null then current_date else max(z.baslangic) end as ilk,
               case when p_sezon is null then current_date + 13 else max(z.bitis) end as son
        from (select * from sezon_tarifesi t
              where case when p_sezon is null then current_date + 7 between t.baslangic and t.bitis else t.id = p_sezon end
              order by t.id desc limit 1) z
    ), gecmis as (
        select s.program_id, avg((select count(*) from bilet b where b.sefer_id = s.id and b.durum = 'Aktif')) as ort
        from sefer s where s.kalkis_zamani >= current_date - 14 and s.kalkis_zamani < current_date
        group by s.program_id
    ), satis as (
        select s.program_id, count(*) as adet, sum(b.fiyat) as gelir
        from sezon z join sefer s on s.kalkis_zamani >= z.ilk and s.kalkis_zamani < z.son + 1
        join bilet b on b.sefer_id = s.id and b.durum = 'Aktif'
        group by s.program_id
    ), temel as (
        select p.id, p.sefer_no, hk.kod || ' → ' || hv.kod as rota, m.ad as model, m.toplam_koltuk as kapasite, p.fiyat,
               h.gunluk_talep, round(coalesce(g.ort, 0), 1) as gecmis_ort,
               -- tahmin: baz talep x sezon talep çarpanı; gerçekleşen satış daha yüksekse o esas alınır
               greatest(round(h.gunluk_talep * z.talep), round(coalesce(g.ort, 0)))::int as tahmin,
               hv.ulke <> 'Türkiye' or hk.ulke <> 'Türkiye' as dis_hat,
               coalesce(st.adet, 0) as adet, coalesce(st.gelir, 0) as gelir, z.ad as sezon, z.fiyat as carpan,
               -- ekranda: havalimanı adı (kodu), ör. Esenboğa (ESB) → İstanbul (IST)
               replace(hk.ad, ' Havalimanı', '') || ' (' || hk.kod || ') → ' || replace(hv.ad, ' Havalimanı', '') || ' (' || hv.kod || ')' as rota_uzun
        from sefer_programi p
        join havalimani hk on hk.id = p.kalkis_id join havalimani hv on hv.id = p.varis_id
        join ucak_model m on m.id = p.model_id
        left join hat_talebi h on h.program_id = p.id
        left join gecmis g on g.program_id = p.id
        left join satis st on st.program_id = p.id
        cross join sezon z
        where p.aktif
    )
    select t.id, t.sefer_no, t.rota, t.model, t.kapasite, t.gunluk_talep, t.gecmis_ort, t.tahmin,
           round(100.0 * t.tahmin / t.kapasite)::int,
           coalesce((select m2.ad from ucak_model m2
                     where m2.toplam_koltuk >= t.tahmin * 1.05 and (not t.dis_hat or m2.ad <> '42-600')
                     order by m2.toplam_koltuk limit 1),
                    (select m3.ad from ucak_model m3 order by m3.toplam_koltuk desc limit 1)),
           t.fiyat, round(t.fiyat * t.carpan),
           round(t.fiyat * case when 1.0 * t.tahmin / t.kapasite >= 0.95 then 1.15
                                when 1.0 * t.tahmin / t.kapasite >= 0.85 then 1.08
                                when 1.0 * t.tahmin / t.kapasite < 0.50 then 0.88
                                when 1.0 * t.tahmin / t.kapasite < 0.65 then 0.95 else 1 end / 10) * 10,
           t.adet::int, t.gelir, t.sezon, t.carpan, t.rota_uzun
    from temel t
$$;


--
-- Name: gelir_istek(text, integer, jsonb, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gelir_istek(p_tur text, p_hedef integer, p_veri jsonb, p_isteyen integer) RETURNS void
    LANGUAGE plpgsql
    AS $$
declare
    k text; e text; y text; v jsonb := p_veri;
begin
    if p_tur in ('Fiyat', 'Ucak', 'Talep') then
        select a.sefer_no || ' ' || a.rota || case p_tur when 'Fiyat' then ' fiyatı' when 'Ucak' then ' uçak modeli' else ' baz talebi' end,
               case p_tur when 'Fiyat' then a.fiyat::int || ' TL' when 'Ucak' then a.model else coalesce(a.gunluk_talep, 0) || ' yolcu/gün' end,
               case p_tur when 'Fiyat' then a.onerilen_fiyat::int || ' TL' when 'Ucak' then a.onerilen_model else (p_veri ->> 'talep') || ' yolcu/gün' end,
               case p_tur when 'Fiyat' then jsonb_build_object('fiyat', a.onerilen_fiyat)
                          when 'Ucak' then jsonb_build_object('model', a.onerilen_model) else p_veri end
        into k, e, y, v
        from gelir_analizi(null) a where a.id = p_hedef;
        if k is null then raise exception 'Aktif hat bulunamadı.'; end if;
    elsif p_tur = 'Sezon' then
        y := format('%s: %s – %s, fiyat ×%s, talep ×%s', p_veri ->> 'ad', to_char((p_veri ->> 'bas')::date, 'DD.MM.YYYY'),
                    to_char((p_veri ->> 'bit')::date, 'DD.MM.YYYY'), p_veri ->> 'carpan', p_veri ->> 'talep');
        if p_hedef is null then
            k := 'Yeni sezon'; e := '-';
        else
            select 'Sezon: ' || z.ad, format('%s: %s – %s, fiyat ×%s, talep ×%s', z.ad, to_char(z.baslangic, 'DD.MM.YYYY'),
                   to_char(z.bitis, 'DD.MM.YYYY'), z.carpan, z.talep_carpani)
            into k, e from sezon_tarifesi z where z.id = p_hedef;
        end if;
    elsif p_tur = 'SezonSil' then
        select 'Sezonu sil: ' || z.ad, format('%s: %s – %s, fiyat ×%s, talep ×%s', z.ad, to_char(z.baslangic, 'DD.MM.YYYY'),
               to_char(z.bitis, 'DD.MM.YYYY'), z.carpan, z.talep_carpani), 'Silinecek'
        into k, e, y from sezon_tarifesi z where z.id = p_hedef;
        if k is null then raise exception 'Sezon bulunamadı.'; end if;
    else
        k := 'Sezon tarifesini seferlere uygula'; e := 'Mevcut sefer fiyatları';
        select count(*) || ' gelecek sefer: program fiyatı × sezon çarpanı' into y
        from sefer where durum = 'Planlandi' and kalkis_zamani > now();
    end if;
    if e = y then raise exception '% zaten %. Değişiklik yok.', k, y; end if;
    insert into gelir_onay (tur, hedef_id, konu, eski, yeni, veri, isteyen_id)
    values (p_tur, case when p_tur = 'Tarife' then 0 else p_hedef end, k, e, y, v, p_isteyen)
    on conflict (tur, hedef_id) where durum = 'Bekliyor'
    do update set konu = excluded.konu, eski = excluded.eski, yeni = excluded.yeni, veri = excluded.veri,
                  isteyen_id = excluded.isteyen_id, istek_zamani = now();
end $$;


--
-- Name: gelir_karar(integer, boolean, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gelir_karar(p_id integer, p_onay boolean, p_karar_veren integer) RETURNS text
    LANGUAGE plpgsql
    AS $$
declare
    o gelir_onay; n int;
begin
    if not exists (select 1 from calisan c join departman d on d.id = c.departman_id where c.id = p_karar_veren and d.kod = 'YONETIM') then
        raise exception 'Gelir değişikliğini yalnızca admin onaylayabilir.';
    end if;
    select * into o from gelir_onay where id = p_id for update;
    if o.id is null or o.durum <> 'Bekliyor' then raise exception 'Bu istek daha önce sonuçlandırılmış.'; end if;
    update gelir_onay set durum = case when p_onay then 'Onaylandi' else 'Reddedildi' end,
                          karar_veren_id = p_karar_veren, karar_zamani = now() where id = p_id;
    if not p_onay then return o.konu || ': reddedildi, hiçbir şey değişmedi.'; end if;

    if o.tur = 'Fiyat' then
        update sefer_programi p set business_fiyat = round(p.business_fiyat * (o.veri ->> 'fiyat')::numeric / p.fiyat),
                                    fiyat = (o.veri ->> 'fiyat')::numeric
        where p.id = o.hedef_id;
        update sefer s set fiyat = round(x.fiyat * x.carpan), business_fiyat = round(x.business_fiyat * x.carpan)
        from (select s2.id, p.fiyat, p.business_fiyat,
                     coalesce((select z.carpan from sezon_tarifesi z
                               where s2.kalkis_zamani::date between z.baslangic and z.bitis order by z.id desc limit 1), 1) as carpan
              from sefer s2 join sefer_programi p on p.id = s2.program_id
              where p.id = o.hedef_id and s2.durum = 'Planlandi' and s2.kalkis_zamani > now()) x
        where x.id = s.id;
        get diagnostics n = row_count;
        return format('%s: %s oldu, %s gelecek sefere yansıdı.', o.konu, o.yeni, n);
    elsif o.tur = 'Ucak' then
        update sefer_programi set model_id = (select id from ucak_model where ad = o.veri ->> 'model'), tercih_ucak_id = null
        where id = o.hedef_id;
    elsif o.tur = 'Talep' then
        insert into hat_talebi (program_id, gunluk_talep) values (o.hedef_id, (o.veri ->> 'talep')::int)
        on conflict (program_id) do update set gunluk_talep = excluded.gunluk_talep, guncelleme = now();
    elsif o.tur = 'Sezon' and o.hedef_id is null then
        insert into sezon_tarifesi (ad, baslangic, bitis, carpan, talep_carpani)
        values (o.veri ->> 'ad', (o.veri ->> 'bas')::date, (o.veri ->> 'bit')::date, (o.veri ->> 'carpan')::numeric, (o.veri ->> 'talep')::numeric);
    elsif o.tur = 'SezonSil' then
        delete from sezon_tarifesi where id = o.hedef_id;
        -- silinen sezon için bekleyen düzenleme isteği artık anlamsız
        update gelir_onay set durum = 'Reddedildi', karar_veren_id = p_karar_veren, karar_zamani = now()
        where tur = 'Sezon' and hedef_id = o.hedef_id and durum = 'Bekliyor';
        return o.konu || ': onaylandı, sezon silindi. Sefer fiyatlarına yansıması için "Seferlere Uygula" gerekir.';
    elsif o.tur = 'Sezon' then
        update sezon_tarifesi set ad = o.veri ->> 'ad', baslangic = (o.veri ->> 'bas')::date, bitis = (o.veri ->> 'bit')::date,
                                  carpan = (o.veri ->> 'carpan')::numeric, talep_carpani = (o.veri ->> 'talep')::numeric
        where id = o.hedef_id;
    else
        n := sezon_tarifesi_uygula();
        return format('%s gelecek seferin fiyatı güncellendi.', n);
    end if;
    return o.konu || ': onaylandı → ' || o.yeni;
end $$;


--
-- Name: FUNCTION gelir_karar(p_id integer, p_onay boolean, p_karar_veren integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.gelir_karar(p_id integer, p_onay boolean, p_karar_veren integer) IS 'Admin kararı: onaylanan gelir isteğini uygular';


--
-- Name: gunluk_gorev(integer, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.gunluk_gorev(p_calisan integer, p_gun date) RETURNS integer[]
    LANGUAGE sql STABLE
    AS $$
    select coalesce(array_agg(s.id order by s.kalkis_zamani), '{}')
    from sefer_ekibi se join sefer s on s.id = se.sefer_id
    where se.calisan_id = p_calisan and s.kalkis_zamani::date = p_gun and s.durum = 'Planlandi'
      and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
$$;


--
-- Name: iocc_otomatik_yedek(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.iocc_otomatik_yedek() RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
    r record;
    yeni text;
    atanan int := 0;
begin
    for r in select g.calisan_id, g.ilk_sefer, c.ad_soyad, g.seferler
             from ekip_gorev_gunu g
             join calisan c on c.id = g.calisan_id
             join sefer s on s.id = g.ilk_sefer
             where g.checkin_zamani is null and g.gun between current_date and current_date + 1
               and now() >= g.rapor_saati - interval '30 minutes'
               and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) > now()
    loop
        yeni := standby_devreye_al(r.ilk_sefer, r.calisan_id, 'göreve hazırım bildirimi yapılmadı');
        if yeni is not null then
            atanan := atanan + 1;
        elsif not exists (select 1 from iocc_olay o where o.sefer_id = r.ilk_sefer and o.tur = 'Yedek Yok'
                          and o.aciklama like r.ad_soyad || '%') then
            insert into iocc_olay (tur, sefer_id, aciklama)
            values ('Yedek Yok', r.ilk_sefer, r.ad_soyad || ' için uygun nöbetçi bulunamadı (' || r.seferler || ')');
        end if;
    end loop;
    return atanan;
end $$;


--
-- Name: FUNCTION iocc_otomatik_yedek(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.iocc_otomatik_yedek() IS 'Rapor saatine 30 dk kala check-in yapmayanın yerine nöbetçi atar';


--
-- Name: izin_gorevleri(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.izin_gorevleri(p_izin integer) RETURNS TABLE(gun date, seferler text, gorev text, blok integer[])
    LANGUAGE sql STABLE
    AS $$
    select s.kalkis_zamani::date, string_agg(s.sefer_no, ', ' order by s.kalkis_zamani), min(se.gorev),
           array_agg(s.id order by s.kalkis_zamani)
    from izin i join sefer_ekibi se on se.calisan_id = i.calisan_id join sefer s on s.id = se.sefer_id
    where i.id = p_izin and s.kalkis_zamani::date between i.baslangic and i.bitis
      and s.durum = 'Planlandi' and s.kalkis_zamani > now()
    group by 1 order by 1
$$;


--
-- Name: izin_onayla(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.izin_onayla(p_izin integer, p_onaylayan integer) RETURNS text
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: kalan_rotasyon(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.kalan_rotasyon(p_sefer integer) RETURNS integer[]
    LANGUAGE sql STABLE
    AS $$
    select coalesce(array_agg(s.id order by s.kalkis_zamani), '{}')
    from sefer s join sefer h on h.id = p_sefer
    where s.ucak_id = h.ucak_id and s.kalkis_zamani::date = h.kalkis_zamani::date
      and s.kalkis_zamani >= h.kalkis_zamani and s.durum <> 'Iptal'
$$;


--
-- Name: kapi_ata(date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.kapi_ata(p_ilk date, p_son date) RETURNS TABLE(atanan integer, cakisan integer)
    LANGUAGE plpgsql
    AS $$
declare
    r record;
    secilen varchar(5);
begin
    atanan := 0; cakisan := 0;
    create temp table if not exists kapi_dolu (havalimani_id int, kod varchar(5), bas timestamp, bit timestamp) on commit drop;
    truncate kapi_dolu;
    insert into kapi_dolu
    select havalimani_id, mevcut, bas, bit from kapi_ihtiyaci
    where not degisebilir and mevcut is not null and bas::date between p_ilk - 1 and p_son + 1;

    for r in select * from kapi_ihtiyaci
             where degisebilir and bas::date between p_ilk and p_son
             order by havalimani_id, bas, bit loop
        -- tercih: mevcut kapı boşsa onu koru (gereksiz kapı değişikliği olmasın), değilse ilk boş kapı
        select k.kod into secilen
        from kapi k
        where k.havalimani_id = r.havalimani_id and k.dis_hat = r.dis_hat
          and not exists (select 1 from kapi_dolu d where d.havalimani_id = k.havalimani_id and d.kod = k.kod
                          and d.bas < r.bit and r.bas < d.bit)
        order by (k.kod = r.mevcut) desc, left(k.kod, 1), substr(k.kod, 2)::int
        limit 1;
        if secilen is null then
            cakisan := cakisan + 1;
            -- boş kapı yok: en erken boşalacak kapı (çakışma olarak raporlanır)
            select d.kod into secilen from kapi_dolu d join kapi k on k.havalimani_id = d.havalimani_id and k.kod = d.kod
            where d.havalimani_id = r.havalimani_id and k.dis_hat = r.dis_hat
            order by d.bit limit 1;
        end if;
        insert into kapi_dolu values (r.havalimani_id, secilen, r.bas, r.bit);
        if r.kalkis_sefer is not null then update sefer set kapi = secilen where id = r.kalkis_sefer; end if;
        if r.inis_sefer is not null then update sefer set varis_kapi = secilen where id = r.inis_sefer; end if;
        atanan := atanan + 1;
    end loop;
    return next;
end $$;


--
-- Name: rotar_ekip_riski(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rotar_ekip_riski(p_sefer integer, p_dakika integer) RETURNS TABLE(calisan_id integer, ad_soyad character varying, gorev character varying, fdp_simdi integer, fdp_rotarli integer, ihlal text)
    LANGUAGE sql STABLE
    AS $$
    select se.calisan_id, c.ad_soyad, se.gorev,
           (select g.fdp_dk from ekip_gorevleri(se.calisan_id) g where g.gun = s.kalkis_zamani::date),
           (select g.fdp_dk from ekip_gorevleri(se.calisan_id, '{}', '{}', p_sefer, p_dakika) g where g.gun = s.kalkis_zamani::date),
           (select string_agg(to_char(g.gun, 'DD.MM') || ': ' || g.ihlal, ' | ' order by g.gun)
            from ekip_gorevleri(se.calisan_id, '{}', '{}', p_sefer, p_dakika) g
            where g.gun between s.kalkis_zamani::date and s.kalkis_zamani::date + 1 and g.ihlal is not null)
    from sefer s
    join sefer_ekibi se on se.sefer_id = s.id
    join calisan c on c.id = se.calisan_id
    where s.id = p_sefer
    order by array_position(array['Kaptan', 'Birinci Subay', 'Kabin Amiri', 'Kabin Memuru'], se.gorev::text), c.ad_soyad
$$;


--
-- Name: rotar_etkisi(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rotar_etkisi(p_sefer integer, p_dakika integer) RETURNS TABLE(pnr character varying, yolcu character varying, aktarma_sefer text, aktarma_kalkis timestamp without time zone, yeni_inis timestamp without time zone, kalan_dk integer, kaciriyor boolean, alternatif text, otel numeric, ikram numeric, tazminat numeric, yeni_bilet numeric)
    LANGUAGE sql STABLE
    AS $$
    with s as (
        -- aktarmalı yolcu, tarifedeki (rötarsız) inişe göre bulunur; böylece rötar kaydedildikten sonra da listede kalır
        select s.*, s.kalkis_zamani + make_interval(mins => s.sure_dakika) as plan_inis,
               s.kalkis_zamani + make_interval(mins => s.sure_dakika + p_dakika) as yeni_inis
        from sefer s where s.id = p_sefer
    ), m as (select kalem, tutar from rotar_maliyet), ak as (
        select b1.pnr, y.ad_soyad, s2.id as s2_id, s2.sefer_no, s2.kalkis_id, s2.varis_id, s2.fiyat,
               s2.kalkis_zamani + make_interval(mins => s2.gecikme_dakika) as s2_kalkis, s.yeni_inis,
               hv.ulke <> 'Türkiye' or hk.ulke <> 'Türkiye' as dis_hat
        from s
        join bilet b1 on b1.sefer_id = s.id and b1.durum = 'Aktif'
        join yolcu y on y.id = b1.yolcu_id
        join bilet b2 on b2.yolcu_id = b1.yolcu_id and b2.durum = 'Aktif' and b2.id <> b1.id
        join sefer s2 on s2.id = b2.sefer_id and s2.kalkis_id = s.varis_id and s2.durum <> 'Iptal'
             and s2.kalkis_zamani > s.plan_inis and s2.kalkis_zamani <= s.plan_inis + interval '6 hours'
        join havalimani hk on hk.id = s2.kalkis_id
        join havalimani hv on hv.id = s2.varis_id
    ), sonuc as (
        select ak.*,
               (extract(epoch from ak.s2_kalkis - ak.yeni_inis) / 60)::int as kalan,
               ak.s2_kalkis < ak.yeni_inis + make_interval(mins => (select tutar from m where kalem = 'Asgari Aktarma Suresi')::int) as kacti
        from ak
    ), alt_ucus as (
        -- Alternatif: yalnızca aktarmayı kaçıran yolcu için; aynı hatta, kendi rötarıyla birlikte
        -- asgari aktarma süresinden sonra kalkan ve boş koltuğu olan ilk uçuş
        select r.*, a.sefer_no as alt_no, a.kalkis as alt_zaman, a.bos
        from sonuc r
        left join lateral (
            select x.sefer_no, x.kalkis_zamani + make_interval(mins => x.gecikme_dakika) as kalkis,
                   um.toplam_koltuk - (select count(*) from bilet b where b.sefer_id = x.id and b.durum = 'Aktif') as bos
            from sefer x join ucak u on u.id = x.ucak_id join ucak_model um on um.id = u.model_id
            where r.kacti and x.kalkis_id = r.kalkis_id and x.varis_id = r.varis_id and x.durum = 'Planlandi' and x.id <> r.s2_id
              and x.kalkis_zamani + make_interval(mins => x.gecikme_dakika)
                  >= r.yeni_inis + make_interval(mins => (select tutar from m where kalem = 'Asgari Aktarma Suresi')::int)
              and um.toplam_koltuk > (select count(*) from bilet b where b.sefer_id = x.id and b.durum = 'Aktif')
            order by 2 limit 1
        ) a on true
    )
    select r.pnr, r.ad_soyad, r.sefer_no, r.s2_kalkis, r.yeni_inis, r.kalan, r.kacti,
           case when not r.kacti then '-'
                when r.alt_no is null then 'Yok (bilet iadesi)'
                else r.alt_no || ' ' || to_char(r.alt_zaman, 'DD.MM HH24:MI') || ' (' || r.bos || ' boş koltuk)' end,
           case when r.kacti and (r.alt_zaman is null or r.alt_zaman::date > r.yeni_inis::date)
                then (select tutar from m where kalem = 'Otel') else 0 end,
           case when r.kacti then (select tutar from m where kalem = 'Ikram') else 0 end,
           case when r.kacti then (select tutar from m where kalem = case when r.dis_hat then 'Tazminat Dis Hat' else 'Tazminat Ic Hat' end) else 0 end,
           case when r.kacti then r.fiyat else 0 end
    from alt_ucus r
$$;


--
-- Name: FUNCTION rotar_etkisi(p_sefer integer, p_dakika integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.rotar_etkisi(p_sefer integer, p_dakika integer) IS 'Bir seferin rötarında aktarmalı yolcular: kaçıran, alternatif uçuş, maliyet';


--
-- Name: rotar_kaydet(integer, integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rotar_kaydet(p_sefer integer, p_dakika integer, p_aciklama text) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
    r record;
    onceki_inis timestamp;
    gecikme int;
    etkilenen int := 0;
    gun date;
begin
    select kalkis_zamani::date into gun from sefer where id = p_sefer;
    update sefer set gecikme_dakika = p_dakika, rotar_aciklama = left(coalesce(p_aciklama, ''), 100)
    where id = p_sefer;
    for r in select s.id, s.kalkis_zamani, s.sure_dakika, s.gecikme_dakika
             from sefer s where s.id = any (kalan_rotasyon(p_sefer)) order by s.kalkis_zamani loop
        if r.id = p_sefer then
            gecikme := p_dakika;
        else
            gecikme := greatest(0, ceil(extract(epoch from onceki_inis + interval '35 minutes' - r.kalkis_zamani) / 60)::int);
            if gecikme <> r.gecikme_dakika then
                update sefer set gecikme_dakika = gecikme,
                       rotar_aciklama = case when gecikme > 0 then 'Zincirleme rötar' else '' end
                where id = r.id;
                etkilenen := etkilenen + 1;
            end if;
        end if;
        onceki_inis := r.kalkis_zamani + make_interval(mins => gecikme + r.sure_dakika);
    end loop;
    insert into iocc_olay (tur, sefer_id, aciklama)
    values ('Rotar', p_sefer, format('%s dk rötar kaydedildi (%s). Zincirleme etkilenen sefer: %s',
                                     p_dakika, coalesce(nullif(p_aciklama, ''), 'neden belirtilmedi'), etkilenen));
    perform kapi_ata(gun, gun);
    return etkilenen;
end $$;


--
-- Name: FUNCTION rotar_kaydet(p_sefer integer, p_dakika integer, p_aciklama text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.rotar_kaydet(p_sefer integer, p_dakika integer, p_aciklama text) IS 'Rötarı kaydeder, aynı uçağın sonraki seferlerine zincirler, kapıları yeniden atar';


--
-- Name: rotar_zincir_etkisi(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rotar_zincir_etkisi(p_sefer integer, p_dakika integer) RETURNS TABLE(etkilenen_sefer character varying, pnr character varying, yolcu character varying, aktarma_sefer text, aktarma_kalkis timestamp without time zone, yeni_inis timestamp without time zone, kalan_dk integer, kaciriyor boolean, alternatif text, otel numeric, ikram numeric, tazminat numeric, yeni_bilet numeric)
    LANGUAGE sql STABLE
    AS $$
    select z.sefer_no, e.*
    from rotar_zinciri(p_sefer, p_dakika) z
    cross join lateral rotar_etkisi(z.sefer_id, z.gecikme) e
    where z.sefer_id = p_sefer or z.gecikme > 0
$$;


--
-- Name: FUNCTION rotar_zincir_etkisi(p_sefer integer, p_dakika integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.rotar_zincir_etkisi(p_sefer integer, p_dakika integer) IS 'Zincirdeki bütün gecikmeli seferlerin aktarmalı yolcuları';


--
-- Name: rotar_zinciri(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rotar_zinciri(p_sefer integer, p_dakika integer) RETURNS TABLE(sefer_id integer, sefer_no character varying, rota text, plan_kalkis timestamp without time zone, yeni_kalkis timestamp without time zone, gecikme integer, yolcu integer, kapi character varying)
    LANGUAGE plpgsql STABLE
    AS $$
#variable_conflict use_column
declare
    r record;
    onceki_inis timestamp;
    g int;
begin
    for r in select s.id, s.sefer_no, hk.kod || '→' || hv.kod as rota, s.kalkis_zamani, s.sure_dakika, s.kapi,
                    (select count(*)::int from bilet b where b.sefer_id = s.id and b.durum = 'Aktif') as yolcu
             from sefer s join havalimani hk on hk.id = s.kalkis_id join havalimani hv on hv.id = s.varis_id
             where s.id = any (kalan_rotasyon(p_sefer)) order by s.kalkis_zamani loop
        g := case when r.id = p_sefer then p_dakika
                  else greatest(0, ceil(extract(epoch from onceki_inis + interval '35 minutes' - r.kalkis_zamani) / 60)::int) end;
        onceki_inis := r.kalkis_zamani + make_interval(mins => g + r.sure_dakika);
        sefer_id := r.id; sefer_no := r.sefer_no; rota := r.rota; plan_kalkis := r.kalkis_zamani;
        yeni_kalkis := r.kalkis_zamani + make_interval(mins => g); gecikme := g; yolcu := r.yolcu; kapi := r.kapi;
        return next;
    end loop;
end $$;


--
-- Name: FUNCTION rotar_zinciri(p_sefer integer, p_dakika integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.rotar_zinciri(p_sefer integer, p_dakika integer) IS 'Rötar kaydedilmeden zincirleme gecikecek seferleri hesaplar';


--
-- Name: sefer_blogu(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sefer_blogu(p_sefer integer, p_calisan integer) RETURNS integer[]
    LANGUAGE sql STABLE
    AS $$
    select coalesce(array_agg(s.id order by s.kalkis_zamani), '{}')
    from sefer s
    join sefer h on h.id = p_sefer and s.ucak_id = h.ucak_id and s.kalkis_zamani::date = h.kalkis_zamani::date
    join sefer_ekibi se on se.sefer_id = s.id and se.calisan_id = p_calisan
    where s.kalkis_zamani >= h.kalkis_zamani
$$;


--
-- Name: sefer_durum_degistir(integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sefer_durum_degistir(p_sefer integer, p_yeni text) RETURNS text
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: sefer_iptal_et(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sefer_iptal_et(p_sefer integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: sezon_tarifesi_uygula(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sezon_tarifesi_uygula() RETURNS integer
    LANGUAGE sql
    AS $$
    with carpanli as (
        select s.id, p.fiyat, p.business_fiyat,
               coalesce((select t.carpan from sezon_tarifesi t
                         where s.kalkis_zamani::date between t.baslangic and t.bitis
                         order by t.id desc limit 1), 1) as carpan
        from sefer s join sefer_programi p on p.id = s.program_id
        where s.durum = 'Planlandi' and s.kalkis_zamani > now()
    ), g as (
        update sefer s set fiyat = round(c.fiyat * c.carpan),
                           business_fiyat = round(c.business_fiyat * c.carpan)
        from carpanli c where c.id = s.id
        returning 1)
    select count(*)::int from g
$$;


--
-- Name: sifrele(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sifrele(p text) RETURNS bytea
    LANGUAGE sql STABLE STRICT
    AS $$
    select encrypt_iv(convert_to(p, 'UTF8'), akem_anahtar(),
                      substring(hmac('akem-iv', akem_anahtar(), 'sha256') from 1 for 16), 'aes-cbc/pad:pkcs')
$$;


--
-- Name: FUNCTION sifrele(p text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.sifrele(p text) IS 'Metni AES-256 ile şifreler (anahtar: set akem.anahtar = ...)';


--
-- Name: standby_devreye_al(integer, integer, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.standby_devreye_al(p_sefer integer, p_eski integer, p_neden text, p_yedek integer DEFAULT NULL::integer) RETURNS text
    LANGUAGE plpgsql
    AS $$
declare
    blok int[];
    rol text;
    yedek record;
    gun date;
begin
    blok := sefer_blogu(p_sefer, p_eski);
    if cardinality(blok) = 0 then return null; end if;
    select gorev into rol from sefer_ekibi where sefer_id = p_sefer and calisan_id = p_eski;
    select kalkis_zamani::date into gun from sefer where id = p_sefer;

    for yedek in
        select sb.id, sb.calisan_id, c.ad_soyad, sb.yer
        from standby sb
        join calisan c on c.id = sb.calisan_id
        left join pilot p on p.calisan_id = sb.calisan_id
        left join kabin_memuru k on k.calisan_id = sb.calisan_id
        where sb.tarih = gun and sb.durum = 'Bekliyor' and c.durum = 'Aktif'
          and (p_yedek is null or sb.calisan_id = p_yedek)
          and coalesce(p.rutbe, k.rutbe) = rol
          -- rapor saati nöbet saatleri içinde olmalı
          and (select (min(s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) - interval '60 minutes')::time
               from sefer s where s.id = any (blok)) between sb.baslangic and sb.bitis
          and coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) >= gun
          and (p.calisan_id is null or exists (
                select 1 from pilot_tip_yetkisi t join ucak u on u.model_id = t.model_id
                join sefer s on s.ucak_id = u.id where s.id = p_sefer and t.pilot_id = sb.calisan_id))
        order by (sb.yer = 'Havalimani') desc, sb.id
    loop
        continue when ftl_kontrol(yedek.calisan_id, blok) is not null;
        delete from sefer_ekibi where calisan_id = p_eski and sefer_id = any (blok);
        insert into sefer_ekibi (sefer_id, calisan_id, gorev) select x, yedek.calisan_id, rol from unnest(blok) x;
        update standby set durum = 'Gorevlendirildi', sefer_id = p_sefer where id = yedek.id;
        insert into ekip_checkin (calisan_id, gun, kaynak) values (yedek.calisan_id, gun, 'IOCC')
            on conflict do nothing;
        insert into iocc_olay (tur, sefer_id, aciklama)
        select 'Yedek Atandi', p_sefer,
               format('%s yerine %s nöbetçisi %s atandı (%s). Neden: %s',
                      (select ad_soyad from calisan where id = p_eski),
                      case yedek.yer when 'Ev' then 'evdeki' else 'havalimanındaki' end,
                      yedek.ad_soyad, rol, p_neden);
        return yedek.ad_soyad;
    end loop;
    return null;
end $$;


--
-- Name: FUNCTION standby_devreye_al(p_sefer integer, p_eski integer, p_neden text, p_yedek integer); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.standby_devreye_al(p_sefer integer, p_eski integer, p_neden text, p_yedek integer) IS 'Ekipten birinin yerine uygun nöbetçiyi atar';


--
-- Name: standby_planla(date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.standby_planla(p_ilk date, p_son date) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
    gun date;
    rol record;
    toplam int := 0;
    n int;
begin
    for gun in select generate_series(p_ilk, p_son, interval '1 day')::date loop
        for rol in
            select m.id as model, r.gorev, v.bas, v.bit, 1 as adet
            from ucak_model m
            cross join (values ('Kaptan'), ('Birinci Subay')) r(gorev)
            cross join (values (time '05:00', time '17:00'), (time '11:00', time '23:00')) v(bas, bit)
            where exists (select 1 from sefer s join ucak u on u.id = s.ucak_id
                          where u.model_id = m.id and s.kalkis_zamani::date = gun)
            union all
            select null, r.gorev, v.bas, v.bit, r.adet
            from (values ('Kabin Amiri', 2), ('Kabin Memuru', 3)) r(gorev, adet)
            cross join (values (time '05:00', time '17:00'), (time '11:00', time '23:00')) v(bas, bit)
        loop
            insert into standby (calisan_id, tarih, yer, baslangic, bitis)
            select c.id, gun, case when random() < 0.5 then 'Havalimani' else 'Ev' end, rol.bas, rol.bit
            from calisan c
            left join pilot p on p.calisan_id = c.id
            left join kabin_memuru k on k.calisan_id = c.id
            where c.durum = 'Aktif' and coalesce(p.rutbe, k.rutbe) = rol.gorev
              and coalesce(p.saglik_rapor_bitis, k.sertifika_bitis) >= gun
              and (rol.model is null or exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = c.id and t.model_id = rol.model))
              and not exists (select 1 from standby s where s.calisan_id = c.id and s.tarih = gun)
              and not exists (select 1 from sefer_ekibi se join sefer s on s.id = se.sefer_id
                              where se.calisan_id = c.id and s.kalkis_zamani >= gun - 1 and s.kalkis_zamani < gun + 1)
              and not exists (select 1 from izin i where i.calisan_id = c.id and i.durum = 'Onaylandi'
                              and gun between i.baslangic and i.bitis)
            -- önce tek modele yetkili olanlar (çok yetkili pilotlar uçuşa kalsın)
            order by (select count(*) from pilot_tip_yetkisi t where t.pilot_id = c.id), random()
            limit greatest(0, rol.adet - (
                select count(*) from standby s
                left join pilot p on p.calisan_id = s.calisan_id
                left join kabin_memuru k on k.calisan_id = s.calisan_id
                where s.tarih = gun and s.baslangic = rol.bas and coalesce(p.rutbe, k.rutbe) = rol.gorev
                  and (rol.model is null or exists (select 1 from pilot_tip_yetkisi t
                                                    where t.pilot_id = s.calisan_id and t.model_id = rol.model))));
            get diagnostics n = row_count;
            toplam := toplam + n;
        end loop;
    end loop;
    return toplam;
end $$;


--
-- Name: sunum_gunu_biletleri(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sunum_gunu_biletleri(p_gun date) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
    s record;
    eksik int;
    y int;
    n int := (select coalesce(max(id), 0) from yolcu);
    eklenen int := 0;
    a int;
    cift record;
begin
    perform set_config('akem.veri_yukleme', 'evet', true);
    -- 1) Her seferde 2 normal bilet
    for s in select id from sefer where kalkis_zamani::date = p_gun and durum <> 'Iptal' loop
        eksik := 2 - (select count(*) from bilet b join yolcu yy on yy.id = b.yolcu_id
                      where b.sefer_id = s.id and b.durum = 'Aktif' and b.satin_alan is null and coz(yy.tc) not like '7000000%');
        for i in 1 .. greatest(eksik, 0) loop
            n := n + 1;
            insert into yolcu (tc, ad_soyad, telefon)
            values (tc_sifrele('6' || lpad((1000000000 + n * 7919 % 899999999)::text, 10, '0')),
                    (array['Ali','Ayşe','Mehmet','Zeynep','Mustafa','Elif','Ahmet','Fatma','Can','Ece','Emre','Selin','Burak','Deniz'])[1 + n % 14] || ' ' ||
                    (array['Yılmaz','Kaya','Demir','Şahin','Çelik','Yıldız','Aydın','Öztürk','Arslan','Doğan','Koç','Kurt'])[1 + (n / 14) % 12],
                    sifrele('0533' || lpad((4440000 + n % 5559999)::text, 7, '0')))
            on conflict (tc) do nothing
            returning id into y;
            continue when y is null;
            insert into bilet (sefer_id, yolcu_id, fiyat) select s.id, y, fiyat from sefer where id = s.id;
            eklenen := eklenen + 1;
        end loop;
    end loop;

    -- 2) Her seferin ilk ekonomi biletine check-in (koltuk 3. sıradan itibaren) ve bagaj
    with ilk as (
        select id from (
            select b.id, row_number() over (partition by b.sefer_id order by b.id) sira
            from bilet b join yolcu yy on yy.id = b.yolcu_id join sefer x on x.id = b.sefer_id
            where x.kalkis_zamani::date = p_gun and b.durum = 'Aktif' and b.satin_alan is null
              and coz(yy.tc) not like '7000000%' and b.sinif = 'Ekonomi') t
        where sira = 1)
    update bilet b set check_in_yapildi = true, koltuk_no = (3 + b.id % 10)::text || substr('ABCDEF', 1 + b.id % 6, 1)
    from ilk where ilk.id = b.id and not b.check_in_yapildi;
    insert into bagaj (bilet_id, agirlik, ucret)
    select b.id, 15, 0 from bilet b join sefer x on x.id = b.sefer_id
    where b.check_in_yapildi and x.kalkis_zamani::date = p_gun and b.paket <> 'Basic'
    on conflict (bilet_id) do nothing;

    -- 3) 10 aktarmalı yolcu (Rötar Yönetimi ekranı için), üç ayrı bağlantıda
    for cift in select * from (values ('AK402', 'AK707', 5), ('AK204', 'AK703', 3), ('AK104', 'AK703', 2)) v(gelen, giden, adet) loop
        eksik := cift.adet - (select count(*) from bilet b join yolcu yy on yy.id = b.yolcu_id join sefer x on x.id = b.sefer_id
                              where coz(yy.tc) like '7000000%' and x.sefer_no = cift.gelen and x.kalkis_zamani::date = p_gun);
        for i in 1 .. greatest(eksik, 0) loop
            a := (select coalesce(max(substr(coz(tc), 8)::int), 0) from yolcu where coz(tc) like '7000000%') + 1;
            insert into yolcu (tc, ad_soyad, telefon)
            values (tc_sifrele('7000000' || lpad(a::text, 4, '0')),
                    (array['Selim','Nazan','Orhan','Berna','Kaya','Tülin','Rıza','Melek','Cengiz','Aylin'])[1 + a % 10] || ' ' ||
                    (array['Aktaş','Bayram','Çınar','Duman','Erkan','Fidan','Gezer','Hızlı'])[1 + a % 8],
                    sifrele('0532' || lpad((5550000 + a)::text, 7, '0')))
            returning id into y;
            insert into bilet (sefer_id, yolcu_id, fiyat)
            select x.id, y, x.fiyat from sefer x where x.sefer_no in (cift.gelen, cift.giden) and x.kalkis_zamani::date = p_gun;
            eklenen := eklenen + 2;
        end loop;
    end loop;

    -- 4) 6 özel yolcu talebi: 4 bekleyen, 2 karşılanmış
    if (select count(*) from yolcu_talebi t join bilet b on b.id = t.bilet_id join sefer x on x.id = b.sefer_id
        where x.kalkis_zamani::date = p_gun) < 3 then
        insert into yolcu_talebi (bilet_id, tur, aciklama, durum, olusturan)
        -- bugün kalkmış seferlerde bekleyen talep bırakılmaz
        select b.id, v.tur, v.aciklama, case when x.kalkis_zamani <= now() then 'Karsilandi' else v.durum end, 'ayse'
        from (values ('AK402', 'Tekerlekli sandalye', 'Kapıdan koltuğa kadar yardım', 'Bekliyor'),
                     ('AK707', 'Özel yemek', 'Glutensiz menü', 'Bekliyor'),
                     ('AK105', 'Refakatsiz çocuk', '9 yaşında, Ankara''da dedesi karşılayacak', 'Bekliyor'),
                     ('AK703', 'Evcil hayvan', 'Kabinde kedi, 5 kg', 'Bekliyor'),
                     ('AK303', 'Görme/işitme engelli', 'Görme engelli, refakatçi yok', 'Karsilandi'),
                     ('AK205', 'Medikal ekipman', 'Taşınabilir oksijen cihazı', 'Karsilandi')) v(sefer_no, tur, aciklama, durum)
        join sefer x on x.sefer_no = v.sefer_no and x.kalkis_zamani::date = p_gun
        join lateral (select id from bilet where sefer_id = x.id and durum = 'Aktif' and satin_alan is null order by id limit 1) b on true;
    end if;
    perform set_config('akem.veri_yukleme', 'hayir', true);
    return eklenen;
end $$;


--
-- Name: tc_sifrele(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.tc_sifrele(p text) RETURNS bytea
    LANGUAGE plpgsql STABLE STRICT
    AS $_$
begin
    if trim(p) !~ '^[1-9][0-9]{10}$' then
        raise exception 'T.C. kimlik no 11 haneli olmalı ve 0 ile başlamamalı' using errcode = 'P0001';
    end if;
    return sifrele(trim(p));
end $_$;


--
-- Name: FUNCTION tc_sifrele(p text); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.tc_sifrele(p text) IS 'TC''nin 11 hane olduğunu denetler ve şifreler; arama: where tc = tc_sifrele(''...'')';


--
-- Name: teknisyen_yetkili(integer, integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.teknisyen_yetkili(p_teknisyen integer, p_ucak integer, p_kategori text) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
    select exists (
        select 1 from teknisyen_yetkisi t join ucak u on u.model_id = t.model_id
        join calisan c on c.id = t.calisan_id
        where t.calisan_id = p_teknisyen and u.id = p_ucak and t.kategori = p_kategori
          and t.gecerlilik >= current_date and c.durum = 'Aktif')
$$;


--
-- Name: trg_ariza_kapatma(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_ariza_kapatma() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.durum = 'Kapandi' and old.durum = 'Acik' then
        if not teknisyen_yetkili(new.kapatan_id, new.ucak_id, new.kategori) then
            raise exception 'Yetkisiz kapatma: % bu uçak modeli için geçerli % lisansına sahip değil.',
                (select ad_soyad from calisan where id = new.kapatan_id), new.kategori using errcode = 'P0002';
        end if;
        new.kapanis_zamani := coalesce(new.kapanis_zamani, now());
    end if;
    return new;
end $$;


--
-- Name: trg_bakim_atama(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_bakim_atama() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.bitis is null and not teknisyen_yetkili(new.teknisyen_id, new.ucak_id, new.kategori) then
        raise exception 'Yetkisiz atama: % bu uçak modeli için geçerli % lisansına sahip değil.',
            (select ad_soyad from calisan where id = new.teknisyen_id), new.kategori using errcode = 'P0002';
    end if;
    return new;
end $$;


--
-- Name: trg_bakim_kapatma(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_bakim_kapatma() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
    if new.bitis is not null and old.bitis is null then
        if new.kapatan_id is null then
            raise exception 'Bakım kaydını kapatan teknisyen belirtilmeli.' using errcode = 'P0002';
        end if;
        if not teknisyen_yetkili(new.kapatan_id, new.ucak_id, new.kategori) then
            raise exception 'Yetkisiz kapatma: % bu uçak modeli için geçerli % lisansına sahip değil.',
                (select ad_soyad from calisan where id = new.kapatan_id), new.kategori using errcode = 'P0002';
        end if;
    end if;
    return new;
end $$;


--
-- Name: trg_bilet_satis_kontrol(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_bilet_satis_kontrol() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: trg_sefer_ekibi_ftl(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_sefer_ekibi_ftl() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    hata text;
begin
    -- ekip_blok_ata her adayı zaten ftl_kontrol ile denetler; toplu eklemede tekrar denetleme
    if current_setting('akem.ftl_denetlendi', true) = 'evet' then return null; end if;
    -- AFTER tetikleyicisi: satır tabloda; "satır yokmuş hali" ile karşılaştırılır,
    -- yalnızca bu atamanın doğurduğu yeni ihlaller engellenir.
        select string_agg(distinct to_char(y.gun, 'DD.MM') || ': ' || y.ihlal, ' | ') into hata
        from ekip_gorevleri(new.calisan_id) y
        left join ekip_gorevleri(new.calisan_id, '{}', array[new.sefer_id]) e on e.gun = y.gun
        where y.gun between (select kalkis_zamani::date from sefer where id = new.sefer_id)
                        and (select kalkis_zamani::date + 27 from sefer where id = new.sefer_id)
          and y.ihlal is not null
          and (e.ihlal is null or y.ihlal <> e.ihlal or y.fdp_dk > e.fdp_dk
               or y.ucus_28g_dk > e.ucus_28g_dk
               or coalesce(y.dinlenme_dk, 99999) < coalesce(e.dinlenme_dk, 99999));
    if hata is not null then
        raise exception 'FTL ihlali (çalışan %): %', new.calisan_id, hata using errcode = 'P0001';
    end if;
    return null;
end $$;


--
-- Name: trg_ucak_aktif_kontrol(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_ucak_aktif_kontrol() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    a_kalan numeric := (select aralik_saat from bakim_araligi where tur = 'A-check') - (new.toplam_ucus_saati - new.son_acheck_saati);
    c_kalan numeric := (select aralik_saat from bakim_araligi where tur = 'C-check') - (new.toplam_ucus_saati - coalesce(new.son_ccheck_saati, 0));
begin
    if new.durum = 'Aktif' and old.durum <> 'Aktif' then
        if exists (select 1 from bakim_kaydi where ucak_id = new.id and bitis is null) then
            raise exception '% uçağının açık bakım kaydı var. Önce Bakım ekranından bakımı tamamlayın.', new.kuyruk_no using errcode = 'P0001';
        end if;
        if exists (select 1 from ariza_kaydi where ucak_id = new.id and durum = 'Acik' and ucusa_engel) then
            raise exception '% uçağında uçuşa engel açık arıza var. Önce arıza kapatılmalı.', new.kuyruk_no using errcode = 'P0001';
        end if;
        if a_kalan < 0 or c_kalan < 0 then
            raise exception '% uçağının %-check süresi % saat geçmiş. Önce Bakım ekranından bakım kaydı açılıp tamamlanmalı.',
                new.kuyruk_no, case when a_kalan < 0 then 'A' else 'C' end, round(-least(a_kalan, c_kalan)) using errcode = 'P0001';
        end if;
    end if;
    return new;
end $$;


--
-- Name: FUNCTION trg_ucak_aktif_kontrol(); Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON FUNCTION public.trg_ucak_aktif_kontrol() IS 'Tetikleyici: uçak Aktif yapılırken açık bakım kaydı, uçuşa engel arıza veya süresi geçmiş A/C-check varsa reddeder.';


--
-- Name: trg_vardiya_kural(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trg_vardiya_kural() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
declare
    hata text := vardiya_uygun_mu(new.calisan_id, new.tarih, new.tur, new.id);
begin
    if hata is not null then
        raise exception '% (%): %', (select ad_soyad from calisan where id = new.calisan_id),
            to_char(new.tarih, 'DD.MM.YYYY'), hata using errcode = 'P0001';
    end if;
    return new;
end $$;


--
-- Name: ucak_degisim_adaylari(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ucak_degisim_adaylari(p_sefer integer) RETURNS TABLE(ucak_id integer, kuyruk_no character varying, model character varying, kapasite integer, tur text, diger_sefer integer, diger_sefer_no text, diger_yolcu integer, aciklama text)
    LANGUAGE sql STABLE
    AS $$
    with h as (
        select s.*, kalan_rotasyon(s.id) as rota,
               (select max(cnt) from (select count(*) cnt from bilet b where b.sefer_id = any (kalan_rotasyon(s.id))
                                       and b.durum = 'Aktif' group by b.sefer_id) x) as yolcu,
               (select max(s2.kalkis_zamani + make_interval(mins => s2.sure_dakika + s2.gecikme_dakika))
                from sefer s2 where s2.id = any (kalan_rotasyon(s.id))) as rota_bitis,
               (select array_agg(se.calisan_id) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kaptan', 'Birinci Subay')) as pilotlar,
               (select count(*) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kabin Amiri', 'Kabin Memuru')) as kabin,
               (select m.min_kabin_memuru from ucak u join ucak_model m on m.id = u.model_id where u.id = s.ucak_id) as min_kabin
        from sefer s where s.id = p_sefer
    ), uygun_ucak as (
        select u.id, u.kuyruk_no, m.ad, m.toplam_koltuk, m.id as model_id
        from ucak u join ucak_model m on m.id = u.model_id
        join bakim_durumu bd on bd.ucak_id = u.id
        cross join h
        where u.durum = 'Aktif' and u.id <> h.ucak_id and not bd.ucusa_engel and bd.acheck_kalan > 10
          -- büyük uçak daha çok kabin görevlisi ister: mevcut kabin ekibi yeni modele yetmeli
          and m.min_kabin_memuru <= h.kabin
          and not exists (select 1 from bakim_kaydi b where b.ucak_id = u.id and b.bitis is null)
          -- mevcut pilotlar yeni modele yetkili olmalı
          and not exists (select 1 from unnest(h.pilotlar) pl
                          where not exists (select 1 from pilot_tip_yetkisi t where t.pilot_id = pl and t.model_id = m.id))
    ), konum as (
        -- uçağın h.kalkis anındaki yeri: o günkü son inişi; hiç uçmadıysa üs (İstanbul)
        select uu.*,
               coalesce((select s.varis_id from sefer s where s.ucak_id = uu.id and s.durum <> 'Iptal'
                           and s.kalkis_zamani::date = h.kalkis_zamani::date
                           and s.kalkis_zamani + make_interval(mins => s.sure_dakika + s.gecikme_dakika) <= h.kalkis_zamani
                         order by s.kalkis_zamani desc limit 1),
                        (select id from havalimani where kod = 'IST')) as yer
        from uygun_ucak uu cross join h
    )
    select k.id, k.kuyruk_no, k.ad, k.toplam_koltuk, 'Boşta', null::int, null::text, null::int,
           'Hangarda / boşta, ' || (select kod from havalimani where id = k.yer) || ' havalimanında'
    from konum k cross join h
    where k.yer = h.kalkis_id and k.toplam_koltuk >= coalesce(h.yolcu, 0)
      and not exists (select 1 from sefer s where s.ucak_id = k.id and s.durum <> 'Iptal'
                      and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) < h.rota_bitis + interval '35 minutes'
                      and s.kalkis_zamani + make_interval(mins => s.gecikme_dakika + s.sure_dakika) > h.kalkis_zamani - interval '45 minutes')
    union all
    select k.id, k.kuyruk_no, k.ad, k.toplam_koltuk, 'Takas', d.id, d.sefer_no || ' ' || to_char(d.kalkis_zamani, 'HH24:MI'),
           d.yolcu::int, d.rota || ' iç hat seferi rötarı üstlenir'
    from konum k cross join h
    join lateral (
        select s.id, s.sefer_no, s.kalkis_zamani, hk.kod || '→' || hv.kod as rota,
               (select count(*) from bilet b where b.sefer_id = s.id and b.durum = 'Aktif') as yolcu,
               (select array_agg(se.calisan_id) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kaptan', 'Birinci Subay')) as pilotlar,
               (select count(*) from sefer_ekibi se where se.sefer_id = s.id and se.gorev in ('Kabin Amiri', 'Kabin Memuru')) as kabin
        from sefer s
        join havalimani hk on hk.id = s.kalkis_id join havalimani hv on hv.id = s.varis_id
        where s.ucak_id = k.id and s.kalkis_id = h.kalkis_id and s.durum = 'Planlandi'
          and hk.ulke = 'Türkiye' and hv.ulke = 'Türkiye'
          and s.kalkis_zamani between h.kalkis_zamani - interval '2 hours' and h.kalkis_zamani + interval '2 hours'
    ) d on true
    where d.yolcu < coalesce(h.yolcu, 0) and k.toplam_koltuk >= coalesce(h.yolcu, 0)
      -- takas edilen seferin kabin ekibi de gecikmeli uçağa yetmeli
      and d.kabin >= h.min_kabin
      -- takas edilen seferin pilotları da gecikmeli uçağın modeline yetkili olmalı
      and not exists (select 1 from unnest(d.pilotlar) pl
                      where not exists (select 1 from pilot_tip_yetkisi t join ucak u on u.model_id = t.model_id
                                        where t.pilot_id = pl and u.id = h.ucak_id))
$$;


--
-- Name: ucak_degistir(integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ucak_degistir(p_sefer integer, p_yeni_ucak integer, p_diger_sefer integer DEFAULT NULL::integer) RETURNS integer
    LANGUAGE plpgsql
    AS $$
declare
    eski_ucak int;
    rota1 int[] := kalan_rotasyon(p_sefer);
    rota2 int[] := case when p_diger_sefer is null then '{}' else kalan_rotasyon(p_diger_sefer) end;
    gun date;
begin
    select ucak_id, kalkis_zamani::date into eski_ucak, gun from sefer where id = p_sefer;
    update sefer set ucak_id = p_yeni_ucak where id = any (rota1);
    update sefer set ucak_id = eski_ucak where id = any (rota2);
    insert into iocc_olay (tur, sefer_id, aciklama)
    select 'Ucak Degisimi', p_sefer,
           format('%s → %s. %s sefer yeni uçağa geçti.', (select kuyruk_no from ucak where id = eski_ucak),
                  (select kuyruk_no from ucak where id = p_yeni_ucak), cardinality(rota1))
           || case when p_diger_sefer is null then ''
                   else format(' Takas: %s seferi ve sonrası %s uçağına geçti.',
                               (select sefer_no from sefer where id = p_diger_sefer),
                               (select kuyruk_no from ucak where id = eski_ucak)) end;
    perform kapi_ata(gun, gun);
    return cardinality(rota1) + cardinality(rota2);
end $$;


--
-- Name: ucucu_uyarilari(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ucucu_uyarilari(p_calisan integer DEFAULT NULL::integer) RETURNS TABLE(calisan_id integer, seviye integer, mesaj text)
    LANGUAGE sql STABLE
    AS $$
    select b.id, case when b.bitis < current_date then 2 else 1 end,
           b.belge || case when b.bitis < current_date then format(' %s tarihinde bitti. Yenilenene kadar görev verilemez.', to_char(b.bitis, 'DD.MM.YYYY'))
                           when b.bitis = current_date then ' bugün bitiyor.'
                           else format(' %s gün sonra bitiyor (%s).', b.bitis - current_date, to_char(b.bitis, 'DD.MM.YYYY')) end
    from (select p.calisan_id as id, 'Sağlık raporu' as belge, p.saglik_rapor_bitis as bitis from pilot p
          union all select k.calisan_id, 'Kabin sertifikası', k.sertifika_bitis from kabin_memuru k) b
    where b.bitis <= current_date + 30 and (p_calisan is null or b.id = p_calisan)
    union all
    select x.calisan_id, x.seviye, x.mesaj
    from (select distinct on (f.calisan_id, l.ad) f.calisan_id, case when l.deger > l.sinir then 2 else 1 end as seviye,
                 format('%s %s: %s / %s saat, kalan %s.', to_char(f.gun, 'DD.MM'), l.ad, l.deger / 60 || ':' || lpad((l.deger % 60)::text, 2, '0'),
                        l.sinir / 60, greatest(0, l.sinir - l.deger) / 60 || ':' || lpad((greatest(0, l.sinir - l.deger) % 60)::text, 2, '0')) as mesaj
          from ftl_durumu f
          cross join lateral (values ('günlük görev süresi', f.fdp_dk, 780), ('7 günlük görev süresi', f.gorev_7g_dk, 3600),
                                     ('28 günlük uçuş süresi', f.ucus_28g_dk, 6000)) l(ad, deger, sinir)
          where f.gun between current_date and current_date + 6 and l.deger >= l.sinir * 0.9
            and (p_calisan is null or f.calisan_id = p_calisan)
          order by f.calisan_id, l.ad, l.deger desc) x
$$;


--
-- Name: vardiya_baslangici(date, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.vardiya_baslangici(p_tarih date, p_tur text) RETURNS timestamp without time zone
    LANGUAGE sql IMMUTABLE
    AS $$
    select p_tarih + case p_tur when 'Sabah' then time '05:00' when 'Aksam' then time '13:00' else time '21:00' end
$$;


--
-- Name: vardiya_planla(integer, date, date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.vardiya_planla(p_departman integer, p_ilk date, p_son date) RETURNS integer
    LANGUAGE plpgsql
    AS $$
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


--
-- Name: vardiya_uygun_mu(integer, date, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.vardiya_uygun_mu(p_calisan integer, p_tarih date, p_tur text, p_haric integer DEFAULT 0) RETURNS text
    LANGUAGE sql STABLE
    AS $$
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


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: ariza_kaydi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ariza_kaydi (
    id integer NOT NULL,
    ucak_id integer NOT NULL,
    sefer_id integer,
    bildiren_id integer NOT NULL,
    bildirim_zamani timestamp without time zone DEFAULT now() NOT NULL,
    bolum character varying(10) NOT NULL,
    kategori character varying(2) NOT NULL,
    aciklama character varying(300) NOT NULL,
    ucusa_engel boolean DEFAULT false NOT NULL,
    durum character varying(8) DEFAULT 'Acik'::character varying NOT NULL,
    kapatan_id integer,
    kapanis_zamani timestamp without time zone,
    yapilan_islem character varying(300),
    CONSTRAINT ariza_kaydi_bolum_check CHECK (((bolum)::text = ANY ((ARRAY['Kabin'::character varying, 'Kokpit'::character varying, 'Motor'::character varying, 'Govde'::character varying, 'Elektrik'::character varying])::text[]))),
    CONSTRAINT ariza_kaydi_check CHECK ((((durum)::text = 'Kapandi'::text) = (kapatan_id IS NOT NULL))),
    CONSTRAINT ariza_kaydi_durum_check CHECK (((durum)::text = ANY ((ARRAY['Acik'::character varying, 'Kapandi'::character varying])::text[]))),
    CONSTRAINT ariza_kaydi_kategori_check CHECK (((kategori)::text = ANY ((ARRAY['B1'::character varying, 'B2'::character varying])::text[])))
);


--
-- Name: TABLE ariza_kaydi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.ariza_kaydi IS 'Arıza bildirimleri; uçuşa engel açık arıza varken uçak kalkamaz';


--
-- Name: COLUMN ariza_kaydi.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.id IS 'Birincil anahtar';


--
-- Name: COLUMN ariza_kaydi.ucak_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.ucak_id IS '→ ucak.id';


--
-- Name: COLUMN ariza_kaydi.sefer_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.sefer_id IS 'Arızanın görüldüğü sefer → sefer.id';


--
-- Name: COLUMN ariza_kaydi.bildiren_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.bildiren_id IS 'Bildiren (pilot / teknisyen) → calisan.id';


--
-- Name: COLUMN ariza_kaydi.bildirim_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.bildirim_zamani IS 'Bildirim anı';


--
-- Name: COLUMN ariza_kaydi.bolum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.bolum IS 'Kabin / Kokpit / Motor / Govde / Elektrik';


--
-- Name: COLUMN ariza_kaydi.kategori; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.kategori IS 'B1 / B2: kapatacak teknisyenin lisansı';


--
-- Name: COLUMN ariza_kaydi.aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.aciklama IS 'Arızanın tarifi';


--
-- Name: COLUMN ariza_kaydi.ucusa_engel; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.ucusa_engel IS 'Uçuşa engel mi (MEL dışı)';


--
-- Name: COLUMN ariza_kaydi.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.durum IS 'Acik / Kapandi (kapandıysa kapatan dolu olmalı)';


--
-- Name: COLUMN ariza_kaydi.kapatan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.kapatan_id IS 'Kapatan teknisyen → calisan.id';


--
-- Name: COLUMN ariza_kaydi.kapanis_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.kapanis_zamani IS 'Kapanış anı';


--
-- Name: COLUMN ariza_kaydi.yapilan_islem; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ariza_kaydi.yapilan_islem IS 'Yapılan onarım';


--
-- Name: ariza_kaydi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ariza_kaydi_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ariza_kaydi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ariza_kaydi_id_seq OWNED BY public.ariza_kaydi.id;


--
-- Name: bagaj_etiket_sira; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bagaj_etiket_sira
    START WITH 100001
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bagaj; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bagaj (
    id integer NOT NULL,
    bilet_id integer NOT NULL,
    etiket_no character varying(12) DEFAULT ('AK'::text || nextval('public.bagaj_etiket_sira'::regclass)) NOT NULL,
    agirlik numeric(4,1) NOT NULL,
    ucret numeric(10,2) DEFAULT 0 NOT NULL,
    durum character varying(8) DEFAULT 'Alindi'::character varying NOT NULL,
    CONSTRAINT bagaj_agirlik_check CHECK ((agirlik > (0)::numeric)),
    CONSTRAINT bagaj_durum_check CHECK (((durum)::text = ANY ((ARRAY['Alindi'::character varying, 'Yuklendi'::character varying, 'Teslim'::character varying, 'Kayip'::character varying])::text[])))
);


--
-- Name: TABLE bagaj; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.bagaj IS 'Bagaj kayıtları (bilet başına bir kayıt)';


--
-- Name: COLUMN bagaj.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bagaj.id IS 'Birincil anahtar';


--
-- Name: COLUMN bagaj.bilet_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bagaj.bilet_id IS '→ bilet.id; tekil (bire-bir)';


--
-- Name: COLUMN bagaj.etiket_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bagaj.etiket_no IS 'Bagaj etiketi; tekil';


--
-- Name: COLUMN bagaj.agirlik; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bagaj.agirlik IS 'Ağırlık (kg)';


--
-- Name: COLUMN bagaj.ucret; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bagaj.ucret IS 'Fazla bagaj ücreti (TL)';


--
-- Name: COLUMN bagaj.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bagaj.durum IS 'Alindi / Yuklendi / Teslim / Kayip';


--
-- Name: bagaj_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bagaj_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bagaj_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bagaj_id_seq OWNED BY public.bagaj.id;


--
-- Name: bakim_araligi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bakim_araligi (
    tur character varying(10) NOT NULL,
    aralik_saat integer NOT NULL,
    CONSTRAINT bakim_araligi_aralik_saat_check CHECK ((aralik_saat > 0))
);


--
-- Name: TABLE bakim_araligi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.bakim_araligi IS 'Zorunlu bakım aralıkları (parametre)';


--
-- Name: COLUMN bakim_araligi.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_araligi.tur IS 'A-check / C-check';


--
-- Name: COLUMN bakim_araligi.aralik_saat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_araligi.aralik_saat IS 'Kaç uçuş saatinde bir yapılır (750 / 7500)';


--
-- Name: ucak; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ucak (
    id integer NOT NULL,
    kuyruk_no character varying(10) NOT NULL,
    model_id integer NOT NULL,
    uretim_yili integer NOT NULL,
    toplam_ucus_saati numeric(9,1) DEFAULT 0 NOT NULL,
    son_acheck_saati numeric(9,1) DEFAULT 0 NOT NULL,
    son_bakim_tarihi date,
    durum character varying(10) DEFAULT 'Aktif'::character varying NOT NULL,
    son_ccheck_saati numeric(9,1),
    CONSTRAINT ucak_durum_check CHECK (((durum)::text = ANY ((ARRAY['Aktif'::character varying, 'Bakimda'::character varying, 'HizmetDisi'::character varying])::text[]))),
    CONSTRAINT ucak_toplam_ucus_saati_check CHECK ((toplam_ucus_saati >= (0)::numeric)),
    CONSTRAINT ucak_uretim_yili_check CHECK (((uretim_yili >= 1970) AND (uretim_yili <= 2100)))
);


--
-- Name: TABLE ucak; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.ucak IS 'Filodaki uçaklar ve bakım sayaçları';


--
-- Name: COLUMN ucak.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.id IS 'Birincil anahtar';


--
-- Name: COLUMN ucak.kuyruk_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.kuyruk_no IS 'Tescil / kuyruk no (TC-AKA); tekil';


--
-- Name: COLUMN ucak.model_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.model_id IS '→ ucak_model.id';


--
-- Name: COLUMN ucak.uretim_yili; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.uretim_yili IS 'Üretim yılı';


--
-- Name: COLUMN ucak.toplam_ucus_saati; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.toplam_ucus_saati IS 'Toplam uçuş saati';


--
-- Name: COLUMN ucak.son_acheck_saati; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.son_acheck_saati IS 'Son A-check yapıldığındaki uçuş saati (her 750 saatte bir)';


--
-- Name: COLUMN ucak.son_bakim_tarihi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.son_bakim_tarihi IS 'Son bakım tarihi';


--
-- Name: COLUMN ucak.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.durum IS 'Aktif / Bakimda / HizmetDisi';


--
-- Name: COLUMN ucak.son_ccheck_saati; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak.son_ccheck_saati IS 'Son C-check yapıldığındaki uçuş saati (her 7500 saatte bir)';


--
-- Name: ucak_model; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ucak_model (
    id integer NOT NULL,
    marka_id integer NOT NULL,
    ad character varying(50) NOT NULL,
    business_koltuk integer NOT NULL,
    ekonomi_koltuk integer NOT NULL,
    toplam_koltuk integer GENERATED ALWAYS AS ((business_koltuk + ekonomi_koltuk)) STORED,
    menzil_km integer NOT NULL,
    min_kabin_memuru integer NOT NULL,
    CONSTRAINT ucak_model_business_koltuk_check CHECK (((business_koltuk >= 0) AND ((business_koltuk % 6) = 0))),
    CONSTRAINT ucak_model_ekonomi_koltuk_check CHECK (((ekonomi_koltuk > 0) AND ((ekonomi_koltuk % 6) = 0))),
    CONSTRAINT ucak_model_menzil_km_check CHECK ((menzil_km > 0)),
    CONSTRAINT ucak_model_min_kabin_memuru_check CHECK ((min_kabin_memuru >= 1))
);


--
-- Name: TABLE ucak_model; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.ucak_model IS 'Uçak modelleri: koltuk düzeni, menzil, asgari kabin ekibi';


--
-- Name: COLUMN ucak_model.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.id IS 'Birincil anahtar';


--
-- Name: COLUMN ucak_model.marka_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.marka_id IS '→ ucak_marka.id';


--
-- Name: COLUMN ucak_model.ad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.ad IS 'Model adı (A320neo, 737-800 ...)';


--
-- Name: COLUMN ucak_model.business_koltuk; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.business_koltuk IS 'Business koltuk sayısı (6''nın katı)';


--
-- Name: COLUMN ucak_model.ekonomi_koltuk; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.ekonomi_koltuk IS 'Ekonomi koltuk sayısı (6''nın katı)';


--
-- Name: COLUMN ucak_model.toplam_koltuk; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.toplam_koltuk IS 'Toplam koltuk';


--
-- Name: COLUMN ucak_model.menzil_km; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.menzil_km IS 'Menzil (km)';


--
-- Name: COLUMN ucak_model.min_kabin_memuru; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_model.min_kabin_memuru IS 'Uçması için gereken en az kabin görevlisi';


--
-- Name: bakim_durumu; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.bakim_durumu AS
 SELECT u.id AS ucak_id,
    u.kuyruk_no,
    m.ad AS model,
    u.durum,
    u.toplam_ucus_saati,
    ((( SELECT bakim_araligi.aralik_saat
           FROM public.bakim_araligi
          WHERE ((bakim_araligi.tur)::text = 'A-check'::text)))::numeric - (u.toplam_ucus_saati - u.son_acheck_saati)) AS acheck_kalan,
    ((( SELECT bakim_araligi.aralik_saat
           FROM public.bakim_araligi
          WHERE ((bakim_araligi.tur)::text = 'C-check'::text)))::numeric - (u.toplam_ucus_saati - COALESCE(u.son_ccheck_saati, (0)::numeric))) AS ccheck_kalan,
    (( SELECT count(*) AS count
           FROM public.ariza_kaydi a
          WHERE ((a.ucak_id = u.id) AND ((a.durum)::text = 'Acik'::text))))::integer AS acik_ariza,
    (EXISTS ( SELECT 1
           FROM public.ariza_kaydi a
          WHERE ((a.ucak_id = u.id) AND ((a.durum)::text = 'Acik'::text) AND a.ucusa_engel))) AS ucusa_engel
   FROM (public.ucak u
     JOIN public.ucak_model m ON ((m.id = u.model_id)));


--
-- Name: VIEW bakim_durumu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.bakim_durumu IS 'Uçak başına A/C-check için kalan saat ve uçuşa engel arıza';


--
-- Name: bakim_kaydi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bakim_kaydi (
    id integer NOT NULL,
    ucak_id integer NOT NULL,
    tur character varying(9) NOT NULL,
    baslangic date NOT NULL,
    bitis date,
    teknisyen_id integer NOT NULL,
    aciklama character varying(300) DEFAULT ''::character varying NOT NULL,
    kategori character varying(2) DEFAULT 'B1'::character varying NOT NULL,
    kapatan_id integer,
    CONSTRAINT bakim_kaydi_check CHECK (((bitis IS NULL) OR (bitis >= baslangic))),
    CONSTRAINT bakim_kaydi_kategori_check CHECK (((kategori)::text = ANY ((ARRAY['B1'::character varying, 'B2'::character varying])::text[]))),
    CONSTRAINT bakim_kaydi_tur_check CHECK (((tur)::text = ANY ((ARRAY['Periyodik'::character varying, 'Ariza'::character varying])::text[])))
);


--
-- Name: TABLE bakim_kaydi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.bakim_kaydi IS 'Bakım kayıtları; bakim_atama: lisanssız teknisyen atanamaz, bakim_kapatma: yetkisiz kapatılamaz';


--
-- Name: COLUMN bakim_kaydi.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.id IS 'Birincil anahtar';


--
-- Name: COLUMN bakim_kaydi.ucak_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.ucak_id IS '→ ucak.id';


--
-- Name: COLUMN bakim_kaydi.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.tur IS 'Periyodik (A/C-check) / Ariza';


--
-- Name: COLUMN bakim_kaydi.baslangic; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.baslangic IS 'Başlangıç tarihi';


--
-- Name: COLUMN bakim_kaydi.bitis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.bitis IS 'Bitiş tarihi; boşsa bakım sürüyor';


--
-- Name: COLUMN bakim_kaydi.teknisyen_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.teknisyen_id IS 'Atanan teknisyen → calisan.id';


--
-- Name: COLUMN bakim_kaydi.aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.aciklama IS 'Yapılacak iş';


--
-- Name: COLUMN bakim_kaydi.kategori; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.kategori IS 'B1 (mekanik) / B2 (elektrik-aviyonik) lisans gereği';


--
-- Name: COLUMN bakim_kaydi.kapatan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bakim_kaydi.kapatan_id IS 'Bakımı kapatan teknisyen → calisan.id';


--
-- Name: bakim_kaydi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bakim_kaydi_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bakim_kaydi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bakim_kaydi_id_seq OWNED BY public.bakim_kaydi.id;


--
-- Name: pnr_sira; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pnr_sira
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bilet; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bilet (
    id integer NOT NULL,
    pnr character varying(12) DEFAULT ('AKEM'::text || nextval('public.pnr_sira'::regclass)) NOT NULL,
    sefer_id integer NOT NULL,
    yolcu_id integer NOT NULL,
    sinif character varying(8) DEFAULT 'Ekonomi'::character varying NOT NULL,
    paket character varying(8) DEFAULT 'Eco'::character varying NOT NULL,
    fiyat numeric(10,2) NOT NULL,
    bagaj_hakki integer DEFAULT 20 NOT NULL,
    koltuk_no character varying(4),
    kabin_bagaji character varying(10) DEFAULT '8 kg'::character varying NOT NULL,
    durum character varying(5) DEFAULT 'Aktif'::character varying NOT NULL,
    iade_tutari numeric(10,2) DEFAULT 0 NOT NULL,
    check_in_yapildi boolean DEFAULT false NOT NULL,
    bindi boolean DEFAULT false NOT NULL,
    satis_zamani timestamp without time zone DEFAULT now() NOT NULL,
    iptal_zamani timestamp without time zone,
    satin_alan character varying(40),
    CONSTRAINT bilet_check CHECK ((((paket)::text = 'Business'::text) = ((sinif)::text = 'Business'::text))),
    CONSTRAINT bilet_durum_check CHECK (((durum)::text = ANY ((ARRAY['Aktif'::character varying, 'Iptal'::character varying])::text[]))),
    CONSTRAINT bilet_fiyat_check CHECK ((fiyat > (0)::numeric)),
    CONSTRAINT bilet_paket_check CHECK (((paket)::text = ANY ((ARRAY['Basic'::character varying, 'Eco'::character varying, 'Flex'::character varying, 'Business'::character varying])::text[]))),
    CONSTRAINT bilet_sinif_check CHECK (((sinif)::text = ANY ((ARRAY['Ekonomi'::character varying, 'Business'::character varying])::text[])))
);


--
-- Name: TABLE bilet; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.bilet IS 'Biletler: yolcuyu sefere bağlar (yolcu–sefer çoka-çok ilişkisinin ara tablosu)';


--
-- Name: COLUMN bilet.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.id IS 'Birincil anahtar';


--
-- Name: COLUMN bilet.pnr; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.pnr IS 'Rezervasyon kodu (AKEM82470); tekil';


--
-- Name: COLUMN bilet.sefer_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.sefer_id IS 'Sefer → sefer.id';


--
-- Name: COLUMN bilet.yolcu_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.yolcu_id IS 'Yolcu → yolcu.id (aynı yolcu aynı sefere iki aktif bilet alamaz)';


--
-- Name: COLUMN bilet.sinif; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.sinif IS 'Ekonomi / Business';


--
-- Name: COLUMN bilet.paket; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.paket IS 'Basic / Eco / Flex / Business';


--
-- Name: COLUMN bilet.fiyat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.fiyat IS 'Ödenen fiyat (TL)';


--
-- Name: COLUMN bilet.bagaj_hakki; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.bagaj_hakki IS 'Bagaj hakkı (kg)';


--
-- Name: COLUMN bilet.koltuk_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.koltuk_no IS 'Koltuk (check-in ile verilir; bir koltuğa tek yolcu)';


--
-- Name: COLUMN bilet.kabin_bagaji; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.kabin_bagaji IS 'Kabin bagajı';


--
-- Name: COLUMN bilet.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.durum IS 'Aktif / Iptal';


--
-- Name: COLUMN bilet.iade_tutari; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.iade_tutari IS 'İptalde iade edilen tutar';


--
-- Name: COLUMN bilet.check_in_yapildi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.check_in_yapildi IS 'Check-in yapıldı mı';


--
-- Name: COLUMN bilet.bindi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.bindi IS 'Uçağa bindi mi (boarding)';


--
-- Name: COLUMN bilet.satis_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.satis_zamani IS 'Satış anı';


--
-- Name: COLUMN bilet.iptal_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.iptal_zamani IS 'İptal anı';


--
-- Name: COLUMN bilet.satin_alan; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.bilet.satin_alan IS 'Müşteri hesabıyla alındıysa kullanıcı adı; satış ofisinden ise boş';


--
-- Name: bilet_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bilet_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bilet_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bilet_id_seq OWNED BY public.bilet.id;


--
-- Name: calisan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.calisan (
    id integer NOT NULL,
    ad_soyad character varying(100) NOT NULL,
    departman_id integer NOT NULL,
    unvan character varying(60) NOT NULL,
    ise_giris_tarihi date NOT NULL,
    durum character varying(8) DEFAULT 'Aktif'::character varying NOT NULL,
    us_havalimani_id integer,
    CONSTRAINT calisan_durum_check CHECK (((durum)::text = ANY ((ARRAY['Aktif'::character varying, 'Izinli'::character varying, 'Raporlu'::character varying, 'Ayrildi'::character varying])::text[])))
);


--
-- Name: TABLE calisan; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.calisan IS 'Bütün personel (pilot, kabin, teknisyen, yer ve ofis çalışanları)';


--
-- Name: COLUMN calisan.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.id IS 'Birincil anahtar';


--
-- Name: COLUMN calisan.ad_soyad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.ad_soyad IS 'Ad soyad';


--
-- Name: COLUMN calisan.departman_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.departman_id IS 'Çalıştığı departman → departman.id';


--
-- Name: COLUMN calisan.unvan; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.unvan IS 'Unvan (Kaptan, Teknisyen, Check-in Görevlisi ...)';


--
-- Name: COLUMN calisan.ise_giris_tarihi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.ise_giris_tarihi IS 'İşe başlama tarihi';


--
-- Name: COLUMN calisan.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.durum IS 'Aktif / Izinli / Raporlu / Ayrildi';


--
-- Name: COLUMN calisan.us_havalimani_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.calisan.us_havalimani_id IS 'Personelin üssü → havalimani.id';


--
-- Name: calisan_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.calisan_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: calisan_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.calisan_id_seq OWNED BY public.calisan.id;


--
-- Name: departman; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.departman (
    id integer NOT NULL,
    kod character varying(12) NOT NULL,
    ad character varying(60) NOT NULL,
    sef_id integer
);


--
-- Name: TABLE departman; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.departman IS 'Şirket birimleri (Yönetim, Uçuş, Kabin, Bakım, Satış ...) ve şefleri';


--
-- Name: COLUMN departman.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.departman.id IS 'Birincil anahtar';


--
-- Name: COLUMN departman.kod; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.departman.kod IS 'Kısa kod (ör. YONETIM, BAKIM); tekil';


--
-- Name: COLUMN departman.ad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.departman.ad IS 'Departmanın adı';


--
-- Name: COLUMN departman.sef_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.departman.sef_id IS 'Departman şefi → calisan.id';


--
-- Name: departman_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.departman_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: departman_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.departman_id_seq OWNED BY public.departman.id;


--
-- Name: ekip_checkin; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ekip_checkin (
    calisan_id integer NOT NULL,
    gun date NOT NULL,
    zaman timestamp without time zone DEFAULT now() NOT NULL,
    kaynak character varying(10) DEFAULT 'Mobil'::character varying NOT NULL,
    CONSTRAINT ekip_checkin_kaynak_check CHECK (((kaynak)::text = ANY ((ARRAY['Mobil'::character varying, 'IOCC'::character varying])::text[])))
);


--
-- Name: TABLE ekip_checkin; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.ekip_checkin IS '"Göreve hazırım" bildirimleri; yapılmazsa IOCC alarm verir ve nöbetçi atar';


--
-- Name: COLUMN ekip_checkin.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ekip_checkin.calisan_id IS 'Bildirimi yapan → calisan.id (gün ile birlikte anahtar)';


--
-- Name: COLUMN ekip_checkin.gun; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ekip_checkin.gun IS 'Görev günü (kişi başına günde bir bildirim)';


--
-- Name: COLUMN ekip_checkin.zaman; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ekip_checkin.zaman IS 'Bildirim anı';


--
-- Name: COLUMN ekip_checkin.kaynak; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ekip_checkin.kaynak IS 'Mobil (ekip portalı) / IOCC (elle)';


--
-- Name: otel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.otel (
    havalimani_id integer NOT NULL,
    ad character varying(80) NOT NULL,
    adres character varying(150) NOT NULL,
    telefon character varying(20) NOT NULL
);


--
-- Name: TABLE otel; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.otel IS 'İstanbul dışında gece kalan ekibin oteli; her havalimanında bir otel';


--
-- Name: COLUMN otel.havalimani_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.otel.havalimani_id IS 'Birincil anahtar ve → havalimani.id';


--
-- Name: COLUMN otel.ad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.otel.ad IS 'Otel adı';


--
-- Name: COLUMN otel.adres; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.otel.adres IS 'Adres';


--
-- Name: COLUMN otel.telefon; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.otel.telefon IS 'Otelin telefonu (kişisel veri değil, şifresiz)';


--
-- Name: sefer; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sefer (
    id integer NOT NULL,
    sefer_no character varying(10) NOT NULL,
    program_id integer,
    kalkis_id integer NOT NULL,
    varis_id integer NOT NULL,
    ucak_id integer NOT NULL,
    kalkis_zamani timestamp without time zone NOT NULL,
    sure_dakika integer DEFAULT 90 NOT NULL,
    kapi character varying(5) NOT NULL,
    fiyat numeric(10,2) NOT NULL,
    business_fiyat numeric(10,2) NOT NULL,
    durum character varying(10) DEFAULT 'Planlandi'::character varying NOT NULL,
    gecikme_dakika integer DEFAULT 0 NOT NULL,
    rotar_kodu character varying(2),
    rotar_aciklama character varying(100) DEFAULT ''::character varying NOT NULL,
    gercek_kalkis timestamp without time zone,
    gercek_inis timestamp without time zone,
    varis_kapi character varying(5),
    CONSTRAINT sefer_check CHECK ((kalkis_id <> varis_id)),
    CONSTRAINT sefer_check1 CHECK ((business_fiyat >= fiyat)),
    CONSTRAINT sefer_durum_check CHECK (((durum)::text = ANY ((ARRAY['Planlandi'::character varying, 'Boarding'::character varying, 'Kalkti'::character varying, 'Indi'::character varying, 'Iptal'::character varying])::text[]))),
    CONSTRAINT sefer_fiyat_check CHECK ((fiyat > (0)::numeric)),
    CONSTRAINT sefer_gecikme_dakika_check CHECK ((gecikme_dakika >= 0)),
    CONSTRAINT sefer_sure_dakika_check CHECK ((sure_dakika > 0))
);


--
-- Name: TABLE sefer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.sefer IS 'Tek tek uçuşlar: tarih/saat, uçak, kapı, fiyat, durum ve rötar';


--
-- Name: COLUMN sefer.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.id IS 'Birincil anahtar';


--
-- Name: COLUMN sefer.sefer_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.sefer_no IS 'Sefer numarası (AK101)';


--
-- Name: COLUMN sefer.program_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.program_id IS 'Üretildiği tarife → sefer_programi.id';


--
-- Name: COLUMN sefer.kalkis_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.kalkis_id IS 'Kalkış havalimanı → havalimani.id';


--
-- Name: COLUMN sefer.varis_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.varis_id IS 'Varış havalimanı → havalimani.id (kalkışla aynı olamaz)';


--
-- Name: COLUMN sefer.ucak_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.ucak_id IS 'Uçağı → ucak.id';


--
-- Name: COLUMN sefer.kalkis_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.kalkis_zamani IS 'Planlanan kalkış (rötarsız)';


--
-- Name: COLUMN sefer.sure_dakika; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.sure_dakika IS 'Uçuş süresi (dk)';


--
-- Name: COLUMN sefer.kapi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.kapi IS 'Kalkış kapısı';


--
-- Name: COLUMN sefer.fiyat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.fiyat IS 'Ekonomi bilet fiyatı (TL)';


--
-- Name: COLUMN sefer.business_fiyat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.business_fiyat IS 'Business bilet fiyatı (TL), ekonomiden düşük olamaz';


--
-- Name: COLUMN sefer.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.durum IS 'Planlandi / Boarding / Kalkti / Indi / Iptal';


--
-- Name: COLUMN sefer.gecikme_dakika; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.gecikme_dakika IS 'Rötar (dk); gerçek kalkış = kalkis_zamani + gecikme_dakika';


--
-- Name: COLUMN sefer.rotar_kodu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.rotar_kodu IS 'Rötar nedeni kodu';


--
-- Name: COLUMN sefer.rotar_aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.rotar_aciklama IS 'Rötar nedeni ("Zincirleme rötar" = önceki seferden geçti)';


--
-- Name: COLUMN sefer.gercek_kalkis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.gercek_kalkis IS 'Gerçekleşen kalkış anı';


--
-- Name: COLUMN sefer.gercek_inis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.gercek_inis IS 'Gerçekleşen iniş anı';


--
-- Name: COLUMN sefer.varis_kapi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer.varis_kapi IS 'Varış kapısı';


--
-- Name: sefer_ekibi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sefer_ekibi (
    sefer_id integer NOT NULL,
    calisan_id integer NOT NULL,
    gorev character varying(14) NOT NULL,
    CONSTRAINT sefer_ekibi_gorev_check CHECK (((gorev)::text = ANY ((ARRAY['Kaptan'::character varying, 'Birinci Subay'::character varying, 'Kabin Amiri'::character varying, 'Kabin Memuru'::character varying])::text[])))
);


--
-- Name: TABLE sefer_ekibi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.sefer_ekibi IS 'Hangi seferde kim, hangi görevle (çoka-çok); sefer_ekibi_ftl tetikleyicisi FTL ihlalini reddeder';


--
-- Name: COLUMN sefer_ekibi.sefer_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_ekibi.sefer_id IS 'Sefer → sefer.id';


--
-- Name: COLUMN sefer_ekibi.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_ekibi.calisan_id IS 'Ekip üyesi → calisan.id';


--
-- Name: COLUMN sefer_ekibi.gorev; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_ekibi.gorev IS 'Kaptan / Birinci Subay / Kabin Amiri / Kabin Memuru';


--
-- Name: ekip_gorev_gunu; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.ekip_gorev_gunu AS
 WITH gunluk AS (
         SELECT se.calisan_id,
            (s.kalkis_zamani)::date AS gun,
            min((s.kalkis_zamani + make_interval(mins => s.gecikme_dakika))) AS ilk_kalkis,
            (array_agg(s.varis_id ORDER BY s.kalkis_zamani DESC))[1] AS son_varis,
            (array_agg(s.id ORDER BY s.kalkis_zamani))[1] AS ilk_sefer,
            string_agg((s.sefer_no)::text, ', '::text ORDER BY s.kalkis_zamani) AS seferler
           FROM (public.sefer_ekibi se
             JOIN public.sefer s ON ((s.id = se.sefer_id)))
          WHERE ((s.durum)::text <> 'Iptal'::text)
          GROUP BY se.calisan_id, ((s.kalkis_zamani)::date)
        )
 SELECT g.calisan_id,
    g.gun,
    g.ilk_sefer,
    g.seferler,
    (g.ilk_kalkis - '01:00:00'::interval) AS rapor_saati,
    (g.ilk_kalkis - '01:45:00'::interval) AS transfer_saati,
    ci.zaman AS checkin_zamani,
        CASE
            WHEN (g.son_varis <> COALESCE(c.us_havalimani_id, 1)) THEN o.ad
            ELSE NULL::character varying
        END AS otel,
        CASE
            WHEN (g.son_varis <> COALESCE(c.us_havalimani_id, 1)) THEN o.adres
            ELSE NULL::character varying
        END AS otel_adres,
        CASE
            WHEN (g.son_varis <> COALESCE(c.us_havalimani_id, 1)) THEN o.telefon
            ELSE NULL::character varying
        END AS otel_telefon
   FROM (((gunluk g
     JOIN public.calisan c ON ((c.id = g.calisan_id)))
     LEFT JOIN public.ekip_checkin ci ON (((ci.calisan_id = g.calisan_id) AND (ci.gun = g.gun))))
     LEFT JOIN public.otel o ON ((o.havalimani_id = g.son_varis)));


--
-- Name: VIEW ekip_gorev_gunu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.ekip_gorev_gunu IS 'Ekibin görev günleri: rapor saati, check-in, otel ve transfer';


--
-- Name: kabin_memuru; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.kabin_memuru (
    calisan_id integer NOT NULL,
    rutbe character varying(12) NOT NULL,
    sertifika_bitis date NOT NULL,
    diller character varying(100) DEFAULT ''::character varying NOT NULL,
    CONSTRAINT kabin_memuru_rutbe_check CHECK (((rutbe)::text = ANY ((ARRAY['Kabin Amiri'::character varying, 'Kabin Memuru'::character varying])::text[])))
);


--
-- Name: TABLE kabin_memuru; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.kabin_memuru IS 'Kabin ekibi bilgileri; calisan tablosunun alt tipi';


--
-- Name: COLUMN kabin_memuru.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kabin_memuru.calisan_id IS 'Birincil anahtar ve → calisan.id';


--
-- Name: COLUMN kabin_memuru.rutbe; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kabin_memuru.rutbe IS 'Kabin Amiri / Kabin Memuru';


--
-- Name: COLUMN kabin_memuru.sertifika_bitis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kabin_memuru.sertifika_bitis IS 'Kabin sertifikasının bitişi';


--
-- Name: COLUMN kabin_memuru.diller; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kabin_memuru.diller IS 'Konuştuğu yabancı diller';


--
-- Name: pilot; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pilot (
    calisan_id integer NOT NULL,
    rutbe character varying(14) NOT NULL,
    lisans_no character varying(20) NOT NULL,
    lisans_turu character varying(4) NOT NULL,
    saglik_rapor_bitis date NOT NULL,
    son_egitim_tarihi date NOT NULL,
    toplam_ucus_saati numeric(8,1) DEFAULT 0 NOT NULL,
    CONSTRAINT pilot_lisans_turu_check CHECK (((lisans_turu)::text = ANY ((ARRAY['ATPL'::character varying, 'CPL'::character varying])::text[]))),
    CONSTRAINT pilot_rutbe_check CHECK (((rutbe)::text = ANY ((ARRAY['Kaptan'::character varying, 'Birinci Subay'::character varying])::text[]))),
    CONSTRAINT pilot_toplam_ucus_saati_check CHECK ((toplam_ucus_saati >= (0)::numeric))
);


--
-- Name: TABLE pilot; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.pilot IS 'Pilot bilgileri; calisan tablosunun alt tipi (anahtar = calisan_id)';


--
-- Name: COLUMN pilot.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.calisan_id IS 'Birincil anahtar ve → calisan.id';


--
-- Name: COLUMN pilot.rutbe; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.rutbe IS 'Kaptan / Birinci Subay';


--
-- Name: COLUMN pilot.lisans_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.lisans_no IS 'Pilot lisans numarası; tekil';


--
-- Name: COLUMN pilot.lisans_turu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.lisans_turu IS 'ATPL (havayolu) / CPL (ticari)';


--
-- Name: COLUMN pilot.saglik_rapor_bitis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.saglik_rapor_bitis IS 'Sağlık raporunun bitişi; geçmişse görev verilmez';


--
-- Name: COLUMN pilot.son_egitim_tarihi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.son_egitim_tarihi IS 'Son simülatör / tazeleme eğitimi';


--
-- Name: COLUMN pilot.toplam_ucus_saati; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot.toplam_ucus_saati IS 'Kariyer boyunca toplam uçuş saati';


--
-- Name: ftl_durumu; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.ftl_durumu AS
 SELECT g.calisan_id,
    g.gun,
    g.gorev_bas,
    g.gorev_bit,
    g.sektor,
    g.fdp_dk,
    g.ucus_dk,
    g.dinlenme_dk,
    g.gerekli_dinlenme_dk,
    g.gorev_7g_dk,
    g.ucus_28g_dk,
    g.ucus_365g_dk,
    g.ihlal,
    c.ad_soyad,
    COALESCE(p.rutbe, k.rutbe) AS rutbe
   FROM (((public.ekip_gorevleri() g(calisan_id, gun, gorev_bas, gorev_bit, sektor, fdp_dk, ucus_dk, dinlenme_dk, gerekli_dinlenme_dk, gorev_7g_dk, ucus_28g_dk, ucus_365g_dk, ihlal)
     JOIN public.calisan c ON ((c.id = g.calisan_id)))
     LEFT JOIN public.pilot p ON ((p.calisan_id = g.calisan_id)))
     LEFT JOIN public.kabin_memuru k ON ((k.calisan_id = g.calisan_id)));


--
-- Name: VIEW ftl_durumu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.ftl_durumu IS 'Her ekip üyesinin günlük görev süresi, dinlenmesi, 7/28/365 gün toplamları ve FTL ihlali';


--
-- Name: gelir_onay; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.gelir_onay (
    id integer NOT NULL,
    tur character varying(10) NOT NULL,
    hedef_id integer,
    konu text NOT NULL,
    eski text NOT NULL,
    yeni text NOT NULL,
    veri jsonb DEFAULT '{}'::jsonb NOT NULL,
    isteyen_id integer NOT NULL,
    istek_zamani timestamp without time zone DEFAULT now() NOT NULL,
    durum character varying(10) DEFAULT 'Bekliyor'::character varying NOT NULL,
    karar_veren_id integer,
    karar_zamani timestamp without time zone,
    CONSTRAINT gelir_onay_durum_check CHECK (((durum)::text = ANY ((ARRAY['Bekliyor'::character varying, 'Onaylandi'::character varying, 'Reddedildi'::character varying])::text[]))),
    CONSTRAINT gelir_onay_tur_check CHECK (((tur)::text = ANY ((ARRAY['Fiyat'::character varying, 'Ucak'::character varying, 'Talep'::character varying, 'Sezon'::character varying, 'SezonSil'::character varying, 'Tarife'::character varying])::text[])))
);


--
-- Name: TABLE gelir_onay; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.gelir_onay IS 'Gelir birimi istekleri; admin onaylayınca gelir_karar() uygular';


--
-- Name: COLUMN gelir_onay.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.id IS 'Birincil anahtar';


--
-- Name: COLUMN gelir_onay.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.tur IS 'Fiyat / Ucak / Talep / Sezon / SezonSil / Tarife';


--
-- Name: COLUMN gelir_onay.hedef_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.hedef_id IS 'Değişecek kayıt (sefer_programi.id ya da sezon_tarifesi.id)';


--
-- Name: COLUMN gelir_onay.konu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.konu IS 'Ne değişiyor';


--
-- Name: COLUMN gelir_onay.eski; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.eski IS 'Şimdiki değer';


--
-- Name: COLUMN gelir_onay.yeni; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.yeni IS 'İstenen değer';


--
-- Name: COLUMN gelir_onay.veri; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.veri IS 'Onaylanınca uygulanacak değerler (JSON)';


--
-- Name: COLUMN gelir_onay.isteyen_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.isteyen_id IS 'İsteyen → calisan.id';


--
-- Name: COLUMN gelir_onay.istek_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.istek_zamani IS 'İstek anı';


--
-- Name: COLUMN gelir_onay.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.durum IS 'Bekliyor / Onaylandi / Reddedildi';


--
-- Name: COLUMN gelir_onay.karar_veren_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.karar_veren_id IS 'Karar veren admin → calisan.id';


--
-- Name: COLUMN gelir_onay.karar_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.gelir_onay.karar_zamani IS 'Karar anı';


--
-- Name: gelir_onay_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.gelir_onay_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: gelir_onay_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.gelir_onay_id_seq OWNED BY public.gelir_onay.id;


--
-- Name: hat_talebi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hat_talebi (
    program_id integer NOT NULL,
    gunluk_talep integer NOT NULL,
    guncelleme timestamp without time zone DEFAULT now() NOT NULL,
    CONSTRAINT hat_talebi_gunluk_talep_check CHECK ((gunluk_talep >= 0))
);


--
-- Name: TABLE hat_talebi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.hat_talebi IS 'Hattın günlük baz talebi (tarifedeki uçuş başına bir kayıt)';


--
-- Name: COLUMN hat_talebi.program_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.hat_talebi.program_id IS 'Birincil anahtar ve → sefer_programi.id';


--
-- Name: COLUMN hat_talebi.gunluk_talep; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.hat_talebi.gunluk_talep IS 'Günde beklenen yolcu';


--
-- Name: COLUMN hat_talebi.guncelleme; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.hat_talebi.guncelleme IS 'Son güncelleme';


--
-- Name: havalimani; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.havalimani (
    id integer NOT NULL,
    kod character(3) NOT NULL,
    ad character varying(100) NOT NULL,
    sehir character varying(50) NOT NULL,
    ulke character varying(50) DEFAULT 'Türkiye'::character varying NOT NULL
);


--
-- Name: TABLE havalimani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.havalimani IS 'Havalimanları';


--
-- Name: COLUMN havalimani.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.havalimani.id IS 'Birincil anahtar';


--
-- Name: COLUMN havalimani.kod; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.havalimani.kod IS 'IATA kodu (IST, ESB ...); tekil';


--
-- Name: COLUMN havalimani.ad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.havalimani.ad IS 'Havalimanı adı';


--
-- Name: COLUMN havalimani.sehir; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.havalimani.sehir IS 'Şehir';


--
-- Name: COLUMN havalimani.ulke; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.havalimani.ulke IS 'Ülke; Türkiye dışı ise dış hat sayılır';


--
-- Name: havalimani_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.havalimani_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: havalimani_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.havalimani_id_seq OWNED BY public.havalimani.id;


--
-- Name: iocc_alarm; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.iocc_alarm AS
SELECT
    NULL::timestamp without time zone AS zaman,
    NULL::text AS seviye,
    NULL::text AS tur,
    NULL::integer AS sefer_id,
    NULL::integer AS calisan_id,
    NULL::text AS mesaj;


--
-- Name: VIEW iocc_alarm; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.iocc_alarm IS 'IOCC alarmları: check-in yok, eksik ekip, FTL, bakım, kapı çakışması, rötar, özel talep';


--
-- Name: iocc_olay; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.iocc_olay (
    id integer NOT NULL,
    zaman timestamp without time zone DEFAULT now() NOT NULL,
    tur character varying(20) NOT NULL,
    sefer_id integer,
    aciklama character varying(300) NOT NULL
);


--
-- Name: TABLE iocc_olay; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.iocc_olay IS 'IOCC operasyon günlüğü: rötar, uçak değişimi, ekip takası, yedek atama';


--
-- Name: COLUMN iocc_olay.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.iocc_olay.id IS 'Birincil anahtar';


--
-- Name: COLUMN iocc_olay.zaman; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.iocc_olay.zaman IS 'Olay anı';


--
-- Name: COLUMN iocc_olay.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.iocc_olay.tur IS 'Rotar / Ucak Degisimi / Ekip Takasi / Yedek Atandi / Yedek Yok ...';


--
-- Name: COLUMN iocc_olay.sefer_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.iocc_olay.sefer_id IS 'İlgili sefer → sefer.id';


--
-- Name: COLUMN iocc_olay.aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.iocc_olay.aciklama IS 'Ne olduğu';


--
-- Name: iocc_olay_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.iocc_olay_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: iocc_olay_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.iocc_olay_id_seq OWNED BY public.iocc_olay.id;


--
-- Name: izin; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.izin (
    id integer NOT NULL,
    calisan_id integer NOT NULL,
    tur character varying(8) NOT NULL,
    baslangic date NOT NULL,
    bitis date NOT NULL,
    durum character varying(10) DEFAULT 'Bekliyor'::character varying NOT NULL,
    aciklama character varying(200) DEFAULT ''::character varying NOT NULL,
    talep_zamani timestamp without time zone DEFAULT now() NOT NULL,
    onaylayan_id integer,
    CONSTRAINT izin_check CHECK ((bitis >= baslangic)),
    CONSTRAINT izin_durum_check CHECK (((durum)::text = ANY ((ARRAY['Bekliyor'::character varying, 'Onaylandi'::character varying, 'Reddedildi'::character varying])::text[]))),
    CONSTRAINT izin_tur_check CHECK (((tur)::text = ANY ((ARRAY['Yillik'::character varying, 'Rapor'::character varying, 'Mazeret'::character varying, 'Egitim'::character varying])::text[])))
);


--
-- Name: TABLE izin; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.izin IS 'İzin talepleri; onaylanınca uçucunun görevleri izin_onayla() ile devredilir';


--
-- Name: COLUMN izin.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.id IS 'Birincil anahtar';


--
-- Name: COLUMN izin.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.calisan_id IS 'İzni isteyen → calisan.id';


--
-- Name: COLUMN izin.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.tur IS 'Yillik / Rapor / Mazeret / Egitim';


--
-- Name: COLUMN izin.baslangic; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.baslangic IS 'İznin ilk günü';


--
-- Name: COLUMN izin.bitis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.bitis IS 'İznin son günü (başlangıçtan önce olamaz)';


--
-- Name: COLUMN izin.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.durum IS 'Bekliyor / Onaylandi / Reddedildi';


--
-- Name: COLUMN izin.aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.aciklama IS 'Çalışanın notu';


--
-- Name: COLUMN izin.talep_zamani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.talep_zamani IS 'Talebin girildiği an';


--
-- Name: COLUMN izin.onaylayan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.izin.onaylayan_id IS 'Onaylayan / reddeden şef → calisan.id';


--
-- Name: izin_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.izin_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: izin_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.izin_id_seq OWNED BY public.izin.id;


--
-- Name: kapi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.kapi (
    havalimani_id integer NOT NULL,
    kod character varying(5) NOT NULL,
    dis_hat boolean NOT NULL
);


--
-- Name: TABLE kapi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.kapi IS 'Havalimanı kapıları; kapi_ata() seferlere kapı dağıtır';


--
-- Name: COLUMN kapi.havalimani_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kapi.havalimani_id IS '→ havalimani.id (kod ile birlikte anahtar)';


--
-- Name: COLUMN kapi.kod; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kapi.kod IS 'Kapı kodu (A1, B4 ...)';


--
-- Name: COLUMN kapi.dis_hat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kapi.dis_hat IS 'Dış hat (pasaport kontrollü) kapısı mı';


--
-- Name: kapi_ihtiyaci; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.kapi_ihtiyaci AS
 WITH ucuslar AS (
         SELECT s.id,
            s.ucak_id,
            s.kalkis_id,
            s.varis_id,
            s.durum,
            s.kapi,
            s.varis_kapi,
            (s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) AS kalkis,
            (s.kalkis_zamani + make_interval(mins => (s.gecikme_dakika + s.sure_dakika))) AS inis,
            (((hk.ulke)::text <> 'Türkiye'::text) OR ((hv.ulke)::text <> 'Türkiye'::text)) AS dis_hat
           FROM ((public.sefer s
             JOIN public.havalimani hk ON ((hk.id = s.kalkis_id)))
             JOIN public.havalimani hv ON ((hv.id = s.varis_id)))
          WHERE ((s.durum)::text <> 'Iptal'::text)
        ), kalkislar AS (
         SELECT k.id,
            k.ucak_id,
            k.kalkis_id,
            k.varis_id,
            k.durum,
            k.kapi,
            k.varis_kapi,
            k.kalkis,
            k.inis,
            k.dis_hat,
            ( SELECT o.id
                   FROM ucuslar o
                  WHERE ((o.ucak_id = k.ucak_id) AND (o.varis_id = k.kalkis_id) AND (o.inis <= k.kalkis) AND (o.inis > (k.kalkis - '02:30:00'::interval)))
                  ORDER BY o.inis DESC
                 LIMIT 1) AS onceki
           FROM ucuslar k
        )
 SELECT k.kalkis_id AS havalimani_id,
    k.id AS kalkis_sefer,
    o.id AS inis_sefer,
    COALESCE(o.inis, (k.kalkis - '00:50:00'::interval)) AS bas,
    (k.kalkis + '00:10:00'::interval) AS "bit",
    (k.dis_hat OR COALESCE(o.dis_hat, false)) AS dis_hat,
    (((k.durum)::text = 'Planlandi'::text) AND COALESCE(((o.durum)::text = ANY ((ARRAY['Planlandi'::character varying, 'Boarding'::character varying, 'Kalkti'::character varying])::text[])), true)) AS degisebilir,
    k.kapi AS mevcut
   FROM (kalkislar k
     LEFT JOIN ucuslar o ON ((o.id = k.onceki)))
UNION ALL
 SELECT u.varis_id AS havalimani_id,
    NULL::integer AS kalkis_sefer,
    u.id AS inis_sefer,
    u.inis AS bas,
    (u.inis + '00:30:00'::interval) AS "bit",
    u.dis_hat,
    ((u.durum)::text = ANY ((ARRAY['Planlandi'::character varying, 'Boarding'::character varying, 'Kalkti'::character varying])::text[])) AS degisebilir,
    u.varis_kapi AS mevcut
   FROM ucuslar u
  WHERE (NOT (EXISTS ( SELECT 1
           FROM kalkislar k
          WHERE (k.onceki = u.id))));


--
-- Name: VIEW kapi_ihtiyaci; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.kapi_ihtiyaci IS 'Seferlerin kapı kullanım aralıkları';


--
-- Name: kapi_cakismasi; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.kapi_cakismasi AS
 SELECT a.havalimani_id,
    a.mevcut AS kapi,
    a.kalkis_sefer,
    a.inis_sefer,
    b.kalkis_sefer AS diger_kalkis,
    b.inis_sefer AS diger_inis,
    a.bas
   FROM (public.kapi_ihtiyaci a
     JOIN public.kapi_ihtiyaci b ON (((b.havalimani_id = a.havalimani_id) AND ((b.mevcut)::text = (a.mevcut)::text) AND (ROW(b.bas, COALESCE(b.kalkis_sefer, 0), COALESCE(b.inis_sefer, 0)) > ROW(a.bas, COALESCE(a.kalkis_sefer, 0), COALESCE(a.inis_sefer, 0))) AND (b.bas < a."bit") AND (a.bas < b."bit"))));


--
-- Name: VIEW kapi_cakismasi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.kapi_cakismasi IS 'Aynı kapıya aynı anda düşen seferler';


--
-- Name: kullanici; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.kullanici (
    id integer NOT NULL,
    calisan_id integer NOT NULL,
    kullanici_adi character varying(30) NOT NULL,
    sifre_hash character varying(100) NOT NULL,
    aktif boolean DEFAULT true NOT NULL
);


--
-- Name: TABLE kullanici; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.kullanici IS 'Programa giriş hesapları; her hesap bir çalışana aittir (bire-bir)';


--
-- Name: COLUMN kullanici.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kullanici.id IS 'Birincil anahtar';


--
-- Name: COLUMN kullanici.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kullanici.calisan_id IS 'Hesabın sahibi → calisan.id (tekil: bir çalışanın tek hesabı olur)';


--
-- Name: COLUMN kullanici.kullanici_adi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kullanici.kullanici_adi IS 'Giriş adı; tekil';


--
-- Name: COLUMN kullanici.sifre_hash; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kullanici.sifre_hash IS 'Şifrenin BCrypt özeti; şifrenin kendisi saklanmaz, geri çözülemez';


--
-- Name: COLUMN kullanici.aktif; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.kullanici.aktif IS 'Hesap açık mı';


--
-- Name: kullanici_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.kullanici_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: kullanici_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.kullanici_id_seq OWNED BY public.kullanici.id;


--
-- Name: pilot_tip_yetkisi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pilot_tip_yetkisi (
    pilot_id integer NOT NULL,
    model_id integer NOT NULL
);


--
-- Name: TABLE pilot_tip_yetkisi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.pilot_tip_yetkisi IS 'Pilotun uçabildiği uçak modelleri (çoka-çok bağlantı tablosu)';


--
-- Name: COLUMN pilot_tip_yetkisi.pilot_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot_tip_yetkisi.pilot_id IS 'Pilot → pilot.calisan_id';


--
-- Name: COLUMN pilot_tip_yetkisi.model_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.pilot_tip_yetkisi.model_id IS 'Yetkili olduğu model → ucak_model.id';


--
-- Name: rotar_maliyet; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rotar_maliyet (
    kalem character varying(30) NOT NULL,
    tutar numeric(10,2) NOT NULL,
    aciklama character varying(150) NOT NULL
);


--
-- Name: TABLE rotar_maliyet; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.rotar_maliyet IS 'Rötar maliyet parametreleri; rotar_etkisi() okur';


--
-- Name: COLUMN rotar_maliyet.kalem; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.rotar_maliyet.kalem IS 'Otel / Ikram / Tazminat Ic Hat / Tazminat Dis Hat / Asgari Aktarma Suresi';


--
-- Name: COLUMN rotar_maliyet.tutar; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.rotar_maliyet.tutar IS 'Tutar (TL) ya da süre (dk)';


--
-- Name: COLUMN rotar_maliyet.aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.rotar_maliyet.aciklama IS 'Kalemin açıklaması';


--
-- Name: sefer_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sefer_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sefer_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sefer_id_seq OWNED BY public.sefer.id;


--
-- Name: sefer_programi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sefer_programi (
    id integer NOT NULL,
    sefer_no character varying(10) NOT NULL,
    kalkis_id integer NOT NULL,
    varis_id integer NOT NULL,
    model_id integer NOT NULL,
    tercih_ucak_id integer,
    kalkis_saati time without time zone NOT NULL,
    sure_dakika integer NOT NULL,
    gunler character varying(7) NOT NULL,
    gecerlilik_bas date NOT NULL,
    gecerlilik_bit date NOT NULL,
    fiyat numeric(10,2) NOT NULL,
    business_fiyat numeric(10,2) NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    CONSTRAINT sefer_programi_check CHECK ((kalkis_id <> varis_id)),
    CONSTRAINT sefer_programi_check1 CHECK ((gecerlilik_bit >= gecerlilik_bas)),
    CONSTRAINT sefer_programi_check2 CHECK ((business_fiyat >= fiyat)),
    CONSTRAINT sefer_programi_fiyat_check CHECK ((fiyat > (0)::numeric)),
    CONSTRAINT sefer_programi_gunler_check CHECK (((gunler)::text ~ '^[1-7]{1,7}$'::text)),
    CONSTRAINT sefer_programi_sure_dakika_check CHECK ((sure_dakika > 0))
);


--
-- Name: TABLE sefer_programi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.sefer_programi IS 'Haftalık tarife: her gün tekrarlanan uçuş; gerçek seferler buradan üretilir';


--
-- Name: COLUMN sefer_programi.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.id IS 'Birincil anahtar';


--
-- Name: COLUMN sefer_programi.sefer_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.sefer_no IS 'Sefer numarası (AK101); tekil';


--
-- Name: COLUMN sefer_programi.kalkis_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.kalkis_id IS 'Kalkış havalimanı → havalimani.id';


--
-- Name: COLUMN sefer_programi.varis_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.varis_id IS 'Varış havalimanı → havalimani.id';


--
-- Name: COLUMN sefer_programi.model_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.model_id IS 'Bu hatta kullanılacak model → ucak_model.id';


--
-- Name: COLUMN sefer_programi.tercih_ucak_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.tercih_ucak_id IS 'Tercih edilen uçak → ucak.id (boş olabilir)';


--
-- Name: COLUMN sefer_programi.kalkis_saati; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.kalkis_saati IS 'Kalkış saati';


--
-- Name: COLUMN sefer_programi.sure_dakika; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.sure_dakika IS 'Uçuş süresi (dk)';


--
-- Name: COLUMN sefer_programi.gunler; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.gunler IS 'Uçulan günler: 1=Pzt ... 7=Paz (1234567 = her gün)';


--
-- Name: COLUMN sefer_programi.gecerlilik_bas; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.gecerlilik_bas IS 'Tarifenin başladığı tarih';


--
-- Name: COLUMN sefer_programi.gecerlilik_bit; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.gecerlilik_bit IS 'Tarifenin bittiği tarih';


--
-- Name: COLUMN sefer_programi.fiyat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.fiyat IS 'Ekonomi taban fiyatı (TL); sezon çarpanıyla sefere yansır';


--
-- Name: COLUMN sefer_programi.business_fiyat; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.business_fiyat IS 'Business taban fiyatı (TL)';


--
-- Name: COLUMN sefer_programi.aktif; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sefer_programi.aktif IS 'Tarife kullanımda mı';


--
-- Name: sefer_programi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sefer_programi_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sefer_programi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sefer_programi_id_seq OWNED BY public.sefer_programi.id;


--
-- Name: sezon_tarifesi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sezon_tarifesi (
    id integer NOT NULL,
    ad character varying(40) NOT NULL,
    baslangic date NOT NULL,
    bitis date NOT NULL,
    carpan numeric(4,2) NOT NULL,
    talep_carpani numeric(4,2) DEFAULT 1 NOT NULL,
    CONSTRAINT sezon_tarifesi_carpan_check CHECK (((carpan >= 0.5) AND (carpan <= (3)::numeric))),
    CONSTRAINT sezon_tarifesi_check CHECK ((bitis >= baslangic)),
    CONSTRAINT sezon_tarifesi_talep_carpani_check CHECK ((talep_carpani > (0)::numeric))
);


--
-- Name: TABLE sezon_tarifesi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.sezon_tarifesi IS 'Sezonlar: tarih aralığında fiyat ve talep çarpanı';


--
-- Name: COLUMN sezon_tarifesi.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sezon_tarifesi.id IS 'Birincil anahtar';


--
-- Name: COLUMN sezon_tarifesi.ad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sezon_tarifesi.ad IS 'Sezon adı';


--
-- Name: COLUMN sezon_tarifesi.baslangic; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sezon_tarifesi.baslangic IS 'Başlangıç tarihi';


--
-- Name: COLUMN sezon_tarifesi.bitis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sezon_tarifesi.bitis IS 'Bitiş tarihi';


--
-- Name: COLUMN sezon_tarifesi.carpan; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sezon_tarifesi.carpan IS 'Fiyat çarpanı (0,5 – 3)';


--
-- Name: COLUMN sezon_tarifesi.talep_carpani; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.sezon_tarifesi.talep_carpani IS 'Talep tahmini çarpanı';


--
-- Name: sezon_tarifesi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sezon_tarifesi_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: sezon_tarifesi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sezon_tarifesi_id_seq OWNED BY public.sezon_tarifesi.id;


--
-- Name: standby; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.standby (
    id integer NOT NULL,
    calisan_id integer NOT NULL,
    tarih date NOT NULL,
    yer character varying(10) NOT NULL,
    baslangic time without time zone DEFAULT '05:00:00'::time without time zone NOT NULL,
    bitis time without time zone DEFAULT '17:00:00'::time without time zone NOT NULL,
    durum character varying(20) DEFAULT 'Bekliyor'::character varying NOT NULL,
    sefer_id integer,
    CONSTRAINT standby_durum_check CHECK (((durum)::text = ANY (ARRAY[('Bekliyor'::character varying)::text, ('Gorevlendirildi'::character varying)::text]))),
    CONSTRAINT standby_yer_check CHECK (((yer)::text = ANY ((ARRAY['Havalimani'::character varying, 'Ev'::character varying])::text[])))
);


--
-- Name: TABLE standby; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.standby IS 'Nöbetçi (yedek) ekip; standby_planla() oluşturur, standby_devreye_al() göreve çağırır';


--
-- Name: COLUMN standby.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.id IS 'Birincil anahtar';


--
-- Name: COLUMN standby.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.calisan_id IS 'Nöbetçi → calisan.id';


--
-- Name: COLUMN standby.tarih; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.tarih IS 'Nöbet günü';


--
-- Name: COLUMN standby.yer; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.yer IS 'Havalimani (hemen hazır) / Ev';


--
-- Name: COLUMN standby.baslangic; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.baslangic IS 'Nöbetin başladığı saat';


--
-- Name: COLUMN standby.bitis; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.bitis IS 'Nöbetin bittiği saat';


--
-- Name: COLUMN standby.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.durum IS 'Bekliyor / Gorevlendirildi';


--
-- Name: COLUMN standby.sefer_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.standby.sefer_id IS 'Göreve çağrıldığı sefer → sefer.id';


--
-- Name: standby_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.standby_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: standby_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.standby_id_seq OWNED BY public.standby.id;


--
-- Name: tablo_aciklamalari; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.tablo_aciklamalari AS
 SELECT tablo,
    sutun,
    tip,
    aciklama
   FROM ( SELECT c.relname AS tablo,
            0 AS sira,
            '(tablo)'::name AS sutun,
            ''::text AS tip,
            COALESCE(obj_description(c.oid, 'pg_class'::name), ''::text) AS aciklama
           FROM pg_class c
          WHERE ((c.relnamespace = ('public'::regnamespace)::oid) AND (c.relkind = 'r'::"char"))
        UNION ALL
         SELECT c.relname,
            a.attnum,
            a.attname,
            format_type(a.atttypid, a.atttypmod) AS format_type,
            COALESCE(col_description(c.oid, (a.attnum)::integer), ''::text) AS "coalesce"
           FROM (pg_class c
             JOIN pg_attribute a ON (((a.attrelid = c.oid) AND (a.attnum > 0) AND (NOT a.attisdropped))))
          WHERE ((c.relnamespace = ('public'::regnamespace)::oid) AND (c.relkind = 'r'::"char"))) x
  ORDER BY tablo, sira;


--
-- Name: VIEW tablo_aciklamalari; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON VIEW public.tablo_aciklamalari IS 'Bütün tablo ve sütun açıklamaları tek listede: select * from tablo_aciklamalari;';


--
-- Name: teknisyen_yetkisi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.teknisyen_yetkisi (
    calisan_id integer NOT NULL,
    model_id integer NOT NULL,
    kategori character varying(2) NOT NULL,
    lisans_no character varying(20) NOT NULL,
    gecerlilik date NOT NULL,
    CONSTRAINT teknisyen_yetkisi_kategori_check CHECK (((kategori)::text = ANY ((ARRAY['B1'::character varying, 'B2'::character varying])::text[])))
);


--
-- Name: TABLE teknisyen_yetkisi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.teknisyen_yetkisi IS 'Teknisyen lisansları: hangi modelde B1 / B2 çalışabilir';


--
-- Name: COLUMN teknisyen_yetkisi.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.teknisyen_yetkisi.calisan_id IS 'Teknisyen → calisan.id';


--
-- Name: COLUMN teknisyen_yetkisi.model_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.teknisyen_yetkisi.model_id IS 'Model → ucak_model.id';


--
-- Name: COLUMN teknisyen_yetkisi.kategori; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.teknisyen_yetkisi.kategori IS 'B1 (mekanik) / B2 (elektrik-aviyonik)';


--
-- Name: COLUMN teknisyen_yetkisi.lisans_no; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.teknisyen_yetkisi.lisans_no IS 'Lisans numarası';


--
-- Name: COLUMN teknisyen_yetkisi.gecerlilik; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.teknisyen_yetkisi.gecerlilik IS 'Lisansın geçerlilik bitişi';


--
-- Name: ucak_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ucak_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ucak_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ucak_id_seq OWNED BY public.ucak.id;


--
-- Name: ucak_marka; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ucak_marka (
    id integer NOT NULL,
    ad character varying(50) NOT NULL
);


--
-- Name: TABLE ucak_marka; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.ucak_marka IS 'Uçak üreticileri (Airbus, Boeing)';


--
-- Name: COLUMN ucak_marka.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_marka.id IS 'Birincil anahtar';


--
-- Name: COLUMN ucak_marka.ad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.ucak_marka.ad IS 'Marka adı; tekil';


--
-- Name: ucak_marka_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ucak_marka_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ucak_marka_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ucak_marka_id_seq OWNED BY public.ucak_marka.id;


--
-- Name: ucak_model_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ucak_model_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ucak_model_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.ucak_model_id_seq OWNED BY public.ucak_model.id;


--
-- Name: vardiya; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.vardiya (
    id integer NOT NULL,
    calisan_id integer NOT NULL,
    tarih date NOT NULL,
    tur character varying(5) NOT NULL,
    gorev_yeri character varying(40) DEFAULT ''::character varying NOT NULL,
    CONSTRAINT vardiya_tur_check CHECK (((tur)::text = ANY ((ARRAY['Sabah'::character varying, 'Aksam'::character varying, 'Gece'::character varying])::text[])))
);


--
-- Name: TABLE vardiya; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.vardiya IS 'Yer personelinin vardiyaları; vardiya_kural tetikleyicisi dinlenme kuralını denetler';


--
-- Name: COLUMN vardiya.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.vardiya.id IS 'Birincil anahtar';


--
-- Name: COLUMN vardiya.calisan_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.vardiya.calisan_id IS 'Vardiyadaki çalışan → calisan.id';


--
-- Name: COLUMN vardiya.tarih; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.vardiya.tarih IS 'Vardiya günü';


--
-- Name: COLUMN vardiya.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.vardiya.tur IS 'Sabah / Aksam / Gece';


--
-- Name: COLUMN vardiya.gorev_yeri; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.vardiya.gorev_yeri IS 'Görev yeri (check-in bankosu, kapı, hangar ...)';


--
-- Name: vardiya_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.vardiya_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: vardiya_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.vardiya_id_seq OWNED BY public.vardiya.id;


--
-- Name: yolcu; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.yolcu (
    id integer NOT NULL,
    tc bytea NOT NULL,
    ad_soyad character varying(100) NOT NULL,
    telefon bytea NOT NULL,
    kara_liste boolean DEFAULT false NOT NULL
);


--
-- Name: TABLE yolcu; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.yolcu IS 'Yolcular. TC ve telefon AES-256 ile şifreli; okumak için: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; select coz(tc), coz(telefon) from yolcu;';


--
-- Name: COLUMN yolcu.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu.id IS 'Birincil anahtar';


--
-- Name: COLUMN yolcu.tc; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu.tc IS 'ŞİFRELİ T.C. kimlik no (bytea). Çözmek: önce set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; sonra coz(tc). Aramak: where tc = tc_sifrele(''12345678901''). Tekil.';


--
-- Name: COLUMN yolcu.ad_soyad; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu.ad_soyad IS 'Ad soyad';


--
-- Name: COLUMN yolcu.telefon; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu.telefon IS 'ŞİFRELİ telefon (bytea). Çözmek: set akem.anahtar = ''AKEM-Jet-2026-kisisel-veri''; select coz(telefon) from yolcu;';


--
-- Name: COLUMN yolcu.kara_liste; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu.kara_liste IS 'Kara listede mi (bilet kesilmez, check-in ve biniş yapılamaz)';


--
-- Name: yolcu_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.yolcu_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: yolcu_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.yolcu_id_seq OWNED BY public.yolcu.id;


--
-- Name: yolcu_talebi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.yolcu_talebi (
    id integer NOT NULL,
    bilet_id integer NOT NULL,
    tur character varying(20) NOT NULL,
    aciklama character varying(200) DEFAULT ''::character varying NOT NULL,
    durum character varying(10) DEFAULT 'Bekliyor'::character varying NOT NULL,
    olusturma timestamp without time zone DEFAULT now() NOT NULL,
    olusturan character varying(40),
    CONSTRAINT yolcu_talebi_durum_check CHECK (((durum)::text = ANY ((ARRAY['Bekliyor'::character varying, 'Karsilandi'::character varying, 'Reddedildi'::character varying])::text[]))),
    CONSTRAINT yolcu_talebi_tur_check CHECK (((tur)::text = ANY ((ARRAY['Tekerlekli sandalye'::character varying, 'Özel yemek'::character varying, 'Refakatsiz çocuk'::character varying, 'Evcil hayvan'::character varying, 'Görme/işitme engelli'::character varying, 'Medikal ekipman'::character varying, 'Diğer'::character varying])::text[])))
);


--
-- Name: TABLE yolcu_talebi; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON TABLE public.yolcu_talebi IS 'Özel yolcu talepleri; kalkışa 24 saatten az kaldığında IOCC alarm verir';


--
-- Name: COLUMN yolcu_talebi.id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.id IS 'Birincil anahtar';


--
-- Name: COLUMN yolcu_talebi.bilet_id; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.bilet_id IS '→ bilet.id';


--
-- Name: COLUMN yolcu_talebi.tur; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.tur IS 'Tekerlekli sandalye / Özel yemek / Refakatsiz çocuk / Evcil hayvan ...';


--
-- Name: COLUMN yolcu_talebi.aciklama; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.aciklama IS 'Ayrıntı';


--
-- Name: COLUMN yolcu_talebi.durum; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.durum IS 'Bekliyor / Karsilandi / Reddedildi';


--
-- Name: COLUMN yolcu_talebi.olusturma; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.olusturma IS 'Talebin girildiği an';


--
-- Name: COLUMN yolcu_talebi.olusturan; Type: COMMENT; Schema: public; Owner: -
--

COMMENT ON COLUMN public.yolcu_talebi.olusturan IS 'Talebi giren kullanıcı';


--
-- Name: yolcu_talebi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.yolcu_talebi_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: yolcu_talebi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.yolcu_talebi_id_seq OWNED BY public.yolcu_talebi.id;


--
-- Name: ariza_kaydi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ariza_kaydi ALTER COLUMN id SET DEFAULT nextval('public.ariza_kaydi_id_seq'::regclass);


--
-- Name: bagaj id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bagaj ALTER COLUMN id SET DEFAULT nextval('public.bagaj_id_seq'::regclass);


--
-- Name: bakim_kaydi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bakim_kaydi ALTER COLUMN id SET DEFAULT nextval('public.bakim_kaydi_id_seq'::regclass);


--
-- Name: bilet id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bilet ALTER COLUMN id SET DEFAULT nextval('public.bilet_id_seq'::regclass);


--
-- Name: calisan id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calisan ALTER COLUMN id SET DEFAULT nextval('public.calisan_id_seq'::regclass);


--
-- Name: departman id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.departman ALTER COLUMN id SET DEFAULT nextval('public.departman_id_seq'::regclass);


--
-- Name: gelir_onay id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gelir_onay ALTER COLUMN id SET DEFAULT nextval('public.gelir_onay_id_seq'::regclass);


--
-- Name: havalimani id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.havalimani ALTER COLUMN id SET DEFAULT nextval('public.havalimani_id_seq'::regclass);


--
-- Name: iocc_olay id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.iocc_olay ALTER COLUMN id SET DEFAULT nextval('public.iocc_olay_id_seq'::regclass);


--
-- Name: izin id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.izin ALTER COLUMN id SET DEFAULT nextval('public.izin_id_seq'::regclass);


--
-- Name: kullanici id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kullanici ALTER COLUMN id SET DEFAULT nextval('public.kullanici_id_seq'::regclass);


--
-- Name: sefer id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer ALTER COLUMN id SET DEFAULT nextval('public.sefer_id_seq'::regclass);


--
-- Name: sefer_programi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi ALTER COLUMN id SET DEFAULT nextval('public.sefer_programi_id_seq'::regclass);


--
-- Name: sezon_tarifesi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sezon_tarifesi ALTER COLUMN id SET DEFAULT nextval('public.sezon_tarifesi_id_seq'::regclass);


--
-- Name: standby id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standby ALTER COLUMN id SET DEFAULT nextval('public.standby_id_seq'::regclass);


--
-- Name: ucak id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak ALTER COLUMN id SET DEFAULT nextval('public.ucak_id_seq'::regclass);


--
-- Name: ucak_marka id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_marka ALTER COLUMN id SET DEFAULT nextval('public.ucak_marka_id_seq'::regclass);


--
-- Name: ucak_model id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_model ALTER COLUMN id SET DEFAULT nextval('public.ucak_model_id_seq'::regclass);


--
-- Name: vardiya id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vardiya ALTER COLUMN id SET DEFAULT nextval('public.vardiya_id_seq'::regclass);


--
-- Name: yolcu id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.yolcu ALTER COLUMN id SET DEFAULT nextval('public.yolcu_id_seq'::regclass);


--
-- Name: yolcu_talebi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.yolcu_talebi ALTER COLUMN id SET DEFAULT nextval('public.yolcu_talebi_id_seq'::regclass);


--
-- Data for Name: ariza_kaydi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ariza_kaydi (id, ucak_id, sefer_id, bildiren_id, bildirim_zamani, bolum, kategori, aciklama, ucusa_engel, durum, kapatan_id, kapanis_zamani, yapilan_islem) FROM stdin;
2	4	\N	19	2026-12-17 13:38:16.324271	Elektrik	B2	Arka galley fırını sigorta attırıyor	f	Acik	\N	\N	\N
3	6	\N	19	2026-12-17 13:38:16.324271	Kabin	B2	Ön tuvalet duman dedektörü test butonu çalışmıyor	t	Acik	\N	\N	\N
4	3	1310	3	2026-12-20 14:41:13.800742	Motor	B1	sağ motora kedi girdi	t	Kapandi	5	2026-12-20 14:45:37.988336	kedi çıkarıldı motor onarıldı uçıuşa hazırs
1	3	\N	19	2026-12-17 13:38:16.324271	Kabin	B1	14C koltuğunun yaslanma mekanizması kilitlenmiyor	f	Kapandi	5	2026-12-20 16:19:08.545943	yapıldı
\.


--
-- Data for Name: bagaj; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.bagaj (id, bilet_id, etiket_no, agirlik, ucret, durum) FROM stdin;
24572	82052	AK124572	15.0	0.00	Alindi
24573	82054	AK124573	15.0	0.00	Alindi
24574	82056	AK124574	15.0	0.00	Alindi
24396	81932	AK124396	15.0	0.00	Alindi
24397	81934	AK124397	15.0	0.00	Alindi
24398	81936	AK124398	15.0	0.00	Alindi
24399	81938	AK124399	15.0	0.00	Alindi
24575	82058	AK124575	15.0	0.00	Alindi
24400	81940	AK124400	15.0	0.00	Alindi
24401	81942	AK124401	15.0	0.00	Alindi
24402	81944	AK124402	15.0	0.00	Alindi
24403	81946	AK124403	15.0	0.00	Alindi
24404	81948	AK124404	15.0	0.00	Alindi
24405	81950	AK124405	15.0	0.00	Alindi
24406	81952	AK124406	15.0	0.00	Alindi
24407	81954	AK124407	15.0	0.00	Alindi
24408	81956	AK124408	15.0	0.00	Alindi
24409	81958	AK124409	15.0	0.00	Alindi
24410	81960	AK124410	15.0	0.00	Alindi
24411	81962	AK124411	15.0	0.00	Alindi
24412	81964	AK124412	15.0	0.00	Alindi
24413	81966	AK124413	15.0	0.00	Alindi
24414	81968	AK124414	15.0	0.00	Alindi
24415	81970	AK124415	15.0	0.00	Alindi
24416	81972	AK124416	15.0	0.00	Alindi
24417	81974	AK124417	15.0	0.00	Alindi
24418	81976	AK124418	15.0	0.00	Alindi
24419	81978	AK124419	15.0	0.00	Alindi
24420	81980	AK124420	15.0	0.00	Alindi
24421	81982	AK124421	15.0	0.00	Alindi
24422	81984	AK124422	15.0	0.00	Alindi
24576	82060	AK124576	15.0	0.00	Alindi
24423	81986	AK124423	15.0	0.00	Alindi
24424	81988	AK124424	15.0	0.00	Alindi
24425	81990	AK124425	15.0	0.00	Alindi
24426	81992	AK124426	15.0	0.00	Alindi
24427	81994	AK124427	15.0	0.00	Alindi
24428	81996	AK124428	15.0	0.00	Alindi
24429	81998	AK124429	15.0	0.00	Alindi
24430	82000	AK124430	15.0	0.00	Alindi
24431	82002	AK124431	15.0	0.00	Alindi
24432	82004	AK124432	15.0	0.00	Alindi
24433	82006	AK124433	15.0	0.00	Alindi
24434	82008	AK124434	15.0	0.00	Alindi
24435	82010	AK124435	15.0	0.00	Alindi
24436	82012	AK124436	15.0	0.00	Alindi
24437	82014	AK124437	15.0	0.00	Alindi
24438	82016	AK124438	15.0	0.00	Alindi
24577	82062	AK124577	15.0	0.00	Alindi
24439	82018	AK124439	15.0	0.00	Alindi
24440	82020	AK124440	15.0	0.00	Alindi
24441	82022	AK124441	15.0	0.00	Alindi
24442	82024	AK124442	15.0	0.00	Alindi
24443	82026	AK124443	15.0	0.00	Alindi
24444	82028	AK124444	15.0	0.00	Alindi
24445	82030	AK124445	15.0	0.00	Alindi
24446	82032	AK124446	15.0	0.00	Alindi
24447	82034	AK124447	15.0	0.00	Alindi
24448	82036	AK124448	15.0	0.00	Alindi
24449	82038	AK124449	15.0	0.00	Alindi
24450	82040	AK124450	15.0	0.00	Alindi
24451	82042	AK124451	15.0	0.00	Alindi
24452	82044	AK124452	15.0	0.00	Alindi
24453	82046	AK124453	15.0	0.00	Alindi
24454	82048	AK124454	15.0	0.00	Alindi
24455	82050	AK124455	15.0	0.00	Alindi
24456	80408	AK124456	15.0	0.00	Alindi
24457	80303	AK124457	15.0	0.00	Alindi
24458	80411	AK124458	15.0	0.00	Alindi
24459	80306	AK124459	15.0	0.00	Alindi
24460	80618	AK124460	15.0	0.00	Alindi
24461	80513	AK124461	15.0	0.00	Alindi
24462	80621	AK124462	15.0	0.00	Alindi
24463	80516	AK124463	15.0	0.00	Alindi
24464	81458	AK124464	15.0	0.00	Alindi
24465	81353	AK124465	15.0	0.00	Alindi
24578	82064	AK124578	15.0	0.00	Alindi
24466	81461	AK124466	15.0	0.00	Alindi
24467	81356	AK124467	15.0	0.00	Alindi
24468	81668	AK124468	15.0	0.00	Alindi
24469	81563	AK124469	15.0	0.00	Alindi
24470	81671	AK124470	15.0	0.00	Alindi
24471	81566	AK124471	15.0	0.00	Alindi
24472	80828	AK124472	15.0	0.00	Alindi
24473	80723	AK124473	15.0	0.00	Alindi
24474	80831	AK124474	15.0	0.00	Alindi
24475	80726	AK124475	15.0	0.00	Alindi
24476	81038	AK124476	15.0	0.00	Alindi
24477	80933	AK124477	15.0	0.00	Alindi
24478	81041	AK124478	15.0	0.00	Alindi
24479	80936	AK124479	15.0	0.00	Alindi
24480	81248	AK124480	15.0	0.00	Alindi
24481	81143	AK124481	15.0	0.00	Alindi
24482	81251	AK124482	15.0	0.00	Alindi
24483	81146	AK124483	15.0	0.00	Alindi
24579	82066	AK124579	15.0	0.00	Alindi
24580	82068	AK124580	15.0	0.00	Alindi
24581	82070	AK124581	15.0	0.00	Alindi
24582	82072	AK124582	15.0	0.00	Alindi
24583	82074	AK124583	15.0	0.00	Alindi
24584	82076	AK124584	15.0	0.00	Alindi
24585	82078	AK124585	15.0	0.00	Alindi
24586	82080	AK124586	15.0	0.00	Alindi
24587	82082	AK124587	15.0	0.00	Alindi
24588	82084	AK124588	15.0	0.00	Alindi
24589	82086	AK124589	15.0	0.00	Alindi
24590	82088	AK124590	15.0	0.00	Alindi
24591	82090	AK124591	15.0	0.00	Alindi
24592	82092	AK124592	15.0	0.00	Alindi
24593	82094	AK124593	15.0	0.00	Alindi
24594	82096	AK124594	15.0	0.00	Alindi
24595	82098	AK124595	15.0	0.00	Alindi
24596	82100	AK124596	15.0	0.00	Alindi
24597	82102	AK124597	15.0	0.00	Alindi
24598	82104	AK124598	15.0	0.00	Alindi
24599	82106	AK124599	15.0	0.00	Alindi
24600	82108	AK124600	15.0	0.00	Alindi
24601	82110	AK124601	15.0	0.00	Alindi
24602	82112	AK124602	15.0	0.00	Alindi
24603	82114	AK124603	15.0	0.00	Alindi
24604	82116	AK124604	15.0	0.00	Alindi
24605	82118	AK124605	15.0	0.00	Alindi
24606	82120	AK124606	15.0	0.00	Alindi
24607	82122	AK124607	15.0	0.00	Alindi
24608	82124	AK124608	15.0	0.00	Alindi
24609	82126	AK124609	15.0	0.00	Alindi
24610	82128	AK124610	15.0	0.00	Alindi
24611	82130	AK124611	15.0	0.00	Alindi
24612	82132	AK124612	15.0	0.00	Alindi
24613	82134	AK124613	15.0	0.00	Alindi
24614	82136	AK124614	15.0	0.00	Alindi
24615	82138	AK124615	15.0	0.00	Alindi
24616	82140	AK124616	15.0	0.00	Alindi
24617	82142	AK124617	15.0	0.00	Alindi
24618	82155	AK124618	12.0	0.00	Alindi
24619	82156	AK124619	15.0	0.00	Alindi
24620	82158	AK124620	15.0	0.00	Alindi
24621	82160	AK124621	15.0	0.00	Alindi
24622	82162	AK124622	15.0	0.00	Alindi
24623	82164	AK124623	15.0	0.00	Alindi
24624	82166	AK124624	15.0	0.00	Alindi
24625	82168	AK124625	15.0	0.00	Alindi
24626	82170	AK124626	15.0	0.00	Alindi
24627	82172	AK124627	15.0	0.00	Alindi
24628	82174	AK124628	15.0	0.00	Alindi
24629	82176	AK124629	15.0	0.00	Alindi
24630	82178	AK124630	15.0	0.00	Alindi
24631	82180	AK124631	15.0	0.00	Alindi
24632	82182	AK124632	15.0	0.00	Alindi
24633	82184	AK124633	15.0	0.00	Alindi
24634	82186	AK124634	15.0	0.00	Alindi
24635	82188	AK124635	15.0	0.00	Alindi
24636	82190	AK124636	15.0	0.00	Alindi
24637	82192	AK124637	15.0	0.00	Alindi
24638	82194	AK124638	15.0	0.00	Alindi
24639	82196	AK124639	15.0	0.00	Alindi
24640	82198	AK124640	15.0	0.00	Alindi
24641	82200	AK124641	15.0	0.00	Alindi
24642	82202	AK124642	15.0	0.00	Alindi
24643	82204	AK124643	15.0	0.00	Alindi
24644	82206	AK124644	15.0	0.00	Alindi
24645	82208	AK124645	15.0	0.00	Alindi
24646	82210	AK124646	15.0	0.00	Alindi
24647	82212	AK124647	15.0	0.00	Alindi
24648	82214	AK124648	15.0	0.00	Alindi
24649	82216	AK124649	15.0	0.00	Alindi
24650	82218	AK124650	15.0	0.00	Alindi
24651	82220	AK124651	15.0	0.00	Alindi
24652	82223	AK124652	15.0	0.00	Alindi
24653	82225	AK124653	15.0	0.00	Alindi
24654	82227	AK124654	15.0	0.00	Alindi
24655	82229	AK124655	15.0	0.00	Alindi
24656	82231	AK124656	15.0	0.00	Alindi
24657	82233	AK124657	15.0	0.00	Alindi
24658	82235	AK124658	15.0	0.00	Alindi
24659	82237	AK124659	15.0	0.00	Alindi
24660	82239	AK124660	15.0	0.00	Alindi
24661	82241	AK124661	15.0	0.00	Alindi
24662	82243	AK124662	15.0	0.00	Alindi
24663	82245	AK124663	15.0	0.00	Alindi
24664	82267	AK124664	15.0	0.00	Alindi
24665	82269	AK124665	15.0	0.00	Alindi
24666	82271	AK124666	15.0	0.00	Alindi
24667	82273	AK124667	15.0	0.00	Alindi
24668	82275	AK124668	15.0	0.00	Alindi
24669	82277	AK124669	15.0	0.00	Alindi
24670	82279	AK124670	15.0	0.00	Alindi
24671	82281	AK124671	15.0	0.00	Alindi
24673	82284	AK124673	15.0	0.00	Alindi
24674	82286	AK124674	15.0	0.00	Alindi
24675	82288	AK124675	15.0	0.00	Alindi
24676	82290	AK124676	15.0	0.00	Alindi
24677	82292	AK124677	15.0	0.00	Alindi
24678	82294	AK124678	15.0	0.00	Alindi
24679	82296	AK124679	15.0	0.00	Alindi
24680	82298	AK124680	15.0	0.00	Alindi
24681	82300	AK124681	15.0	0.00	Alindi
24682	82302	AK124682	15.0	0.00	Alindi
24683	82304	AK124683	15.0	0.00	Alindi
24684	82306	AK124684	15.0	0.00	Alindi
24685	82308	AK124685	15.0	0.00	Alindi
24686	82310	AK124686	15.0	0.00	Alindi
24687	82312	AK124687	15.0	0.00	Alindi
24688	82314	AK124688	15.0	0.00	Alindi
24689	82316	AK124689	15.0	0.00	Alindi
24690	82318	AK124690	15.0	0.00	Alindi
24691	82320	AK124691	15.0	0.00	Alindi
24692	82322	AK124692	15.0	0.00	Alindi
24693	82324	AK124693	15.0	0.00	Alindi
24694	82326	AK124694	15.0	0.00	Alindi
24695	82328	AK124695	15.0	0.00	Alindi
24696	82330	AK124696	15.0	0.00	Alindi
24697	82332	AK124697	15.0	0.00	Alindi
24698	82334	AK124698	15.0	0.00	Alindi
24699	82336	AK124699	15.0	0.00	Alindi
24700	82338	AK124700	15.0	0.00	Alindi
24701	82340	AK124701	15.0	0.00	Alindi
24702	82342	AK124702	15.0	0.00	Alindi
24703	82344	AK124703	15.0	0.00	Alindi
24704	82346	AK124704	15.0	0.00	Alindi
24705	82348	AK124705	15.0	0.00	Alindi
24706	82350	AK124706	15.0	0.00	Alindi
24707	82352	AK124707	15.0	0.00	Alindi
24708	82354	AK124708	15.0	0.00	Alindi
24709	82356	AK124709	15.0	0.00	Alindi
24710	82378	AK124710	15.0	0.00	Alindi
24711	82380	AK124711	15.0	0.00	Alindi
24712	82382	AK124712	15.0	0.00	Alindi
24713	82384	AK124713	15.0	0.00	Alindi
24714	82386	AK124714	15.0	0.00	Alindi
24715	82388	AK124715	15.0	0.00	Alindi
24716	82390	AK124716	15.0	0.00	Alindi
24717	82392	AK124717	15.0	0.00	Alindi
24718	82394	AK124718	15.0	0.00	Alindi
24719	82396	AK124719	15.0	0.00	Alindi
24720	82398	AK124720	15.0	0.00	Alindi
24721	82400	AK124721	15.0	0.00	Alindi
24722	82402	AK124722	15.0	0.00	Alindi
24723	82404	AK124723	15.0	0.00	Alindi
24724	82406	AK124724	15.0	0.00	Alindi
24725	82408	AK124725	15.0	0.00	Alindi
24726	82410	AK124726	15.0	0.00	Alindi
24727	82412	AK124727	15.0	0.00	Alindi
24728	82414	AK124728	15.0	0.00	Alindi
24729	82416	AK124729	15.0	0.00	Alindi
24730	82418	AK124730	15.0	0.00	Alindi
24731	82420	AK124731	15.0	0.00	Alindi
24732	82422	AK124732	15.0	0.00	Alindi
24733	82424	AK124733	15.0	0.00	Alindi
24734	82426	AK124734	15.0	0.00	Alindi
24735	82428	AK124735	15.0	0.00	Alindi
24736	82430	AK124736	15.0	0.00	Alindi
24737	82432	AK124737	15.0	0.00	Alindi
24738	82434	AK124738	15.0	0.00	Alindi
24739	82436	AK124739	15.0	0.00	Alindi
24740	82438	AK124740	15.0	0.00	Alindi
24741	82440	AK124741	15.0	0.00	Alindi
24742	82442	AK124742	15.0	0.00	Alindi
24743	82444	AK124743	15.0	0.00	Alindi
24744	82446	AK124744	15.0	0.00	Alindi
24745	82448	AK124745	15.0	0.00	Alindi
24746	82450	AK124746	15.0	0.00	Alindi
24747	82452	AK124747	15.0	0.00	Alindi
24748	82454	AK124748	15.0	0.00	Alindi
24749	82456	AK124749	15.0	0.00	Alindi
24750	82458	AK124750	15.0	0.00	Alindi
24751	82460	AK124751	15.0	0.00	Alindi
24752	82462	AK124752	15.0	0.00	Alindi
24753	82464	AK124753	15.0	0.00	Alindi
24754	82466	AK124754	15.0	0.00	Alindi
24755	82468	AK124755	15.0	0.00	Alindi
24802	82500	AK124802	30.0	0.00	Alindi
24803	82502	AK124803	32.0	4800.00	Alindi
\.


--
-- Data for Name: bakim_araligi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.bakim_araligi (tur, aralik_saat) FROM stdin;
A-check	750
C-check	7500
\.


--
-- Data for Name: bakim_kaydi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.bakim_kaydi (id, ucak_id, tur, baslangic, bitis, teknisyen_id, aciklama, kategori, kapatan_id) FROM stdin;
2	1	Periyodik	2026-10-29	2026-10-31	26	A-check	B1	\N
3	3	Ariza	2026-11-19	2026-11-20	25	Kabin basınçlandırma valfi değişimi	B1	\N
4	6	Periyodik	2026-11-24	2026-11-25	26	A-check	B1	\N
5	2	Periyodik	2026-09-24	2026-09-26	26	A-check	B1	\N
1	5	Ariza	2026-12-08	2026-12-13	25	Sol motor yağ basıncı uyarısı	B1	\N
7	2	Periyodik	2026-12-13	2026-12-15	25	kokpit misafir pilot koltuğu arızalı	B1	\N
\.


--
-- Data for Name: bilet; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.bilet (id, pnr, sefer_id, yolcu_id, sinif, paket, fiyat, bagaj_hakki, koltuk_no, kabin_bagaji, durum, iade_tutari, check_in_yapildi, bindi, satis_zamani, iptal_zamani, satin_alan) FROM stdin;
82053	AKEM82053	1447	6226	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82055	AKEM82055	1442	6228	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82057	AKEM82057	3388	6230	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82059	AKEM82059	3387	6232	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82061	AKEM82061	1454	6234	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82063	AKEM82063	1452	6236	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82065	AKEM82065	1466	6238	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82067	AKEM82067	1461	6240	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82069	AKEM82069	1449	6242	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82071	AKEM82071	1443	6244	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82073	AKEM82073	1457	6246	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82075	AKEM82075	1453	6248	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82077	AKEM82077	1458	6250	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82079	AKEM82079	1455	6252	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82081	AKEM82081	1469	6254	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82083	AKEM82083	1467	6256	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82085	AKEM82085	1446	6258	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82087	AKEM82087	1441	6260	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82089	AKEM82089	1450	6262	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82091	AKEM82091	1444	6264	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82093	AKEM82093	1463	6266	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82095	AKEM82095	1459	6268	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82097	AKEM82097	1468	6270	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82099	AKEM82099	1465	6272	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82101	AKEM82101	1451	6274	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82103	AKEM82103	1445	6276	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82105	AKEM82105	1464	6278	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82107	AKEM82107	1460	6280	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82109	AKEM82109	1456	6282	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82111	AKEM82111	1448	6284	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82113	AKEM82113	1470	6286	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82115	AKEM82115	1462	6288	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82117	AKEM82117	3379	6290	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82119	AKEM82119	3378	6292	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82121	AKEM82121	3375	6294	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82123	AKEM82123	3374	6296	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
80092	AKEM80092	3307	134	Ekonomi	Basic	1250.00	0	5E	8 kg	Aktif	0.00	t	t	2026-12-08 09:00:00	\N	\N
80095	AKEM80095	3323	683	Ekonomi	Basic	1250.00	0	8B	8 kg	Aktif	0.00	t	t	2026-12-09 09:00:00	\N	\N
82125	AKEM82125	3385	6298	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82127	AKEM82127	3384	6300	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82129	AKEM82129	3386	6302	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82131	AKEM82131	3383	6304	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82133	AKEM82133	3382	6306	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82135	AKEM82135	3381	6308	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82137	AKEM82137	3380	6310	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82139	AKEM82139	3377	6312	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82141	AKEM82141	3376	6314	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82143	AKEM82143	3373	6316	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82086	AKEM82086	1441	6259	Ekonomi	Eco	1700.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82054	AKEM82054	1442	6227	Ekonomi	Eco	1450.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82070	AKEM82070	1443	6243	Ekonomi	Eco	1300.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82090	AKEM82090	1444	6263	Ekonomi	Eco	1750.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82102	AKEM82102	1445	6275	Ekonomi	Eco	1600.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82084	AKEM82084	1446	6257	Ekonomi	Eco	1700.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82052	AKEM82052	1447	6225	Ekonomi	Eco	1450.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82110	AKEM82110	1448	6283	Ekonomi	Eco	3900.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82068	AKEM82068	1449	6241	Ekonomi	Eco	1300.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82088	AKEM82088	1450	6261	Ekonomi	Eco	1750.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82100	AKEM82100	1451	6273	Ekonomi	Eco	1600.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82062	AKEM82062	1452	6235	Ekonomi	Eco	1450.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82074	AKEM82074	1453	6247	Ekonomi	Eco	1300.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82060	AKEM82060	1454	6233	Ekonomi	Eco	1450.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82078	AKEM82078	1455	6251	Ekonomi	Eco	1250.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82108	AKEM82108	1456	6281	Ekonomi	Eco	3900.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82072	AKEM82072	1457	6245	Ekonomi	Eco	1300.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82076	AKEM82076	1458	6249	Ekonomi	Eco	1250.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82094	AKEM82094	1459	6267	Ekonomi	Eco	1800.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82106	AKEM82106	1460	6279	Ekonomi	Eco	1650.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82066	AKEM82066	1461	6239	Ekonomi	Eco	1550.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82114	AKEM82114	1462	6287	Ekonomi	Eco	4200.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82092	AKEM82092	1463	6265	Ekonomi	Eco	1800.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82104	AKEM82104	1464	6277	Ekonomi	Eco	1650.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82098	AKEM82098	1465	6271	Ekonomi	Eco	1750.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82064	AKEM82064	1466	6237	Ekonomi	Eco	1550.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82082	AKEM82082	1467	6255	Ekonomi	Eco	1400.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82096	AKEM82096	1468	6269	Ekonomi	Eco	1750.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82080	AKEM82080	1469	6253	Ekonomi	Eco	1400.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82112	AKEM82112	1470	6285	Ekonomi	Eco	4200.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82142	AKEM82142	3373	6315	Ekonomi	Eco	4200.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82122	AKEM82122	3374	6295	Ekonomi	Eco	1600.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82120	AKEM82120	3375	6293	Ekonomi	Eco	1600.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82140	AKEM82140	3376	6313	Ekonomi	Eco	4200.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82138	AKEM82138	3377	6311	Ekonomi	Eco	3900.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82118	AKEM82118	3378	6291	Ekonomi	Eco	1650.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82116	AKEM82116	3379	6289	Ekonomi	Eco	1650.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82136	AKEM82136	3380	6309	Ekonomi	Eco	3900.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82134	AKEM82134	3381	6307	Ekonomi	Eco	4900.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82132	AKEM82132	3382	6305	Ekonomi	Eco	4900.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82130	AKEM82130	3383	6303	Ekonomi	Eco	1550.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82126	AKEM82126	3384	6299	Ekonomi	Eco	1500.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82124	AKEM82124	3385	6297	Ekonomi	Eco	1500.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82128	AKEM82128	3386	6301	Ekonomi	Eco	1550.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82058	AKEM82058	3387	6231	Ekonomi	Eco	1250.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82056	AKEM82056	3388	6229	Ekonomi	Eco	1250.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-18 14:31:47.355483	\N	\N
82144	AKEM82144	1451	6317	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82145	AKEM82145	3377	6317	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82146	AKEM82146	1451	6318	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82147	AKEM82147	3377	6318	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82148	AKEM82148	1451	6319	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82149	AKEM82149	3377	6319	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
80197	AKEM80197	3308	526	Ekonomi	Basic	1250.00	0	10B	8 kg	Aktif	0.00	t	t	2026-12-08 11:00:00	\N	\N
82150	AKEM82150	1451	6320	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82151	AKEM82151	3377	6320	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82152	AKEM82152	1451	6321	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
82153	AKEM82153	3377	6321	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:31:47.355483	\N	\N
80200	AKEM80200	3324	396	Ekonomi	Basic	1250.00	0	3E	8 kg	Aktif	0.00	t	t	2026-12-09 11:00:00	\N	\N
82500	AKEM82500	1370	1	Business	Business	1650.00	30	1A	8 kg	Aktif	0.00	t	t	2026-12-20 16:02:44.134938	\N	\N
82501	AKEM82501	1380	6634	Business	Business	10500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-20 20:14:45.54748	\N	musteri
82503	AKEM82503	3342	6636	Ekonomi	Basic	1600.00	0	\N	8 kg	Aktif	0.00	f	f	2026-12-21 16:40:47.690301	\N	musteri
82504	AKEM82504	3370	6637	Ekonomi	Basic	1550.00	0	\N	8 kg	Aktif	0.00	f	f	2026-12-22 15:23:05.646851	\N	musteri
82154	AKEM82154	3330	6322	Ekonomi	Basic	1650.00	0	7C	8 kg	Aktif	0.00	t	f	2026-12-20 14:33:23.953874	\N	\N
82502	AKEM82502	1380	6635	Ekonomi	Basic	4200.00	0	3F	8 kg	Aktif	0.00	t	t	2026-12-20 20:21:28.082418	\N	\N
80302	AKEM80302	3298	1	Business	Business	4000.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 07:45:00	\N	\N
80305	AKEM80305	3314	162	Business	Business	4000.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 07:45:00	\N	\N
82155	AKEM82155	1389	6323	Ekonomi	Flex	1300.00	25	6F	8 kg	Aktif	0.00	t	f	2026-12-20 14:34:01.861208	\N	\N
80407	AKEM80407	3299	5	Business	Business	4000.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 10:10:00	\N	\N
80410	AKEM80410	3315	263	Business	Business	4000.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 10:10:00	\N	\N
82046	AKEM82046	1311	6219	Ekonomi	Eco	4200.00	20	9C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81942	AKEM81942	1312	6115	Ekonomi	Eco	1550.00	20	5A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81996	AKEM81996	1313	6169	Ekonomi	Eco	1800.00	20	9A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82024	AKEM82024	1314	6197	Ekonomi	Eco	1650.00	20	7E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82002	AKEM82002	1315	6175	Ekonomi	Eco	1750.00	20	5A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81940	AKEM81940	1316	6113	Ekonomi	Eco	1550.00	20	3E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81970	AKEM81970	1317	6143	Ekonomi	Eco	1400.00	20	3E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82000	AKEM82000	1318	6173	Ekonomi	Eco	1750.00	20	3E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82157	AKEM82157	1376	6325	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82159	AKEM82159	1372	6327	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82161	AKEM82161	1379	6329	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82163	AKEM82163	1377	6331	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82165	AKEM82165	1357	6333	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82167	AKEM82167	1352	6335	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82169	AKEM82169	3340	6337	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82171	AKEM82171	3339	6339	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82173	AKEM82173	1364	6341	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82175	AKEM82175	1362	6343	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82177	AKEM82177	1359	6345	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82179	AKEM82179	1353	6347	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82181	AKEM82181	1367	6349	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82183	AKEM82183	1363	6351	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82185	AKEM82185	1368	6353	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82187	AKEM82187	1366	6355	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82189	AKEM82189	1356	6357	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82191	AKEM82191	1351	6359	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82193	AKEM82193	1373	6361	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82195	AKEM82195	1369	6363	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82197	AKEM82197	1378	6365	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82199	AKEM82199	1375	6367	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82201	AKEM82201	1374	6369	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82203	AKEM82203	1370	6371	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82205	AKEM82205	1380	6373	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82207	AKEM82207	1371	6375	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82209	AKEM82209	1360	6377	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82211	AKEM82211	1354	6379	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82213	AKEM82213	1361	6381	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82215	AKEM82215	1355	6383	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82217	AKEM82217	1365	6385	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82219	AKEM82219	1358	6387	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82221	AKEM82221	3331	6389	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82222	AKEM82222	3330	6390	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82224	AKEM82224	3325	6392	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82226	AKEM82226	3337	6394	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82228	AKEM82228	3336	6396	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82230	AKEM82230	3335	6398	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82232	AKEM82232	3334	6400	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82234	AKEM82234	3333	6402	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82236	AKEM82236	3329	6404	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82238	AKEM82238	3328	6406	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82240	AKEM82240	3327	6408	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82242	AKEM82242	3326	6410	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80512	AKEM80512	3294	82	Business	Business	3900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 19:30:00	\N	\N
82244	AKEM82244	3338	6412	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80515	AKEM80515	3310	631	Business	Business	3900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 19:30:00	\N	\N
82246	AKEM82246	3332	6414	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82190	AKEM82190	1351	6358	Ekonomi	Eco	1700.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82166	AKEM82166	1352	6334	Ekonomi	Eco	1450.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82178	AKEM82178	1353	6346	Ekonomi	Eco	1300.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82210	AKEM82210	1354	6378	Ekonomi	Eco	1750.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82214	AKEM82214	1355	6382	Ekonomi	Eco	1600.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82188	AKEM82188	1356	6356	Ekonomi	Eco	1700.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82164	AKEM82164	1357	6332	Ekonomi	Eco	1450.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82218	AKEM82218	1358	6386	Ekonomi	Eco	3900.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82176	AKEM82176	1359	6344	Ekonomi	Eco	1300.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82208	AKEM82208	1360	6376	Ekonomi	Eco	1750.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82212	AKEM82212	1361	6380	Ekonomi	Eco	1600.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82174	AKEM82174	1362	6342	Ekonomi	Eco	1450.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82182	AKEM82182	1363	6350	Ekonomi	Eco	1300.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82172	AKEM82172	1364	6340	Ekonomi	Eco	1450.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82216	AKEM82216	1365	6384	Ekonomi	Eco	3900.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82186	AKEM82186	1366	6354	Ekonomi	Eco	1250.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82180	AKEM82180	1367	6348	Ekonomi	Eco	1300.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82184	AKEM82184	1368	6352	Ekonomi	Eco	1250.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82194	AKEM82194	1369	6362	Ekonomi	Eco	1800.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82202	AKEM82202	1370	6370	Ekonomi	Eco	1650.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82206	AKEM82206	1371	6374	Ekonomi	Eco	4200.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82158	AKEM82158	1372	6326	Ekonomi	Eco	1550.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82192	AKEM82192	1373	6360	Ekonomi	Eco	1800.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82200	AKEM82200	1374	6368	Ekonomi	Eco	1650.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82198	AKEM82198	1375	6366	Ekonomi	Eco	1750.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82156	AKEM82156	1376	6324	Ekonomi	Eco	1550.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82162	AKEM82162	1377	6330	Ekonomi	Eco	1400.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82196	AKEM82196	1378	6364	Ekonomi	Eco	1750.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82160	AKEM82160	1379	6328	Ekonomi	Eco	1400.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82204	AKEM82204	1380	6372	Ekonomi	Eco	4200.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82223	AKEM82223	3325	6391	Ekonomi	Eco	4200.00	20	6F	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82241	AKEM82241	3326	6409	Ekonomi	Eco	1600.00	20	4F	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82239	AKEM82239	3327	6407	Ekonomi	Eco	1600.00	20	12D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82237	AKEM82237	3328	6405	Ekonomi	Eco	4200.00	20	10B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82235	AKEM82235	3329	6403	Ekonomi	Eco	3900.00	20	8F	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82220	AKEM82220	3331	6388	Ekonomi	Eco	1650.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82245	AKEM82245	3332	6413	Ekonomi	Eco	3900.00	20	8D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82233	AKEM82233	3333	6401	Ekonomi	Eco	4900.00	20	6D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82231	AKEM82231	3334	6399	Ekonomi	Eco	4900.00	20	4B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82229	AKEM82229	3335	6397	Ekonomi	Eco	1550.00	20	12F	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82227	AKEM82227	3336	6395	Ekonomi	Eco	1500.00	20	10D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82225	AKEM82225	3337	6393	Ekonomi	Eco	1500.00	20	8B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82243	AKEM82243	3338	6411	Ekonomi	Eco	1550.00	20	6B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82170	AKEM82170	3339	6338	Ekonomi	Eco	1250.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82168	AKEM82168	3340	6336	Ekonomi	Eco	1250.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82247	AKEM82247	1361	6415	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82248	AKEM82248	3329	6415	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82249	AKEM82249	1361	6416	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82250	AKEM82250	3329	6416	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82251	AKEM82251	1361	6417	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82252	AKEM82252	3329	6417	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82253	AKEM82253	1361	6418	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82254	AKEM82254	3329	6418	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82255	AKEM82255	1361	6419	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82256	AKEM82256	3329	6419	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82257	AKEM82257	1368	6420	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82258	AKEM82258	1371	6420	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82259	AKEM82259	1368	6421	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82260	AKEM82260	1371	6421	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82261	AKEM82261	1368	6422	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82262	AKEM82262	1371	6422	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82263	AKEM82263	1364	6423	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82264	AKEM82264	1371	6423	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82265	AKEM82265	1364	6424	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82266	AKEM82266	1371	6424	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82268	AKEM82268	1382	6426	Ekonomi	Eco	2210.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82270	AKEM82270	1387	6428	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82272	AKEM82272	3356	6430	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82274	AKEM82274	3355	6432	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82276	AKEM82276	1394	6434	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82278	AKEM82278	1392	6436	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82280	AKEM82280	1406	6438	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82282	AKEM82282	1402	6440	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82283	AKEM82283	1389	6441	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82285	AKEM82285	1383	6443	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82287	AKEM82287	1397	6445	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82289	AKEM82289	1393	6447	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82291	AKEM82291	1398	6449	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82293	AKEM82293	1396	6451	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82295	AKEM82295	1409	6453	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82297	AKEM82297	1407	6455	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82299	AKEM82299	1386	6457	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80617	AKEM80617	3295	474	Business	Business	3900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 21:50:00	\N	\N
82301	AKEM82301	1381	6459	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80620	AKEM80620	3311	53	Business	Business	3900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 21:50:00	\N	\N
82303	AKEM82303	1390	6461	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82305	AKEM82305	1384	6463	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82307	AKEM82307	1403	6465	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82309	AKEM82309	1399	6467	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82311	AKEM82311	1408	6469	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82313	AKEM82313	1405	6471	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82315	AKEM82315	1391	6473	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82317	AKEM82317	1385	6475	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82319	AKEM82319	1404	6477	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82321	AKEM82321	1400	6479	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82323	AKEM82323	1395	6481	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82325	AKEM82325	1388	6483	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82327	AKEM82327	1410	6485	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82329	AKEM82329	1401	6487	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82331	AKEM82331	3347	6489	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82333	AKEM82333	3346	6491	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82335	AKEM82335	3343	6493	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82337	AKEM82337	3342	6495	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82339	AKEM82339	3353	6497	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82341	AKEM82341	3352	6499	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82343	AKEM82343	3354	6501	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82345	AKEM82345	3351	6503	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82347	AKEM82347	3350	6505	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82349	AKEM82349	3349	6507	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82351	AKEM82351	3344	6509	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82353	AKEM82353	3341	6511	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82355	AKEM82355	3348	6513	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82357	AKEM82357	3345	6515	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82300	AKEM82300	1381	6458	Ekonomi	Eco	1700.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82267	AKEM82267	1382	6425	Ekonomi	Eco	2210.00	20	10B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82284	AKEM82284	1383	6442	Ekonomi	Eco	1300.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82304	AKEM82304	1384	6462	Ekonomi	Eco	1750.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82316	AKEM82316	1385	6474	Ekonomi	Eco	1600.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82298	AKEM82298	1386	6456	Ekonomi	Eco	1700.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82269	AKEM82269	1387	6427	Ekonomi	Eco	1450.00	20	12D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82324	AKEM82324	1388	6482	Ekonomi	Eco	3900.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82302	AKEM82302	1390	6460	Ekonomi	Eco	1750.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82314	AKEM82314	1391	6472	Ekonomi	Eco	1600.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82277	AKEM82277	1392	6435	Ekonomi	Eco	1450.00	20	10F	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82288	AKEM82288	1393	6446	Ekonomi	Eco	1300.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82275	AKEM82275	1394	6433	Ekonomi	Eco	1450.00	20	8D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82322	AKEM82322	1395	6480	Ekonomi	Eco	3900.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82292	AKEM82292	1396	6450	Ekonomi	Eco	1250.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82286	AKEM82286	1397	6444	Ekonomi	Eco	1300.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82290	AKEM82290	1398	6448	Ekonomi	Eco	1250.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82308	AKEM82308	1399	6466	Ekonomi	Eco	1800.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82320	AKEM82320	1400	6478	Ekonomi	Eco	1650.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82328	AKEM82328	1401	6486	Ekonomi	Eco	4200.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82281	AKEM82281	1402	6439	Ekonomi	Eco	1550.00	20	4D	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82306	AKEM82306	1403	6464	Ekonomi	Eco	1800.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82318	AKEM82318	1404	6476	Ekonomi	Eco	1650.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82312	AKEM82312	1405	6470	Ekonomi	Eco	1750.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82279	AKEM82279	1406	6437	Ekonomi	Eco	1550.00	20	12B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82296	AKEM82296	1407	6454	Ekonomi	Eco	1400.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82310	AKEM82310	1408	6468	Ekonomi	Eco	1750.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82294	AKEM82294	1409	6452	Ekonomi	Eco	1400.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82326	AKEM82326	1410	6484	Ekonomi	Eco	4200.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82352	AKEM82352	3341	6510	Ekonomi	Eco	4200.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82336	AKEM82336	3342	6494	Ekonomi	Eco	1600.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82334	AKEM82334	3343	6492	Ekonomi	Eco	1600.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82350	AKEM82350	3344	6508	Ekonomi	Eco	4200.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82356	AKEM82356	3345	6514	Ekonomi	Eco	3900.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82332	AKEM82332	3346	6490	Ekonomi	Eco	1650.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82330	AKEM82330	3347	6488	Ekonomi	Eco	1650.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82354	AKEM82354	3348	6512	Ekonomi	Eco	3900.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82348	AKEM82348	3349	6506	Ekonomi	Eco	4900.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82346	AKEM82346	3350	6504	Ekonomi	Eco	4900.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82344	AKEM82344	3351	6502	Ekonomi	Eco	1550.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82340	AKEM82340	3352	6498	Ekonomi	Eco	1500.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82338	AKEM82338	3353	6496	Ekonomi	Eco	1500.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82342	AKEM82342	3354	6500	Ekonomi	Eco	1550.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82273	AKEM82273	3355	6431	Ekonomi	Eco	1250.00	20	6B	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82271	AKEM82271	3356	6429	Ekonomi	Eco	1250.00	20	4F	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82358	AKEM82358	1391	6516	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82359	AKEM82359	3345	6516	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82360	AKEM82360	1391	6517	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80722	AKEM80722	3301	110	Business	Business	11500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 08:30:00	\N	\N
82361	AKEM82361	3345	6517	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82362	AKEM82362	1391	6518	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80725	AKEM80725	3317	368	Business	Business	11500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 08:30:00	\N	\N
82363	AKEM82363	3345	6518	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82364	AKEM82364	1391	6519	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82365	AKEM82365	3345	6519	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82366	AKEM82366	1391	6520	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82367	AKEM82367	3345	6520	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82368	AKEM82368	1398	6521	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82369	AKEM82369	1401	6521	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82370	AKEM82370	1398	6522	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82371	AKEM82371	1401	6522	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82372	AKEM82372	1398	6523	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82373	AKEM82373	1401	6523	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82374	AKEM82374	1394	6524	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82375	AKEM82375	1401	6524	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82376	AKEM82376	1394	6525	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82377	AKEM82377	1401	6525	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82379	AKEM82379	3371	6527	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82381	AKEM82381	1424	6529	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82383	AKEM82383	1422	6531	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82385	AKEM82385	1436	6533	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82387	AKEM82387	1431	6535	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82389	AKEM82389	1419	6537	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82391	AKEM82391	1413	6539	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82393	AKEM82393	1427	6541	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82395	AKEM82395	1423	6543	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82397	AKEM82397	1428	6545	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82399	AKEM82399	1425	6547	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82401	AKEM82401	1439	6549	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82403	AKEM82403	1437	6551	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82405	AKEM82405	1416	6553	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82407	AKEM82407	1411	6555	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82409	AKEM82409	1420	6557	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82411	AKEM82411	1414	6559	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82413	AKEM82413	1433	6561	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82415	AKEM82415	1430	6563	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82417	AKEM82417	1438	6565	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82419	AKEM82419	1435	6567	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82421	AKEM82421	1421	6569	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82423	AKEM82423	1415	6571	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82425	AKEM82425	1434	6573	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82427	AKEM82427	1429	6575	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82429	AKEM82429	1426	6577	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82431	AKEM82431	1418	6579	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82433	AKEM82433	1440	6581	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82435	AKEM82435	1432	6583	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82437	AKEM82437	3363	6585	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82439	AKEM82439	3362	6587	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82441	AKEM82441	3359	6589	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82443	AKEM82443	3358	6591	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82445	AKEM82445	3369	6593	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82447	AKEM82447	3368	6595	Ekonomi	Eco	1500.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82449	AKEM82449	3370	6597	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82451	AKEM82451	3367	6599	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82453	AKEM82453	3366	6601	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82455	AKEM82455	3365	6603	Ekonomi	Eco	4900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82457	AKEM82457	3360	6605	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82459	AKEM82459	3357	6607	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82461	AKEM82461	1412	6609	Ekonomi	Eco	2210.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82463	AKEM82463	1417	6611	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80827	AKEM80827	3302	211	Business	Business	11500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 14:30:00	\N	\N
82465	AKEM82465	3372	6613	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80830	AKEM80830	3318	81	Business	Business	11500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 14:30:00	\N	\N
82467	AKEM82467	3364	6615	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82469	AKEM82469	3361	6617	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82406	AKEM82406	1411	6554	Ekonomi	Eco	1700.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82460	AKEM82460	1412	6608	Ekonomi	Eco	2210.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82390	AKEM82390	1413	6538	Ekonomi	Eco	1300.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82410	AKEM82410	1414	6558	Ekonomi	Eco	1750.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82422	AKEM82422	1415	6570	Ekonomi	Eco	1600.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82404	AKEM82404	1416	6552	Ekonomi	Eco	1700.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82462	AKEM82462	1417	6610	Ekonomi	Eco	1450.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82430	AKEM82430	1418	6578	Ekonomi	Eco	3900.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82388	AKEM82388	1419	6536	Ekonomi	Eco	1300.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82408	AKEM82408	1420	6556	Ekonomi	Eco	1750.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82420	AKEM82420	1421	6568	Ekonomi	Eco	1600.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82382	AKEM82382	1422	6530	Ekonomi	Eco	1450.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82394	AKEM82394	1423	6542	Ekonomi	Eco	1300.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82380	AKEM82380	1424	6528	Ekonomi	Eco	1450.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82398	AKEM82398	1425	6546	Ekonomi	Eco	1250.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82428	AKEM82428	1426	6576	Ekonomi	Eco	3900.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82392	AKEM82392	1427	6540	Ekonomi	Eco	1300.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82396	AKEM82396	1428	6544	Ekonomi	Eco	1250.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82426	AKEM82426	1429	6574	Ekonomi	Eco	1650.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82414	AKEM82414	1430	6562	Ekonomi	Eco	1800.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82386	AKEM82386	1431	6534	Ekonomi	Eco	1550.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82434	AKEM82434	1432	6582	Ekonomi	Eco	4200.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82412	AKEM82412	1433	6560	Ekonomi	Eco	1800.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82424	AKEM82424	1434	6572	Ekonomi	Eco	1650.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82418	AKEM82418	1435	6566	Ekonomi	Eco	1750.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82384	AKEM82384	1436	6532	Ekonomi	Eco	1550.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82402	AKEM82402	1437	6550	Ekonomi	Eco	1400.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82416	AKEM82416	1438	6564	Ekonomi	Eco	1750.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82400	AKEM82400	1439	6548	Ekonomi	Eco	1400.00	20	3C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82432	AKEM82432	1440	6580	Ekonomi	Eco	4200.00	20	5E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82458	AKEM82458	3357	6606	Ekonomi	Eco	4200.00	20	11A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82442	AKEM82442	3358	6590	Ekonomi	Eco	1600.00	20	5C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82440	AKEM82440	3359	6588	Ekonomi	Eco	1600.00	20	3A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82456	AKEM82456	3360	6604	Ekonomi	Eco	4200.00	20	9E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82468	AKEM82468	3361	6616	Ekonomi	Eco	3900.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82438	AKEM82438	3362	6586	Ekonomi	Eco	1650.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82436	AKEM82436	3363	6584	Ekonomi	Eco	1650.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82466	AKEM82466	3364	6614	Ekonomi	Eco	3900.00	20	9C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82454	AKEM82454	3365	6602	Ekonomi	Eco	4900.00	20	7C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82452	AKEM82452	3366	6600	Ekonomi	Eco	4900.00	20	5A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82450	AKEM82450	3367	6598	Ekonomi	Eco	1550.00	20	3E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82446	AKEM82446	3368	6594	Ekonomi	Eco	1500.00	20	9A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82444	AKEM82444	3369	6592	Ekonomi	Eco	1500.00	20	7E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82448	AKEM82448	3370	6596	Ekonomi	Eco	1550.00	20	11C	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82378	AKEM82378	3371	6526	Ekonomi	Eco	1250.00	20	11E	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82464	AKEM82464	3372	6612	Ekonomi	Eco	1250.00	20	7A	8 kg	Aktif	0.00	t	f	2026-12-20 15:32:19.938722	\N	\N
82470	AKEM82470	1421	6618	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82471	AKEM82471	3361	6618	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82472	AKEM82472	1421	6619	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82473	AKEM82473	3361	6619	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82474	AKEM82474	1421	6620	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82475	AKEM82475	3361	6620	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82476	AKEM82476	1421	6621	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82477	AKEM82477	3361	6621	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82478	AKEM82478	1421	6622	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82479	AKEM82479	3361	6622	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82480	AKEM82480	1428	6623	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82481	AKEM82481	1432	6623	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82482	AKEM82482	1428	6624	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82483	AKEM82483	1432	6624	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82484	AKEM82484	1428	6625	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82485	AKEM82485	1432	6625	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82486	AKEM82486	1424	6626	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82487	AKEM82487	1432	6626	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82488	AKEM82488	1424	6627	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82489	AKEM82489	1432	6627	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82490	AKEM82490	1458	6628	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82491	AKEM82491	1462	6628	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82492	AKEM82492	1458	6629	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82493	AKEM82493	1462	6629	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82494	AKEM82494	1458	6630	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82495	AKEM82495	1462	6630	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82496	AKEM82496	1454	6631	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82497	AKEM82497	1462	6631	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82498	AKEM82498	1454	6632	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
82499	AKEM82499	1462	6632	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-20 15:32:19.938722	\N	\N
80932	AKEM80932	3297	579	Business	Business	9500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 14:00:00	\N	\N
80935	AKEM80935	3313	158	Business	Business	9500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 14:00:00	\N	\N
81037	AKEM81037	3300	106	Business	Business	9500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 18:30:00	\N	\N
81040	AKEM81040	3316	267	Business	Business	9500.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 18:30:00	\N	\N
81142	AKEM81142	3293	369	Business	Business	9900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 09:00:00	\N	\N
81145	AKEM81145	3309	239	Business	Business	9900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 09:00:00	\N	\N
81247	AKEM81247	3296	187	Business	Business	9900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 14:00:00	\N	\N
81250	AKEM81250	3312	57	Business	Business	9900.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 14:00:00	\N	\N
81352	AKEM81352	3304	316	Business	Business	3700.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 08:45:00	\N	\N
81355	AKEM81355	3320	186	Business	Business	3700.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 08:45:00	\N	\N
81457	AKEM81457	3305	29	Business	Business	3700.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 10:50:00	\N	\N
81460	AKEM81460	3321	578	Business	Business	3700.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 10:50:00	\N	\N
81562	AKEM81562	3303	215	Business	Business	3800.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 14:15:00	\N	\N
81565	AKEM81565	3319	473	Business	Business	3800.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 14:15:00	\N	\N
81667	AKEM81667	3306	421	Business	Business	3800.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-08 16:20:00	\N	\N
81670	AKEM81670	3322	291	Business	Business	3800.00	30	\N	8 kg	Aktif	0.00	f	f	2026-12-09 16:20:00	\N	\N
81740	AKEM81740	3297	6009	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81741	AKEM81741	1301	6009	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81742	AKEM81742	3297	6010	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81743	AKEM81743	1301	6010	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81744	AKEM81744	3297	6011	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81745	AKEM81745	1301	6011	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81746	AKEM81746	3297	6012	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81747	AKEM81747	1301	6012	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81748	AKEM81748	3297	6013	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81749	AKEM81749	1301	6013	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81788	AKEM81788	3313	6033	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81789	AKEM81789	1331	6033	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81790	AKEM81790	3313	6034	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81791	AKEM81791	1331	6034	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81792	AKEM81792	3313	6035	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81793	AKEM81793	1331	6035	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81794	AKEM81794	3313	6036	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81795	AKEM81795	1331	6036	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81796	AKEM81796	3313	6037	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
81797	AKEM81797	1331	6037	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 13:38:16.324271	\N	\N
80198	AKEM80198	3308	527	Ekonomi	Flex	1250.00	25	\N	8 kg	Aktif	0.00	f	f	2026-12-08 11:00:00	\N	\N
81143	AKEM81143	3293	79	Ekonomi	Flex	4200.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 09:00:00	\N	\N
80513	AKEM80513	3294	83	Ekonomi	Flex	1600.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 19:30:00	\N	\N
80618	AKEM80618	3295	184	Ekonomi	Flex	1600.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 21:50:00	\N	\N
81248	AKEM81248	3296	188	Ekonomi	Flex	4200.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 14:00:00	\N	\N
80093	AKEM80093	3307	135	Ekonomi	Flex	1250.00	25	\N	8 kg	Aktif	0.00	f	f	2026-12-08 09:00:00	\N	\N
80933	AKEM80933	3297	289	Ekonomi	Flex	3900.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 14:00:00	\N	\N
80303	AKEM80303	3298	2	Ekonomi	Flex	1650.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 07:45:00	\N	\N
80408	AKEM80408	3299	394	Ekonomi	Flex	1650.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 10:10:00	\N	\N
81038	AKEM81038	3300	107	Ekonomi	Flex	3900.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 18:30:00	\N	\N
80723	AKEM80723	3301	499	Ekonomi	Flex	4900.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 08:30:00	\N	\N
80828	AKEM80828	3302	212	Ekonomi	Flex	4900.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 14:30:00	\N	\N
81563	AKEM81563	3303	604	Ekonomi	Flex	1550.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 14:15:00	\N	\N
81353	AKEM81353	3304	317	Ekonomi	Flex	1500.00	25	6F	8 kg	Aktif	0.00	t	t	2026-12-08 08:45:00	\N	\N
81458	AKEM81458	3305	30	Ekonomi	Flex	1500.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 10:50:00	\N	\N
80201	AKEM80201	3324	106	Ekonomi	Flex	1250.00	25	\N	8 kg	Aktif	0.00	f	f	2026-12-09 11:00:00	\N	\N
81668	AKEM81668	3306	422	Ekonomi	Flex	1550.00	25	11C	8 kg	Aktif	0.00	t	t	2026-12-08 16:20:00	\N	\N
81146	AKEM81146	3309	240	Ekonomi	Flex	4200.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 09:00:00	\N	\N
80516	AKEM80516	3310	341	Ekonomi	Flex	1600.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 19:30:00	\N	\N
80621	AKEM80621	3311	54	Ekonomi	Flex	1600.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 21:50:00	\N	\N
80096	AKEM80096	3323	5	Ekonomi	Flex	1250.00	25	\N	8 kg	Aktif	0.00	f	f	2026-12-09 09:00:00	\N	\N
81251	AKEM81251	3312	58	Ekonomi	Flex	4200.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 14:00:00	\N	\N
80936	AKEM80936	3313	159	Ekonomi	Flex	3900.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 14:00:00	\N	\N
80306	AKEM80306	3314	163	Ekonomi	Flex	1650.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 07:45:00	\N	\N
80411	AKEM80411	3315	264	Ekonomi	Flex	1650.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 10:10:00	\N	\N
81041	AKEM81041	3316	656	Ekonomi	Flex	3900.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 18:30:00	\N	\N
80726	AKEM80726	3317	369	Ekonomi	Flex	4900.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 08:30:00	\N	\N
80831	AKEM80831	3318	82	Ekonomi	Flex	4900.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 14:30:00	\N	\N
81566	AKEM81566	3319	474	Ekonomi	Flex	1550.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 14:15:00	\N	\N
81356	AKEM81356	3320	187	Ekonomi	Flex	1500.00	25	9C	8 kg	Aktif	0.00	t	t	2026-12-09 08:45:00	\N	\N
81461	AKEM81461	3321	579	Ekonomi	Flex	1500.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 10:50:00	\N	\N
81671	AKEM81671	3322	1	Ekonomi	Flex	1550.00	25	4F	8 kg	Aktif	0.00	t	t	2026-12-09 16:20:00	\N	\N
81933	AKEM81933	1297	6106	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81935	AKEM81935	1292	6108	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81937	AKEM81937	1304	6110	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81939	AKEM81939	1302	6112	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81941	AKEM81941	1316	6114	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81943	AKEM81943	1312	6116	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81945	AKEM81945	1327	6118	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81947	AKEM81947	1322	6120	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81949	AKEM81949	1334	6122	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81951	AKEM81951	1332	6124	Ekonomi	Eco	1450.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81953	AKEM81953	1346	6126	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81955	AKEM81955	1341	6128	Ekonomi	Eco	1550.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81957	AKEM81957	1299	6130	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81959	AKEM81959	1293	6132	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81961	AKEM81961	1307	6134	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81963	AKEM81963	1303	6136	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81965	AKEM81965	1308	6138	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81967	AKEM81967	1306	6140	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81969	AKEM81969	1319	6142	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81971	AKEM81971	1317	6144	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81973	AKEM81973	1329	6146	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81975	AKEM81975	1323	6148	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81977	AKEM81977	1337	6150	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81979	AKEM81979	1333	6152	Ekonomi	Eco	1300.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81981	AKEM81981	1338	6154	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81983	AKEM81983	1335	6156	Ekonomi	Eco	1250.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81985	AKEM81985	1349	6158	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81987	AKEM81987	1347	6160	Ekonomi	Eco	1400.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81989	AKEM81989	1296	6162	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81991	AKEM81991	1291	6164	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81993	AKEM81993	1300	6166	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81995	AKEM81995	1294	6168	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81997	AKEM81997	1313	6170	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81999	AKEM81999	1310	6172	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82001	AKEM82001	1318	6174	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82003	AKEM82003	1315	6176	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82005	AKEM82005	1326	6178	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82007	AKEM82007	1321	6180	Ekonomi	Eco	1700.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81990	AKEM81990	1291	6163	Ekonomi	Eco	1700.00	20	3A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82009	AKEM82009	1330	6182	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81934	AKEM81934	1292	6107	Ekonomi	Eco	1450.00	20	7E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82011	AKEM82011	1324	6184	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81958	AKEM81958	1293	6131	Ekonomi	Eco	1300.00	20	11E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82013	AKEM82013	1343	6186	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81994	AKEM81994	1294	6167	Ekonomi	Eco	1750.00	20	7E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82015	AKEM82015	1339	6188	Ekonomi	Eco	1800.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82022	AKEM82022	1295	6195	Ekonomi	Eco	1600.00	20	5C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82017	AKEM82017	1348	6190	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81988	AKEM81988	1296	6161	Ekonomi	Eco	1700.00	20	11E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82019	AKEM82019	1345	6192	Ekonomi	Eco	1750.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81932	AKEM81932	1297	6105	Ekonomi	Eco	1450.00	20	5C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82021	AKEM82021	1301	6194	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82038	AKEM82038	1298	6211	Ekonomi	Eco	3900.00	20	11A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82023	AKEM82023	1295	6196	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81956	AKEM81956	1299	6129	Ekonomi	Eco	1300.00	20	9C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82025	AKEM82025	1314	6198	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81992	AKEM81992	1300	6165	Ekonomi	Eco	1750.00	20	5C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82027	AKEM82027	1309	6200	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82020	AKEM82020	1301	6193	Ekonomi	Eco	1600.00	20	3A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82029	AKEM82029	1331	6202	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81938	AKEM81938	1302	6111	Ekonomi	Eco	1450.00	20	11C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82031	AKEM82031	1325	6204	Ekonomi	Eco	1600.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81962	AKEM81962	1303	6135	Ekonomi	Eco	1300.00	20	5C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82033	AKEM82033	1344	6206	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81936	AKEM81936	1304	6109	Ekonomi	Eco	1450.00	20	9A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82035	AKEM82035	1340	6208	Ekonomi	Eco	1650.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82036	AKEM82036	1305	6209	Ekonomi	Eco	3900.00	20	9E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82037	AKEM82037	1305	6210	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81966	AKEM81966	1306	6139	Ekonomi	Eco	1250.00	20	9A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82039	AKEM82039	1298	6212	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81960	AKEM81960	1307	6133	Ekonomi	Eco	1300.00	20	3A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82041	AKEM82041	1336	6214	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81964	AKEM81964	1308	6137	Ekonomi	Eco	1250.00	20	7E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82043	AKEM82043	1328	6216	Ekonomi	Eco	3900.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82026	AKEM82026	1309	6199	Ekonomi	Eco	1650.00	20	9A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82045	AKEM82045	1320	6218	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81998	AKEM81998	1310	6171	Ekonomi	Eco	1800.00	20	11C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82047	AKEM82047	1311	6220	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82049	AKEM82049	1350	6222	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
82051	AKEM82051	1342	6224	Ekonomi	Eco	4200.00	20	\N	8 kg	Aktif	0.00	f	f	2026-12-18 14:27:21.712123	\N	\N
81968	AKEM81968	1319	6141	Ekonomi	Eco	1400.00	20	11C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82044	AKEM82044	1320	6217	Ekonomi	Eco	4200.00	20	7A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82006	AKEM82006	1321	6179	Ekonomi	Eco	1700.00	20	9E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81946	AKEM81946	1322	6119	Ekonomi	Eco	1450.00	20	9E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81974	AKEM81974	1323	6147	Ekonomi	Eco	1300.00	20	7C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82010	AKEM82010	1324	6183	Ekonomi	Eco	1750.00	20	3C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82030	AKEM82030	1325	6203	Ekonomi	Eco	1600.00	20	3E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82004	AKEM82004	1326	6177	Ekonomi	Eco	1700.00	20	7C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81944	AKEM81944	1327	6117	Ekonomi	Eco	1450.00	20	7C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82042	AKEM82042	1328	6215	Ekonomi	Eco	3900.00	20	5E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81972	AKEM81972	1329	6145	Ekonomi	Eco	1300.00	20	5A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82008	AKEM82008	1330	6181	Ekonomi	Eco	1750.00	20	11A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82028	AKEM82028	1331	6201	Ekonomi	Eco	1600.00	20	11C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81950	AKEM81950	1332	6123	Ekonomi	Eco	1450.00	20	3C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81978	AKEM81978	1333	6151	Ekonomi	Eco	1300.00	20	11A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81948	AKEM81948	1334	6121	Ekonomi	Eco	1450.00	20	11A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81982	AKEM81982	1335	6155	Ekonomi	Eco	1250.00	20	5E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82040	AKEM82040	1336	6213	Ekonomi	Eco	3900.00	20	3C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81976	AKEM81976	1337	6149	Ekonomi	Eco	1300.00	20	9E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81980	AKEM81980	1338	6153	Ekonomi	Eco	1250.00	20	3C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82014	AKEM82014	1339	6187	Ekonomi	Eco	1800.00	20	7A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82034	AKEM82034	1340	6207	Ekonomi	Eco	1650.00	20	7C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81954	AKEM81954	1341	6127	Ekonomi	Eco	1550.00	20	7A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82050	AKEM82050	1342	6223	Ekonomi	Eco	4200.00	20	3A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82012	AKEM82012	1343	6185	Ekonomi	Eco	1800.00	20	5E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82032	AKEM82032	1344	6205	Ekonomi	Eco	1650.00	20	5A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82018	AKEM82018	1345	6191	Ekonomi	Eco	1750.00	20	11E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81952	AKEM81952	1346	6125	Ekonomi	Eco	1550.00	20	5E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81986	AKEM81986	1347	6159	Ekonomi	Eco	1400.00	20	9C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82016	AKEM82016	1348	6189	Ekonomi	Eco	1750.00	20	9C	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
81984	AKEM81984	1349	6157	Ekonomi	Eco	1400.00	20	7A	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
82048	AKEM82048	1350	6221	Ekonomi	Eco	4200.00	20	11E	8 kg	Aktif	0.00	t	t	2026-12-18 14:27:21.712123	\N	\N
27368	AKEM27368	1248	1590	Ekonomi	Eco	1562.50	20	\N	8 kg	Aktif	0.00	f	f	2026-12-08 14:50:00	\N	musteri
59917	AKEM59917	1157	1590	Ekonomi	Flex	2080.00	25	\N	8 kg	Aktif	0.00	f	f	2026-11-24 13:50:00	\N	musteri
60925	AKEM60925	1111	1590	Ekonomi	Eco	2125.00	20	\N	8 kg	Aktif	0.00	f	f	2026-11-27 06:30:00	\N	musteri
62089	AKEM62089	1065	1590	Ekonomi	Basic	3900.00	0	14D	8 kg	Aktif	0.00	t	t	2026-11-29 13:00:00	\N	musteri
\.


--
-- Data for Name: calisan; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.calisan (id, ad_soyad, departman_id, unvan, ise_giris_tarihi, durum, us_havalimani_id) FROM stdin;
1	Kemal Aydın	1	Genel Müdür	2020-12-10	Aktif	\N
2	Serkan Yıldız	2	Operasyon Şefi	2021-12-10	Aktif	\N
3	Murat Koç	3	Başpilot	2018-12-10	Aktif	1
4	Derya Aksoy	4	Kabin Şefi	2019-12-10	Aktif	1
5	Hakan Çelik	5	Bakım Şefi	2022-12-10	Aktif	\N
6	Selin Kurt	6	Havalimanı Şefi	2023-10-10	Aktif	\N
7	Burak Öz	7	Satış Şefi	2024-12-10	Aktif	\N
8	Gamze Tunç	9	İK Şefi	2023-06-10	Aktif	\N
9	Ayşe Yılmaz	7	Satış Temsilcisi	2022-12-10	Aktif	\N
10	Mehmet Kaya	6	Check-in Görevlisi	2025-04-10	Aktif	\N
11	Zeynep Demir	6	Check-in Görevlisi	2026-09-10	Aktif	\N
12	Ali Pasif	7	Satış Temsilcisi	2024-12-10	Ayrildi	\N
13	Emre Şahin	2	Sefer Planlama Uzmanı	2025-09-10	Aktif	\N
14	Ahmet Arslan	3	Kaptan Pilot	2020-12-10	Aktif	1
15	Cem Doğan	3	Kaptan Pilot	2021-12-10	Aktif	1
16	Elif Yurt	3	Birinci Subay	2024-12-10	Aktif	1
17	Okan Ateş	3	Birinci Subay	2025-06-10	Aktif	1
18	Nazlı Er	3	Birinci Subay	2026-04-10	Aktif	1
19	Seda Ay	4	Kabin Amiri	2021-12-10	Aktif	1
20	Pınar Gök	4	Kabin Memuru	2023-12-10	Aktif	1
21	Tolga Uz	4	Kabin Memuru	2024-12-10	Aktif	1
22	İrem Bal	4	Kabin Memuru	2025-10-10	Aktif	1
23	Can Eren	4	Kabin Memuru	2026-02-10	Aktif	1
24	Ece Kaya	4	Kabin Memuru	2026-08-10	Aktif	1
25	Yusuf Tan	5	Teknisyen	2023-12-10	Aktif	\N
26	Merve Ok	5	Uçak Bakım Mühendisi	2025-08-10	Aktif	\N
27	Murat Doğan	3	Birinci Subay	2026-04-07	Aktif	1
28	Onur Erdoğan	3	Kaptan Pilot	2025-12-31	Aktif	1
29	Fatma Bozkurt	3	Birinci Subay	2025-09-25	Aktif	1
30	Selin Çelik	3	Kaptan Pilot	2025-06-20	Aktif	1
31	Gamze Kara	3	Birinci Subay	2025-03-15	Aktif	1
32	Mustafa Tekin	3	Kaptan Pilot	2024-12-08	Aktif	1
33	Yusuf Ateş	3	Birinci Subay	2024-09-02	Aktif	1
34	Tolga Aydın	3	Kaptan Pilot	2024-05-28	Aktif	1
35	Elif Şimşek	3	Birinci Subay	2024-02-21	Aktif	1
36	Gizem Uçar	3	Kaptan Pilot	2023-11-16	Aktif	1
37	Melis Kaya	3	Birinci Subay	2023-08-11	Aktif	1
38	Hüseyin Kılıç	3	Kaptan Pilot	2023-05-06	Aktif	1
39	Burak Güneş	3	Birinci Subay	2023-01-29	Aktif	1
40	Deniz Sarı	3	Kaptan Pilot	2022-10-24	Aktif	1
41	Merve Yıldız	3	Birinci Subay	2022-07-19	Aktif	1
42	Pelin Koç	3	Kaptan Pilot	2022-04-13	Aktif	1
43	Sibel Ünal	3	Birinci Subay	2022-01-06	Aktif	1
44	İbrahim Keskin	3	Kaptan Pilot	2021-10-01	Aktif	1
45	Kerem Özdemir	3	Birinci Subay	2021-06-26	Aktif	1
46	Ayşe Polat	3	Kaptan Pilot	2021-03-21	Aktif	1
47	Büşra Kaplan	3	Birinci Subay	2020-12-14	Aktif	1
48	Ceren Demir	3	Kaptan Pilot	2020-09-08	Aktif	1
49	Mehmet Aslan	3	Birinci Subay	2020-06-03	Aktif	1
50	Ömer Aksoy	3	Kaptan Pilot	2020-02-27	Aktif	1
51	Serkan Avcı	3	Birinci Subay	2019-11-22	Aktif	1
52	Zeynep Yıldırım	3	Kaptan Pilot	2019-08-17	Aktif	1
53	Ebru Kurt	3	Birinci Subay	2019-05-12	Aktif	1
54	İpek Korkmaz	3	Kaptan Pilot	2019-02-04	Aktif	1
55	Ali Tunç	3	Birinci Subay	2018-10-30	Aktif	1
56	Emre Arslan	3	Kaptan Pilot	2018-07-25	Aktif	1
57	Barış Özer	3	Birinci Subay	2018-04-19	Aktif	1
58	Emine Güler	3	Kaptan Pilot	2018-01-12	Aktif	1
59	Derya Şahin	3	Birinci Subay	2026-07-12	Aktif	1
60	Nur Çetin	3	Kaptan Pilot	2026-04-06	Aktif	1
61	Hasan Bulut	3	Birinci Subay	2025-12-30	Aktif	1
62	Can Toprak	3	Kaptan Pilot	2025-09-24	Aktif	1
63	Kaan Öztürk	3	Birinci Subay	2025-06-19	Aktif	1
64	Esra Özkan	3	Kaptan Pilot	2025-03-14	Aktif	1
65	Seda Acar	3	Birinci Subay	2024-12-07	Aktif	1
66	Ahmet Öztürk	3	Kaptan Pilot	2024-09-01	Aktif	1
67	Murat Özkan	4	Kabin Amiri	2024-06-30	Aktif	1
68	Onur Acar	4	Kabin Amiri	2024-04-08	Aktif	1
69	Fatma Yılmaz	4	Kabin Amiri	2024-01-16	Aktif	1
70	Selin Doğan	4	Kabin Amiri	2023-10-25	Aktif	1
71	Gamze Erdoğan	4	Kabin Amiri	2023-08-03	Aktif	1
72	Mustafa Bozkurt	4	Kabin Amiri	2023-05-12	Aktif	1
73	Yusuf Çelik	4	Kabin Amiri	2023-02-18	Aktif	1
74	Tolga Kara	4	Kabin Amiri	2022-11-27	Aktif	1
75	Elif Tekin	4	Kabin Amiri	2022-09-05	Aktif	1
76	Gizem Ateş	4	Kabin Amiri	2022-06-14	Aktif	1
77	Melis Aydın	4	Kabin Amiri	2022-03-23	Aktif	1
78	Hüseyin Şimşek	4	Kabin Amiri	2021-12-30	Aktif	1
79	Burak Uçar	4	Kabin Amiri	2021-10-08	Aktif	1
80	Deniz Kaya	4	Kabin Amiri	2021-07-17	Aktif	1
81	Merve Kılıç	4	Kabin Amiri	2021-04-25	Aktif	1
82	Pelin Güneş	4	Kabin Amiri	2021-02-01	Aktif	1
83	Sibel Sarı	4	Kabin Memuru	2020-11-10	Aktif	1
84	İbrahim Yıldız	4	Kabin Memuru	2020-08-19	Aktif	1
85	Kerem Koç	4	Kabin Memuru	2020-05-28	Aktif	1
86	Ayşe Ünal	4	Kabin Memuru	2020-03-06	Aktif	1
87	Büşra Keskin	4	Kabin Memuru	2019-12-14	Aktif	1
88	Ceren Özdemir	4	Kabin Memuru	2019-09-22	Aktif	1
89	Mehmet Polat	4	Kabin Memuru	2026-08-13	Aktif	1
90	Ömer Kaplan	4	Kabin Memuru	2026-05-22	Aktif	1
91	Serkan Demir	4	Kabin Memuru	2026-02-28	Aktif	1
92	Zeynep Aslan	4	Kabin Memuru	2025-12-07	Aktif	1
93	Ebru Aksoy	4	Kabin Memuru	2025-09-15	Aktif	1
94	İpek Avcı	4	Kabin Memuru	2025-06-24	Aktif	1
95	Ali Yıldırım	4	Kabin Memuru	2025-04-02	Aktif	1
96	Emre Kurt	4	Kabin Memuru	2025-01-09	Aktif	1
97	Barış Korkmaz	4	Kabin Memuru	2024-10-18	Aktif	1
98	Emine Tunç	4	Kabin Memuru	2024-07-27	Aktif	1
99	Derya Arslan	4	Kabin Memuru	2024-05-05	Aktif	1
100	Nur Özer	4	Kabin Memuru	2024-02-12	Aktif	1
101	Hasan Güler	4	Kabin Memuru	2023-11-21	Aktif	1
102	Can Şahin	4	Kabin Memuru	2023-08-30	Aktif	1
103	Kaan Çetin	4	Kabin Memuru	2023-06-08	Aktif	1
104	Esra Bulut	4	Kabin Memuru	2023-03-17	Aktif	1
105	Seda Toprak	4	Kabin Memuru	2022-12-24	Aktif	1
106	Ahmet Çetin	4	Kabin Memuru	2022-10-02	Aktif	1
107	Murat Bulut	4	Kabin Memuru	2022-07-11	Aktif	1
108	Onur Toprak	4	Kabin Memuru	2022-04-19	Aktif	1
109	Fatma Öztürk	4	Kabin Memuru	2022-01-26	Aktif	1
110	Selin Özkan	4	Kabin Memuru	2021-11-04	Aktif	1
111	Gamze Acar	4	Kabin Memuru	2021-08-13	Aktif	1
112	Mustafa Yılmaz	4	Kabin Memuru	2021-05-22	Aktif	1
113	Yusuf Doğan	4	Kabin Memuru	2021-02-28	Aktif	1
114	Tolga Erdoğan	4	Kabin Memuru	2020-12-07	Aktif	1
115	Elif Bozkurt	4	Kabin Memuru	2020-09-15	Aktif	1
116	Gizem Çelik	4	Kabin Memuru	2020-06-24	Aktif	1
117	Melis Kara	4	Kabin Memuru	2020-04-02	Aktif	1
118	Hüseyin Tekin	4	Kabin Memuru	2020-01-10	Aktif	1
119	Burak Ateş	4	Kabin Memuru	2019-10-19	Aktif	1
120	Deniz Aydın	4	Kabin Memuru	2026-09-09	Aktif	1
121	Merve Şimşek	4	Kabin Memuru	2026-06-18	Aktif	1
122	Pelin Uçar	4	Kabin Memuru	2026-03-27	Aktif	1
123	Sibel Kaya	4	Kabin Memuru	2026-01-03	Aktif	1
124	İbrahim Kılıç	4	Kabin Memuru	2025-10-12	Aktif	1
125	Kerem Güneş	4	Kabin Memuru	2025-07-21	Aktif	1
126	Ayşe Sarı	4	Kabin Memuru	2025-04-29	Aktif	1
127	Büşra Yıldız	4	Kabin Memuru	2025-02-05	Aktif	1
128	Ceren Koç	4	Kabin Memuru	2024-11-14	Aktif	1
129	Mehmet Ünal	4	Kabin Memuru	2024-08-23	Aktif	1
130	Ömer Keskin	4	Kabin Memuru	2024-06-01	Aktif	1
131	Serkan Özdemir	4	Kabin Memuru	2024-03-10	Aktif	1
132	Zeynep Polat	4	Kabin Memuru	2023-12-18	Aktif	1
133	Ebru Kaplan	4	Kabin Memuru	2023-09-26	Aktif	1
134	İpek Demir	4	Kabin Memuru	2023-07-05	Aktif	1
135	Ali Aslan	4	Kabin Memuru	2023-04-13	Aktif	1
136	Emre Aksoy	4	Kabin Memuru	2023-01-20	Aktif	1
137	Barış Avcı	6	Check-in Görevlisi	2024-11-29	Aktif	\N
138	Emine Yıldırım	6	Check-in Görevlisi	2024-09-19	Aktif	\N
139	Derya Kurt	6	Check-in Görevlisi	2024-07-10	Aktif	\N
140	Nur Korkmaz	6	Check-in Görevlisi	2024-04-30	Aktif	\N
141	Hasan Tunç	6	Check-in Görevlisi	2024-02-19	Aktif	\N
142	Can Arslan	6	Check-in Görevlisi	2023-12-10	Aktif	\N
143	Kaan Özer	6	Kapı Görevlisi	2023-09-30	Aktif	\N
144	Esra Güler	6	Kapı Görevlisi	2023-07-21	Aktif	\N
145	Seda Şahin	6	Kapı Görevlisi	2023-05-11	Aktif	\N
146	Ahmet Özer	6	Kapı Görevlisi	2023-03-01	Aktif	\N
147	Murat Güler	6	Kapı Görevlisi	2022-12-20	Aktif	\N
148	Onur Şahin	6	Kapı Görevlisi	2022-10-10	Aktif	\N
149	Fatma Çetin	7	Çağrı Merkezi Temsilcisi	2022-07-31	Aktif	\N
150	Selin Bulut	7	Çağrı Merkezi Temsilcisi	2022-05-21	Aktif	\N
151	Gamze Toprak	7	Çağrı Merkezi Temsilcisi	2022-03-11	Aktif	\N
152	Mustafa Öztürk	7	Çağrı Merkezi Temsilcisi	2021-12-30	Aktif	\N
153	Yusuf Özkan	5	Uçak Bakım Teknisyeni	2021-10-20	Aktif	\N
154	Tolga Acar	5	Uçak Bakım Teknisyeni	2021-08-10	Aktif	\N
155	Elif Yılmaz	5	Uçak Bakım Teknisyeni	2021-05-31	Aktif	\N
156	Gizem Doğan	5	Uçak Bakım Teknisyeni	2021-03-21	Aktif	\N
157	Melis Erdoğan	5	Uçak Bakım Teknisyeni	2021-01-09	Aktif	\N
158	Hüseyin Bozkurt	5	Uçak Bakım Teknisyeni	2020-10-30	Aktif	\N
159	Mehdi Moslemi	4	Kabin Memuru	2026-12-15	Aktif	\N
440	Hande Durmaz	3	Kaptan Pilot	2026-12-01	Aktif	1
441	Oya Işık	3	Kaptan Pilot	2026-12-01	Aktif	1
442	Yağmur Oral	3	Kaptan Pilot	2026-12-01	Aktif	1
443	Kuzey Taşkın	3	Kaptan Pilot	2026-12-01	Aktif	1
444	Furkan Yalçın	3	Kaptan Pilot	2026-12-01	Aktif	1
445	Mert Bilgin	3	Kaptan Pilot	2026-12-01	Aktif	1
446	Umut Başaran	3	Kaptan Pilot	2026-12-01	Aktif	1
447	Efe Ekinci	3	Kaptan Pilot	2026-12-01	Aktif	1
448	Doruk Karakaya	3	Kaptan Pilot	2026-12-01	Aktif	1
449	Koray Pekcan	3	Kaptan Pilot	2026-12-01	Aktif	1
450	Sarp Uysal	3	Kaptan Pilot	2026-12-01	Aktif	1
451	Bora Zengin	3	Kaptan Pilot	2026-12-01	Aktif	1
452	Beril Çakır	3	Kaptan Pilot	2026-12-01	Aktif	1
453	Ilgaz Coşkun	3	Birinci Subay	2026-12-01	Aktif	1
454	Poyraz Gündoğdu	3	Birinci Subay	2026-12-01	Aktif	1
455	Zafer Metin	3	Birinci Subay	2026-12-01	Aktif	1
456	Defne Sevim	3	Birinci Subay	2026-12-01	Aktif	1
457	Gökay Vural	3	Birinci Subay	2026-12-01	Aktif	1
458	Nehir Altun	3	Birinci Subay	2026-12-01	Aktif	1
459	Volkan Akın	3	Birinci Subay	2026-12-01	Aktif	1
460	Feyza Durmaz	3	Birinci Subay	2026-12-01	Aktif	1
461	Ezgi Işık	3	Birinci Subay	2026-12-01	Aktif	1
462	Lale Oral	3	Birinci Subay	2026-12-01	Aktif	1
463	Tuana Taşkın	3	Birinci Subay	2026-12-01	Aktif	1
464	Ceyda Yalçın	4	Kabin Amiri	2026-12-01	Aktif	1
465	Cansu Bilgin	4	Kabin Amiri	2026-12-01	Aktif	1
466	Jale Başaran	4	Kabin Amiri	2026-12-01	Aktif	1
467	Rüya Ekinci	4	Kabin Amiri	2026-12-01	Aktif	1
468	Aslı Karakaya	4	Kabin Amiri	2026-12-01	Aktif	1
469	Arda Pekcan	4	Kabin Amiri	2026-12-01	Aktif	1
470	Hande Uysal	4	Kabin Amiri	2026-12-01	Aktif	1
471	Oya Zengin	4	Kabin Amiri	2026-12-01	Aktif	1
472	Yağmur Çakır	4	Kabin Amiri	2026-12-01	Aktif	1
473	Kuzey Coşkun	4	Kabin Amiri	2026-12-01	Aktif	1
474	Furkan Gündoğdu	4	Kabin Amiri	2026-12-01	Aktif	1
475	Mert Metin	4	Kabin Amiri	2026-12-01	Aktif	1
476	Umut Sevim	4	Kabin Amiri	2026-12-01	Aktif	1
477	Efe Vural	4	Kabin Amiri	2026-12-01	Aktif	1
478	Doruk Altun	4	Kabin Amiri	2026-12-01	Aktif	1
479	Koray Akın	4	Kabin Amiri	2026-12-01	Aktif	1
480	Sarp Durmaz	4	Kabin Memuru	2026-12-01	Aktif	1
481	Bora Işık	4	Kabin Memuru	2026-12-01	Aktif	1
482	Beril Oral	4	Kabin Memuru	2026-12-01	Aktif	1
483	Ilgaz Taşkın	4	Kabin Memuru	2026-12-01	Aktif	1
484	Poyraz Yalçın	4	Kabin Memuru	2026-12-01	Aktif	1
485	Zafer Bilgin	4	Kabin Memuru	2026-12-01	Aktif	1
486	Defne Başaran	4	Kabin Memuru	2026-12-01	Aktif	1
487	Gökay Ekinci	4	Kabin Memuru	2026-12-01	Aktif	1
488	Nehir Karakaya	4	Kabin Memuru	2026-12-01	Aktif	1
489	Volkan Pekcan	4	Kabin Memuru	2026-12-01	Aktif	1
490	Feyza Uysal	4	Kabin Memuru	2026-12-01	Aktif	1
491	Ezgi Zengin	4	Kabin Memuru	2026-12-01	Aktif	1
492	Lale Çakır	4	Kabin Memuru	2026-12-01	Aktif	1
493	Tuana Coşkun	4	Kabin Memuru	2026-12-01	Aktif	1
494	Ceyda Gündoğdu	4	Kabin Memuru	2026-12-01	Aktif	1
495	Cansu Metin	4	Kabin Memuru	2026-12-01	Aktif	1
496	Jale Sevim	4	Kabin Memuru	2026-12-01	Aktif	1
497	Rüya Vural	4	Kabin Memuru	2026-12-01	Aktif	1
498	Aslı Altun	4	Kabin Memuru	2026-12-01	Aktif	1
499	Arda Akın	4	Kabin Memuru	2026-12-01	Aktif	1
500	Hande Durmaz	4	Kabin Memuru	2026-12-01	Aktif	1
501	Oya Işık	4	Kabin Memuru	2026-12-01	Aktif	1
502	Yağmur Oral	4	Kabin Memuru	2026-12-01	Aktif	1
503	Kuzey Taşkın	4	Kabin Memuru	2026-12-01	Aktif	1
504	Furkan Yalçın	4	Kabin Memuru	2026-12-01	Aktif	1
505	Mert Bilgin	4	Kabin Memuru	2026-12-01	Aktif	1
506	Umut Başaran	4	Kabin Memuru	2026-12-01	Aktif	1
507	Efe Ekinci	4	Kabin Memuru	2026-12-01	Aktif	1
508	Doruk Karakaya	4	Kabin Memuru	2026-12-01	Aktif	1
509	Koray Pekcan	4	Kabin Memuru	2026-12-01	Aktif	1
510	Burcu Tanrıverdi	12	Gelir Yönetimi ve Network Planlama Uzmanı	2025-03-01	Aktif	\N
511	Onur Yalçın	3	Kaptan Pilot	2024-03-01	Aktif	1
512	Kaan Erdem	3	Birinci Subay	2024-03-01	Aktif	1
513	Bora Tekin	3	Birinci Subay	2024-03-01	Aktif	1
514	Cem Aksu	3	Kaptan Pilot	2024-03-01	Aktif	1
515	Ece Karaca	3	Birinci Subay	2024-03-01	Aktif	1
516	Deniz Ünal	3	Birinci Subay	2024-03-01	Aktif	1
\.


--
-- Data for Name: departman; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.departman (id, kod, ad, sef_id) FROM stdin;
8	MUSTERI	Müşteri İlişkileri	\N
10	FINANS	Finans	\N
11	EMNIYET	Emniyet	\N
1	YONETIM	Üst Yönetim	1
2	OPERASYON	Uçuş Operasyonları	2
3	UCUS	Uçuş Ekibi	3
4	KABIN	Kabin Hizmetleri	4
5	BAKIM	Teknik Bakım	5
6	HAVALIMANI	Yer Hizmetleri ve Havalimanı	6
7	SATIS	Satış ve Rezervasyon	7
9	IK	İnsan Kaynakları	8
12	GELIR	Gelir Yönetimi ve Network Planlama	510
\.


--
-- Data for Name: ekip_checkin; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ekip_checkin (calisan_id, gun, zaman, kaynak) FROM stdin;
3	2026-12-20	2026-12-20 14:41:24.502743	Mobil
129	2026-12-20	2026-12-20 15:54:35.232826	IOCC
79	2026-12-20	2026-12-20 15:54:35.232826	IOCC
120	2026-12-20	2026-12-20 15:54:35.232826	IOCC
102	2026-12-20	2026-12-20 15:54:35.232826	IOCC
123	2026-12-20	2026-12-20 15:54:35.232826	IOCC
45	2026-12-20	2026-12-20 15:54:35.232826	IOCC
4	2026-12-21	2026-12-20 20:30:30.503452	Mobil
17	2026-12-21	2026-12-21 05:15:00	Mobil
17	2026-12-22	2026-12-22 06:00:00	Mobil
18	2026-12-23	2026-12-23 03:30:00	Mobil
18	2026-12-24	2026-12-24 03:30:00	Mobil
22	2026-12-21	2026-12-21 11:00:00	Mobil
22	2026-12-22	2026-12-22 16:30:00	Mobil
22	2026-12-23	2026-12-23 15:00:00	Mobil
23	2026-12-21	2026-12-21 11:00:00	Mobil
23	2026-12-22	2026-12-22 16:30:00	Mobil
23	2026-12-23	2026-12-23 14:00:00	Mobil
24	2026-12-21	2026-12-21 05:00:00	Mobil
24	2026-12-22	2026-12-22 16:30:00	Mobil
24	2026-12-23	2026-12-23 14:00:00	Mobil
24	2026-12-24	2026-12-24 15:00:00	Mobil
27	2026-12-21	2026-12-21 03:30:00	Mobil
27	2026-12-23	2026-12-23 15:00:00	Mobil
27	2026-12-24	2026-12-24 15:00:00	Mobil
28	2026-12-22	2026-12-22 03:30:00	Mobil
28	2026-12-23	2026-12-23 15:00:00	Mobil
28	2026-12-24	2026-12-24 15:00:00	Mobil
29	2026-12-21	2026-12-21 15:00:00	Mobil
29	2026-12-22	2026-12-22 15:00:00	Mobil
29	2026-12-24	2026-12-24 04:00:00	Mobil
30	2026-12-21	2026-12-21 15:00:00	Mobil
30	2026-12-22	2026-12-22 15:00:00	Mobil
30	2026-12-24	2026-12-24 05:30:00	Mobil
31	2026-12-21	2026-12-21 04:00:00	Mobil
31	2026-12-22	2026-12-22 03:30:00	Mobil
31	2026-12-23	2026-12-23 04:00:00	Mobil
31	2026-12-24	2026-12-24 14:00:00	Mobil
32	2026-12-22	2026-12-22 04:00:00	Mobil
32	2026-12-23	2026-12-23 04:00:00	Mobil
32	2026-12-24	2026-12-24 04:00:00	Mobil
33	2026-12-22	2026-12-22 04:00:00	Mobil
34	2026-12-21	2026-12-21 04:00:00	Mobil
34	2026-12-23	2026-12-23 14:00:00	Mobil
34	2026-12-24	2026-12-24 14:00:00	Mobil
35	2026-12-21	2026-12-21 14:00:00	Mobil
35	2026-12-22	2026-12-22 14:00:00	Mobil
35	2026-12-23	2026-12-23 14:00:00	Mobil
35	2026-12-24	2026-12-24 16:30:00	Mobil
36	2026-12-21	2026-12-21 14:00:00	Mobil
36	2026-12-23	2026-12-23 04:45:00	Mobil
36	2026-12-24	2026-12-24 06:00:00	Mobil
37	2026-12-21	2026-12-21 11:00:00	Mobil
37	2026-12-23	2026-12-23 04:45:00	Mobil
37	2026-12-24	2026-12-24 05:30:00	Mobil
38	2026-12-21	2026-12-21 11:00:00	Mobil
38	2026-12-22	2026-12-22 14:00:00	Mobil
38	2026-12-24	2026-12-24 04:45:00	Mobil
39	2026-12-21	2026-12-21 05:00:00	Mobil
39	2026-12-22	2026-12-22 11:00:00	Mobil
39	2026-12-24	2026-12-24 04:45:00	Mobil
40	2026-12-21	2026-12-21 05:00:00	Mobil
40	2026-12-22	2026-12-22 11:00:00	Mobil
40	2026-12-24	2026-12-24 11:00:00	Mobil
41	2026-12-21	2026-12-21 04:45:00	Mobil
41	2026-12-22	2026-12-22 04:45:00	Mobil
41	2026-12-23	2026-12-23 11:00:00	Mobil
41	2026-12-24	2026-12-24 11:00:00	Mobil
42	2026-12-21	2026-12-21 05:30:00	Mobil
42	2026-12-22	2026-12-22 05:00:00	Mobil
42	2026-12-23	2026-12-23 11:00:00	Mobil
43	2026-12-22	2026-12-22 05:00:00	Mobil
43	2026-12-23	2026-12-23 05:00:00	Mobil
43	2026-12-24	2026-12-24 05:00:00	Mobil
44	2026-12-22	2026-12-22 04:45:00	Mobil
44	2026-12-23	2026-12-23 05:00:00	Mobil
44	2026-12-24	2026-12-24 05:00:00	Mobil
45	2026-12-22	2026-12-22 05:45:00	Mobil
45	2026-12-23	2026-12-23 04:30:00	Mobil
45	2026-12-24	2026-12-24 04:30:00	Mobil
46	2026-12-22	2026-12-22 04:30:00	Mobil
47	2026-12-23	2026-12-23 16:30:00	Mobil
47	2026-12-24	2026-12-24 16:30:00	Mobil
48	2026-12-23	2026-12-23 04:30:00	Mobil
49	2026-12-23	2026-12-23 05:45:00	Mobil
50	2026-12-21	2026-12-21 16:30:00	Mobil
50	2026-12-23	2026-12-23 16:30:00	Mobil
51	2026-12-23	2026-12-23 06:00:00	Mobil
51	2026-12-24	2026-12-24 05:45:00	Mobil
52	2026-12-21	2026-12-21 05:45:00	Mobil
52	2026-12-24	2026-12-24 04:30:00	Mobil
53	2026-12-21	2026-12-21 06:00:00	Mobil
53	2026-12-24	2026-12-24 06:00:00	Mobil
54	2026-12-21	2026-12-21 06:00:00	Mobil
54	2026-12-22	2026-12-22 16:30:00	Mobil
54	2026-12-24	2026-12-24 16:30:00	Mobil
55	2026-12-21	2026-12-21 16:30:00	Mobil
55	2026-12-22	2026-12-22 14:00:00	Mobil
56	2026-12-22	2026-12-22 05:45:00	Mobil
56	2026-12-23	2026-12-23 05:45:00	Mobil
57	2026-12-21	2026-12-21 04:30:00	Mobil
57	2026-12-22	2026-12-22 04:30:00	Mobil
57	2026-12-23	2026-12-23 14:00:00	Mobil
58	2026-12-21	2026-12-21 14:00:00	Mobil
58	2026-12-23	2026-12-23 06:00:00	Mobil
58	2026-12-24	2026-12-24 05:45:00	Mobil
59	2026-12-21	2026-12-21 05:45:00	Mobil
59	2026-12-22	2026-12-22 16:30:00	Mobil
59	2026-12-24	2026-12-24 14:00:00	Mobil
60	2026-12-21	2026-12-21 04:30:00	Mobil
60	2026-12-22	2026-12-22 06:00:00	Mobil
60	2026-12-24	2026-12-24 06:00:00	Mobil
61	2026-12-21	2026-12-21 06:00:00	Mobil
61	2026-12-22	2026-12-22 05:15:00	Mobil
61	2026-12-24	2026-12-24 05:15:00	Mobil
62	2026-12-23	2026-12-23 05:15:00	Mobil
62	2026-12-24	2026-12-24 06:00:00	Mobil
63	2026-12-22	2026-12-22 06:00:00	Mobil
63	2026-12-23	2026-12-23 06:00:00	Mobil
64	2026-12-23	2026-12-23 06:00:00	Mobil
65	2026-12-23	2026-12-23 05:15:00	Mobil
65	2026-12-24	2026-12-24 06:00:00	Mobil
66	2026-12-22	2026-12-22 05:15:00	Mobil
66	2026-12-24	2026-12-24 05:15:00	Mobil
67	2026-12-21	2026-12-21 06:00:00	Mobil
67	2026-12-22	2026-12-22 05:15:00	Mobil
67	2026-12-23	2026-12-23 06:00:00	Mobil
67	2026-12-24	2026-12-24 04:45:00	Mobil
68	2026-12-21	2026-12-21 14:00:00	Mobil
68	2026-12-22	2026-12-22 14:00:00	Mobil
68	2026-12-23	2026-12-23 14:00:00	Mobil
68	2026-12-24	2026-12-24 14:00:00	Mobil
69	2026-12-21	2026-12-21 06:00:00	Mobil
69	2026-12-22	2026-12-22 05:30:00	Mobil
69	2026-12-23	2026-12-23 05:00:00	Mobil
69	2026-12-24	2026-12-24 11:00:00	Mobil
70	2026-12-21	2026-12-21 06:00:00	Mobil
70	2026-12-22	2026-12-22 05:45:00	Mobil
70	2026-12-23	2026-12-23 04:45:00	Mobil
70	2026-12-24	2026-12-24 05:00:00	Mobil
71	2026-12-21	2026-12-21 16:30:00	Mobil
71	2026-12-22	2026-12-22 16:30:00	Mobil
71	2026-12-23	2026-12-23 16:30:00	Mobil
71	2026-12-24	2026-12-24 16:30:00	Mobil
72	2026-12-22	2026-12-22 03:30:00	Mobil
72	2026-12-23	2026-12-23 03:30:00	Mobil
72	2026-12-24	2026-12-24 03:30:00	Mobil
73	2026-12-21	2026-12-21 03:30:00	Mobil
73	2026-12-22	2026-12-22 06:00:00	Mobil
73	2026-12-23	2026-12-23 05:15:00	Mobil
73	2026-12-24	2026-12-24 06:00:00	Mobil
74	2026-12-22	2026-12-22 06:00:00	Mobil
74	2026-12-23	2026-12-23 05:30:00	Mobil
74	2026-12-24	2026-12-24 05:15:00	Mobil
75	2026-12-21	2026-12-21 15:00:00	Mobil
75	2026-12-23	2026-12-23 05:45:00	Mobil
76	2026-12-21	2026-12-21 04:00:00	Mobil
76	2026-12-22	2026-12-22 15:00:00	Mobil
76	2026-12-23	2026-12-23 15:00:00	Mobil
77	2026-12-21	2026-12-21 14:00:00	Mobil
77	2026-12-22	2026-12-22 14:00:00	Mobil
77	2026-12-23	2026-12-23 14:00:00	Mobil
78	2026-12-21	2026-12-21 04:30:00	Mobil
78	2026-12-22	2026-12-22 04:00:00	Mobil
78	2026-12-23	2026-12-23 06:00:00	Mobil
78	2026-12-24	2026-12-24 05:30:00	Mobil
79	2026-12-21	2026-12-21 16:30:00	Mobil
79	2026-12-22	2026-12-22 16:30:00	Mobil
79	2026-12-24	2026-12-24 15:00:00	Mobil
80	2026-12-21	2026-12-21 04:45:00	Mobil
80	2026-12-22	2026-12-22 06:00:00	Mobil
81	2026-12-22	2026-12-22 04:30:00	Mobil
81	2026-12-23	2026-12-23 04:00:00	Mobil
81	2026-12-24	2026-12-24 04:00:00	Mobil
82	2026-12-22	2026-12-22 04:45:00	Mobil
82	2026-12-23	2026-12-23 04:30:00	Mobil
82	2026-12-24	2026-12-24 14:00:00	Mobil
83	2026-12-22	2026-12-22 04:30:00	Mobil
83	2026-12-23	2026-12-23 03:30:00	Mobil
83	2026-12-24	2026-12-24 03:30:00	Mobil
84	2026-12-22	2026-12-22 04:30:00	Mobil
84	2026-12-23	2026-12-23 03:30:00	Mobil
84	2026-12-24	2026-12-24 03:30:00	Mobil
85	2026-12-22	2026-12-22 04:30:00	Mobil
85	2026-12-23	2026-12-23 04:00:00	Mobil
85	2026-12-24	2026-12-24 15:00:00	Mobil
87	2026-12-21	2026-12-21 05:00:00	Mobil
87	2026-12-23	2026-12-23 04:00:00	Mobil
87	2026-12-24	2026-12-24 15:00:00	Mobil
88	2026-12-23	2026-12-23 04:00:00	Mobil
88	2026-12-24	2026-12-24 04:00:00	Mobil
89	2026-12-21	2026-12-21 03:30:00	Mobil
89	2026-12-22	2026-12-22 03:30:00	Mobil
89	2026-12-23	2026-12-23 03:30:00	Mobil
89	2026-12-24	2026-12-24 04:00:00	Mobil
90	2026-12-21	2026-12-21 05:00:00	Mobil
90	2026-12-23	2026-12-23 14:00:00	Mobil
90	2026-12-24	2026-12-24 14:00:00	Mobil
91	2026-12-22	2026-12-22 04:45:00	Mobil
91	2026-12-23	2026-12-23 04:30:00	Mobil
91	2026-12-24	2026-12-24 04:00:00	Mobil
92	2026-12-21	2026-12-21 14:00:00	Mobil
92	2026-12-24	2026-12-24 14:00:00	Mobil
93	2026-12-21	2026-12-21 14:00:00	Mobil
93	2026-12-22	2026-12-22 14:00:00	Mobil
93	2026-12-24	2026-12-24 14:00:00	Mobil
94	2026-12-21	2026-12-21 03:30:00	Mobil
94	2026-12-22	2026-12-22 03:30:00	Mobil
94	2026-12-23	2026-12-23 04:30:00	Mobil
94	2026-12-24	2026-12-24 04:30:00	Mobil
95	2026-12-21	2026-12-21 05:00:00	Mobil
95	2026-12-22	2026-12-22 11:00:00	Mobil
95	2026-12-23	2026-12-23 16:30:00	Mobil
95	2026-12-24	2026-12-24 16:30:00	Mobil
96	2026-12-21	2026-12-21 05:30:00	Mobil
96	2026-12-22	2026-12-22 11:00:00	Mobil
96	2026-12-23	2026-12-23 16:30:00	Mobil
97	2026-12-21	2026-12-21 03:30:00	Mobil
97	2026-12-22	2026-12-22 04:45:00	Mobil
97	2026-12-23	2026-12-23 04:30:00	Mobil
97	2026-12-24	2026-12-24 04:30:00	Mobil
98	2026-12-24	2026-12-24 03:30:00	Mobil
99	2026-12-21	2026-12-21 15:00:00	Mobil
99	2026-12-22	2026-12-22 11:00:00	Mobil
99	2026-12-23	2026-12-23 16:30:00	Mobil
99	2026-12-24	2026-12-24 16:30:00	Mobil
100	2026-12-21	2026-12-21 15:00:00	Mobil
100	2026-12-22	2026-12-22 15:00:00	Mobil
100	2026-12-23	2026-12-23 15:00:00	Mobil
100	2026-12-24	2026-12-24 16:30:00	Mobil
101	2026-12-21	2026-12-21 05:30:00	Mobil
101	2026-12-22	2026-12-22 05:00:00	Mobil
101	2026-12-24	2026-12-24 04:30:00	Mobil
102	2026-12-21	2026-12-21 15:00:00	Mobil
102	2026-12-22	2026-12-22 15:00:00	Mobil
102	2026-12-23	2026-12-23 11:00:00	Mobil
102	2026-12-24	2026-12-24 11:00:00	Mobil
103	2026-12-21	2026-12-21 04:00:00	Mobil
103	2026-12-22	2026-12-22 03:30:00	Mobil
103	2026-12-23	2026-12-23 04:45:00	Mobil
103	2026-12-24	2026-12-24 04:45:00	Mobil
104	2026-12-21	2026-12-21 04:00:00	Mobil
104	2026-12-22	2026-12-22 15:00:00	Mobil
104	2026-12-23	2026-12-23 11:00:00	Mobil
105	2026-12-21	2026-12-21 05:30:00	Mobil
105	2026-12-22	2026-12-22 05:00:00	Mobil
105	2026-12-23	2026-12-23 11:00:00	Mobil
106	2026-12-21	2026-12-21 05:30:00	Mobil
106	2026-12-22	2026-12-22 05:00:00	Mobil
106	2026-12-23	2026-12-23 05:00:00	Mobil
107	2026-12-21	2026-12-21 05:45:00	Mobil
108	2026-12-21	2026-12-21 05:45:00	Mobil
108	2026-12-22	2026-12-22 04:45:00	Mobil
108	2026-12-23	2026-12-23 04:45:00	Mobil
109	2026-12-21	2026-12-21 05:45:00	Mobil
109	2026-12-22	2026-12-22 05:00:00	Mobil
109	2026-12-23	2026-12-23 05:00:00	Mobil
110	2026-12-21	2026-12-21 06:00:00	Mobil
110	2026-12-22	2026-12-22 05:30:00	Mobil
110	2026-12-23	2026-12-23 05:00:00	Mobil
111	2026-12-22	2026-12-22 05:30:00	Mobil
111	2026-12-23	2026-12-23 05:00:00	Mobil
111	2026-12-24	2026-12-24 11:00:00	Mobil
112	2026-12-22	2026-12-22 05:30:00	Mobil
112	2026-12-23	2026-12-23 05:30:00	Mobil
112	2026-12-24	2026-12-24 11:00:00	Mobil
113	2026-12-21	2026-12-21 06:00:00	Mobil
113	2026-12-22	2026-12-22 05:30:00	Mobil
113	2026-12-23	2026-12-23 05:30:00	Mobil
113	2026-12-24	2026-12-24 05:00:00	Mobil
114	2026-12-21	2026-12-21 06:00:00	Mobil
114	2026-12-22	2026-12-22 05:45:00	Mobil
114	2026-12-23	2026-12-23 04:45:00	Mobil
114	2026-12-24	2026-12-24 04:45:00	Mobil
115	2026-12-21	2026-12-21 14:00:00	Mobil
115	2026-12-23	2026-12-23 05:30:00	Mobil
115	2026-12-24	2026-12-24 05:00:00	Mobil
116	2026-12-21	2026-12-21 06:00:00	Mobil
116	2026-12-23	2026-12-23 05:30:00	Mobil
116	2026-12-24	2026-12-24 05:00:00	Mobil
117	2026-12-21	2026-12-21 04:00:00	Mobil
117	2026-12-22	2026-12-22 05:45:00	Mobil
117	2026-12-23	2026-12-23 05:45:00	Mobil
117	2026-12-24	2026-12-24 04:45:00	Mobil
118	2026-12-21	2026-12-21 14:00:00	Mobil
118	2026-12-22	2026-12-22 14:00:00	Mobil
118	2026-12-23	2026-12-23 14:00:00	Mobil
118	2026-12-24	2026-12-24 14:00:00	Mobil
119	2026-12-21	2026-12-21 14:00:00	Mobil
119	2026-12-22	2026-12-22 14:00:00	Mobil
119	2026-12-23	2026-12-23 14:00:00	Mobil
119	2026-12-24	2026-12-24 14:00:00	Mobil
120	2026-12-21	2026-12-21 14:00:00	Mobil
120	2026-12-22	2026-12-22 16:30:00	Mobil
120	2026-12-24	2026-12-24 05:00:00	Mobil
121	2026-12-21	2026-12-21 06:00:00	Mobil
121	2026-12-22	2026-12-22 05:45:00	Mobil
121	2026-12-24	2026-12-24 05:30:00	Mobil
122	2026-12-21	2026-12-21 06:00:00	Mobil
122	2026-12-22	2026-12-22 06:00:00	Mobil
122	2026-12-24	2026-12-24 05:30:00	Mobil
123	2026-12-21	2026-12-21 16:30:00	Mobil
123	2026-12-22	2026-12-22 16:30:00	Mobil
123	2026-12-24	2026-12-24 05:30:00	Mobil
124	2026-12-21	2026-12-21 16:30:00	Mobil
124	2026-12-22	2026-12-22 16:30:00	Mobil
124	2026-12-24	2026-12-24 05:30:00	Mobil
125	2026-12-21	2026-12-21 16:30:00	Mobil
125	2026-12-23	2026-12-23 05:45:00	Mobil
125	2026-12-24	2026-12-24 05:45:00	Mobil
126	2026-12-21	2026-12-21 04:30:00	Mobil
126	2026-12-22	2026-12-22 06:00:00	Mobil
126	2026-12-23	2026-12-23 05:45:00	Mobil
127	2026-12-21	2026-12-21 04:30:00	Mobil
127	2026-12-22	2026-12-22 06:00:00	Mobil
127	2026-12-23	2026-12-23 06:00:00	Mobil
128	2026-12-21	2026-12-21 04:30:00	Mobil
128	2026-12-22	2026-12-22 06:00:00	Mobil
128	2026-12-23	2026-12-23 06:00:00	Mobil
129	2026-12-21	2026-12-21 16:30:00	Mobil
129	2026-12-23	2026-12-23 06:00:00	Mobil
129	2026-12-24	2026-12-24 05:45:00	Mobil
130	2026-12-21	2026-12-21 16:30:00	Mobil
130	2026-12-23	2026-12-23 14:00:00	Mobil
130	2026-12-24	2026-12-24 14:00:00	Mobil
131	2026-12-21	2026-12-21 16:30:00	Mobil
131	2026-12-23	2026-12-23 06:00:00	Mobil
131	2026-12-24	2026-12-24 05:45:00	Mobil
132	2026-12-22	2026-12-22 04:00:00	Mobil
132	2026-12-23	2026-12-23 06:00:00	Mobil
132	2026-12-24	2026-12-24 06:00:00	Mobil
133	2026-12-21	2026-12-21 04:45:00	Mobil
133	2026-12-22	2026-12-22 04:00:00	Mobil
133	2026-12-23	2026-12-23 06:00:00	Mobil
134	2026-12-21	2026-12-21 04:45:00	Mobil
134	2026-12-22	2026-12-22 04:00:00	Mobil
134	2026-12-23	2026-12-23 16:30:00	Mobil
135	2026-12-21	2026-12-21 11:00:00	Mobil
135	2026-12-22	2026-12-22 14:00:00	Mobil
135	2026-12-23	2026-12-23 16:30:00	Mobil
136	2026-12-21	2026-12-21 04:45:00	Mobil
136	2026-12-22	2026-12-22 14:00:00	Mobil
136	2026-12-23	2026-12-23 16:30:00	Mobil
159	2026-12-22	2026-12-22 06:00:00	Mobil
440	2026-12-21	2026-12-21 04:45:00	Mobil
440	2026-12-23	2026-12-23 05:30:00	Mobil
441	2026-12-21	2026-12-21 16:30:00	Mobil
441	2026-12-23	2026-12-23 06:00:00	Mobil
442	2026-12-21	2026-12-21 06:00:00	Mobil
443	2026-12-22	2026-12-22 05:30:00	Mobil
444	2026-12-22	2026-12-22 06:00:00	Mobil
445	2026-12-22	2026-12-22 14:00:00	Mobil
446	2026-12-23	2026-12-23 14:00:00	Mobil
447	2026-12-24	2026-12-24 14:00:00	Mobil
450	2026-12-21	2026-12-21 05:15:00	Mobil
451	2026-12-21	2026-12-21 06:00:00	Mobil
452	2026-12-22	2026-12-22 06:00:00	Mobil
453	2026-12-21	2026-12-21 05:30:00	Mobil
453	2026-12-23	2026-12-23 05:30:00	Mobil
454	2026-12-21	2026-12-21 16:30:00	Mobil
454	2026-12-23	2026-12-23 06:00:00	Mobil
455	2026-12-21	2026-12-21 06:00:00	Mobil
455	2026-12-22	2026-12-22 16:30:00	Mobil
455	2026-12-24	2026-12-24 06:00:00	Mobil
456	2026-12-22	2026-12-22 05:30:00	Mobil
456	2026-12-23	2026-12-23 16:30:00	Mobil
457	2026-12-22	2026-12-22 06:00:00	Mobil
458	2026-12-21	2026-12-21 14:00:00	Mobil
464	2026-12-23	2026-12-23 06:00:00	Mobil
465	2026-12-24	2026-12-24 05:45:00	Mobil
466	2026-12-24	2026-12-24 06:00:00	Mobil
467	2026-12-24	2026-12-24 06:00:00	Mobil
477	2026-12-21	2026-12-21 11:00:00	Mobil
478	2026-12-21	2026-12-21 05:00:00	Mobil
479	2026-12-21	2026-12-21 05:15:00	Mobil
479	2026-12-24	2026-12-24 04:30:00	Mobil
480	2026-12-22	2026-12-22 06:00:00	Mobil
481	2026-12-24	2026-12-24 06:00:00	Mobil
482	2026-12-24	2026-12-24 06:00:00	Mobil
483	2026-12-24	2026-12-24 06:00:00	Mobil
484	2026-12-24	2026-12-24 06:00:00	Mobil
485	2026-12-24	2026-12-24 06:00:00	Mobil
486	2026-12-24	2026-12-24 16:30:00	Mobil
487	2026-12-24	2026-12-24 16:30:00	Mobil
488	2026-12-24	2026-12-24 16:30:00	Mobil
494	2026-12-22	2026-12-22 15:49:48.638386	IOCC
3	2026-12-22	2026-12-22 15:55:18.692768	Mobil
\.


--
-- Data for Name: gelir_onay; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.gelir_onay (id, tur, hedef_id, konu, eski, yeni, veri, isteyen_id, istek_zamani, durum, karar_veren_id, karar_zamani) FROM stdin;
1	Sezon	5	Sezon: yaz	yaz: 18.12.2026 – 18.01.2027, fiyat ×1.00, talep ×1.00	yaz: 18.12.2026 – 18.01.2027, fiyat ×3.00, talep ×3.00	{"ad": "yaz", "bas": "2026-12-18", "bit": "2027-01-18", "talep": 3.00, "carpan": 3.00}	510	2026-12-20 16:44:05.373607	Onaylandi	1	2026-12-20 16:44:24.797324
2	Sezon	5	Sezon: yaz	yaz: 18.12.2026 – 18.01.2027, fiyat ×3.00, talep ×3.00	yaz: 18.12.2026 – 18.01.2027, fiyat ×1.00, talep ×1.00	{"ad": "yaz", "bas": "2026-12-18", "bit": "2027-01-18", "talep": 1.00, "carpan": 1.00}	510	2026-12-21 17:07:39.440791	Onaylandi	1	2026-12-21 17:07:51.44
\.


--
-- Data for Name: hat_talebi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.hat_talebi (program_id, gunluk_talep, guncelleme) FROM stdin;
1	173	2026-12-18 13:38:16.324271
4	222	2026-12-18 13:38:16.324271
5	165	2026-12-18 13:38:16.324271
6	218	2026-12-18 13:38:16.324271
7	161	2026-12-18 13:38:16.324271
8	214	2026-12-18 13:38:16.324271
9	157	2026-12-18 13:38:16.324271
10	210	2026-12-18 13:38:16.324271
11	153	2026-12-18 13:38:16.324271
12	206	2026-12-18 13:38:16.324271
13	149	2026-12-18 13:38:16.324271
14	202	2026-12-18 13:38:16.324271
15	145	2026-12-18 13:38:16.324271
16	198	2026-12-18 13:38:16.324271
17	44	2026-12-18 13:38:16.324271
18	47	2026-12-18 13:38:16.324271
19	50	2026-12-18 13:38:16.324271
20	38	2026-12-18 13:38:16.324271
21	133	2026-12-18 13:38:16.324271
22	186	2026-12-18 13:38:16.324271
23	129	2026-12-18 13:38:16.324271
24	182	2026-12-18 13:38:16.324271
25	125	2026-12-18 13:38:16.324271
26	178	2026-12-18 13:38:16.324271
27	189	2026-12-18 13:38:16.324271
28	226	2026-12-18 13:38:16.324271
29	183	2026-12-18 13:38:16.324271
30	220	2026-12-18 13:38:16.324271
63	161	2026-12-18 13:38:16.324271
64	212	2026-12-18 13:38:16.324271
65	155	2026-12-18 13:38:16.324271
66	192	2026-12-18 13:38:16.324271
67	229	2026-12-18 13:38:16.324271
68	204	2026-12-18 13:38:16.324271
69	147	2026-12-18 13:38:16.324271
70	180	2026-12-18 13:38:16.324271
71	217	2026-12-18 13:38:16.324271
72	174	2026-12-18 13:38:16.324271
73	139	2026-12-18 13:38:16.324271
74	192	2026-12-18 13:38:16.324271
75	135	2026-12-18 13:38:16.324271
76	188	2026-12-18 13:38:16.324271
77	44	2026-12-18 13:38:16.324271
78	47	2026-12-18 13:38:16.324271
2	226	2026-12-18 13:38:16.324271
3	100	2026-12-20 16:20:53.29958
\.


--
-- Data for Name: havalimani; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.havalimani (id, kod, ad, sehir, ulke) FROM stdin;
1	IST	İstanbul Havalimanı	İstanbul	Türkiye
2	SAW	Sabiha Gökçen Havalimanı	İstanbul	Türkiye
3	ESB	Esenboğa Havalimanı	Ankara	Türkiye
4	ADB	Adnan Menderes Havalimanı	İzmir	Türkiye
5	AYT	Antalya Havalimanı	Antalya	Türkiye
6	TZX	Trabzon Havalimanı	Trabzon	Türkiye
7	BER	Berlin Brandenburg Havalimanı	Berlin	Almanya
8	AMS	Amsterdam Schiphol Havalimanı	Amsterdam	Hollanda
23	GZT	Gaziantep Havalimanı	Gaziantep	Türkiye
24	COV	Çukurova Uluslararası Havalimanı	Adana	Türkiye
25	DLM	Dalaman Havalimanı	Dalaman	Türkiye
26	BJV	Milas-Bodrum Havalimanı	Bodrum	Türkiye
27	LHR	Londra Heathrow Havalimanı	Londra	İngiltere
28	FRA	Frankfurt Havalimanı	Frankfurt	Almanya
29	CDG	Paris Charles de Gaulle Havalimanı	Paris	Fransa
\.


--
-- Data for Name: iocc_olay; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.iocc_olay (id, zaman, tur, sefer_id, aciklama) FROM stdin;
6	2026-12-20 15:32:19.938722	Rotar	1459	25 dk rötar kaydedildi (Hava trafiği yoğunluğu). Zincirleme etkilenen sefer: 1
7	2026-12-20 15:32:19.938722	Rotar	3383	40 dk rötar kaydedildi (Geç gelen aktarmalı yolcular). Zincirleme etkilenen sefer: 1
8	2026-12-20 15:32:19.938722	Izin Devri	3358	Elif Yurt izinli, 22.12 AK603, AK604 görevi Zafer Metin kişisine devredildi.
9	2026-12-20 15:32:19.938722	Izin Devri	3374	Elif Yurt izinli, 23.12 AK603, AK604 görevi Defne Sevim kişisine devredildi.
10	2026-12-20 15:53:52.389898	Rotar	1365	20 dk rötar kaydedildi (Operasyon Kontrol). Zincirleme etkilenen sefer: 0
11	2026-12-20 15:54:35.232826	Yedek Yok	1371	Emre Arslan için uygun nöbetçi bulunamadı (AK703, AK704)
12	2026-12-20 15:54:35.232826	Yedek Atandi	1371	Hande Durmaz yerine havalimanındaki nöbetçisi Mehmet Ünal atandı (Kabin Memuru). Neden: göreve hazırım bildirimi yapılmadı
13	2026-12-20 15:54:35.232826	Yedek Atandi	1371	Arda Pekcan yerine havalimanındaki nöbetçisi Burak Uçar atandı (Kabin Amiri). Neden: göreve hazırım bildirimi yapılmadı
14	2026-12-20 15:54:35.232826	Yedek Atandi	1372	Beril Oral yerine havalimanındaki nöbetçisi Deniz Aydın atandı (Kabin Memuru). Neden: göreve hazırım bildirimi yapılmadı
15	2026-12-20 15:54:35.232826	Yedek Yok	1372	Kuzey Taşkın için uygun nöbetçi bulunamadı (AK105, AK106)
16	2026-12-20 15:54:35.232826	Yedek Yok	1372	Defne Sevim için uygun nöbetçi bulunamadı (AK105, AK106)
17	2026-12-20 15:54:35.232826	Yedek Atandi	1371	Jale Sevim yerine havalimanındaki nöbetçisi Can Şahin atandı (Kabin Memuru). Neden: göreve hazırım bildirimi yapılmadı
18	2026-12-20 15:54:35.232826	Yedek Atandi	1372	Ilgaz Taşkın yerine havalimanındaki nöbetçisi Sibel Kaya atandı (Kabin Memuru). Neden: göreve hazırım bildirimi yapılmadı
19	2026-12-20 15:54:35.232826	Yedek Atandi	1371	Serkan Avcı yerine evdeki nöbetçisi Kerem Özdemir atandı (Birinci Subay). Neden: göreve hazırım bildirimi yapılmadı
20	2026-12-20 15:54:35.232826	Yedek Yok	1372	Bora Işık için uygun nöbetçi bulunamadı (AK105, AK106)
21	2026-12-20 15:54:35.232826	Yedek Yok	1372	Tolga Kara için uygun nöbetçi bulunamadı (AK105, AK106)
22	2026-12-20 15:54:35.232826	Yedek Yok	1371	Oya Işık için uygun nöbetçi bulunamadı (AK703, AK704)
23	2026-12-20 15:56:37.913571	Rotar	1370	120 dk rötar kaydedildi (hava muhallefeti). Zincirleme etkilenen sefer: 1
24	2026-12-20 16:00:31.098723	Ekip Degisimi	3327	Ebru Aksoy yerine Beril Oral (Kabin Memuru).
25	2026-12-20 16:10:40.877213	Rotar	1370	0 dk rötar kaydedildi (neden belirtilmedi). Zincirleme etkilenen sefer: 1
26	2026-12-20 20:17:50.875503	Rotar	1371	30 dk rötar kaydedildi (Operasyon Kontrol). Zincirleme etkilenen sefer: 1
27	2026-12-20 20:19:22.352723	Rotar	1378	120 dk rötar kaydedildi (hava muhalefeti). Zincirleme etkilenen sefer: 0
28	2026-12-22 15:49:48.638386	Yedek Atandi	1431	Pınar Gök yerine havalimanındaki nöbetçisi Ceyda Gündoğdu atandı (Kabin Memuru). Neden: göreve hazırım bildirimi yapılmadı
\.


--
-- Data for Name: izin; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.izin (id, calisan_id, tur, baslangic, bitis, durum, aciklama, talep_zamani, onaylayan_id) FROM stdin;
1	18	Yillik	2026-12-08	2026-12-14	Onaylandi	Aile ziyareti	2026-12-10 23:46:18.260993	3
2	24	Rapor	2026-12-09	2026-12-12	Onaylandi	Grip	2026-12-10 23:46:18.260993	4
6	9	Yillik	2026-11-20	2026-11-24	Onaylandi		2026-12-10 23:46:18.260993	7
7	35	Yillik	2026-11-28	2026-12-02	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	3
8	44	Yillik	2026-12-01	2026-12-05	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	3
9	53	Yillik	2026-12-04	2026-12-08	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	3
10	62	Yillik	2026-12-07	2026-12-11	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	3
11	71	Yillik	2026-12-10	2026-12-14	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
12	80	Yillik	2026-12-13	2026-12-17	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
13	89	Yillik	2026-12-16	2026-12-20	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
14	98	Yillik	2026-12-19	2026-12-23	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
15	107	Yillik	2026-12-22	2026-12-26	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
16	116	Yillik	2026-11-25	2026-11-29	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
17	125	Yillik	2026-11-28	2026-12-02	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
18	134	Yillik	2026-12-01	2026-12-05	Onaylandi	Planlı izin	2026-12-10 23:46:18.260993	4
4	20	Mazeret	2026-12-16	2026-12-16	Onaylandi	Taşınma	2026-12-10 23:46:18.260993	8
5	10	Yillik	2026-12-18	2026-12-20	Reddedildi	Düğün	2026-12-10 23:46:18.260993	8
3	16	Yillik	2026-12-22	2026-12-26	Onaylandi	Tatil	2026-12-10 23:46:18.260993	8
\.


--
-- Data for Name: kabin_memuru; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.kabin_memuru (calisan_id, rutbe, sertifika_bitis, diller) FROM stdin;
4	Kabin Amiri	2027-10-06	İngilizce, Almanca
19	Kabin Amiri	2027-06-08	İngilizce
20	Kabin Memuru	2027-07-18	İngilizce, Arapça
21	Kabin Memuru	2026-12-05	İngilizce
22	Kabin Memuru	2027-04-09	İngilizce, Rusça
23	Kabin Memuru	2027-01-04	İngilizce
24	Kabin Memuru	2028-01-14	İngilizce, Fransızca
67	Kabin Amiri	2027-03-31	İngilizce, Almanca
68	Kabin Amiri	2027-05-11	İngilizce, Arapça
69	Kabin Amiri	2027-06-21	İngilizce, Rusça
70	Kabin Amiri	2027-08-01	İngilizce
71	Kabin Amiri	2027-09-11	İngilizce, Almanca
72	Kabin Amiri	2027-10-22	İngilizce, Arapça
73	Kabin Amiri	2027-12-02	İngilizce, Rusça
74	Kabin Amiri	2028-01-12	İngilizce
75	Kabin Amiri	2027-01-18	İngilizce, Almanca
76	Kabin Amiri	2027-02-28	İngilizce, Arapça
77	Kabin Amiri	2027-04-10	İngilizce, Rusça
78	Kabin Amiri	2027-05-21	İngilizce
79	Kabin Amiri	2027-07-01	İngilizce, Almanca
80	Kabin Amiri	2027-08-11	İngilizce, Arapça
81	Kabin Amiri	2027-09-21	İngilizce, Rusça
82	Kabin Amiri	2027-11-01	İngilizce
83	Kabin Memuru	2027-12-12	İngilizce, Almanca
84	Kabin Memuru	2028-01-22	İngilizce, Arapça
85	Kabin Memuru	2027-01-28	İngilizce, Rusça
86	Kabin Memuru	2026-12-18	İngilizce
87	Kabin Memuru	2027-04-20	İngilizce, Almanca
88	Kabin Memuru	2027-05-31	İngilizce, Arapça
89	Kabin Memuru	2027-07-11	İngilizce, Rusça
90	Kabin Memuru	2027-08-21	İngilizce
91	Kabin Memuru	2027-10-01	İngilizce, Almanca
92	Kabin Memuru	2027-11-11	İngilizce, Arapça
93	Kabin Memuru	2027-12-22	İngilizce, Rusça
94	Kabin Memuru	2028-02-01	İngilizce
95	Kabin Memuru	2027-02-07	İngilizce, Almanca
96	Kabin Memuru	2027-03-20	İngilizce, Arapça
97	Kabin Memuru	2027-04-30	İngilizce, Rusça
98	Kabin Memuru	2027-06-10	İngilizce
99	Kabin Memuru	2027-07-21	İngilizce, Almanca
100	Kabin Memuru	2027-08-31	İngilizce, Arapça
101	Kabin Memuru	2027-10-11	İngilizce, Rusça
102	Kabin Memuru	2027-11-21	İngilizce
103	Kabin Memuru	2028-01-01	İngilizce, Almanca
104	Kabin Memuru	2028-02-11	İngilizce, Arapça
105	Kabin Memuru	2027-02-17	İngilizce, Rusça
106	Kabin Memuru	2027-03-30	İngilizce
107	Kabin Memuru	2027-05-10	İngilizce, Almanca
108	Kabin Memuru	2027-06-20	İngilizce, Arapça
109	Kabin Memuru	2027-07-31	İngilizce, Rusça
110	Kabin Memuru	2027-09-10	İngilizce
111	Kabin Memuru	2027-10-21	İngilizce, Almanca
112	Kabin Memuru	2027-12-01	İngilizce, Arapça
113	Kabin Memuru	2028-01-11	İngilizce, Rusça
114	Kabin Memuru	2027-01-17	İngilizce
115	Kabin Memuru	2027-02-27	İngilizce, Almanca
116	Kabin Memuru	2027-04-09	İngilizce, Arapça
117	Kabin Memuru	2027-05-20	İngilizce, Rusça
118	Kabin Memuru	2027-06-30	İngilizce
119	Kabin Memuru	2027-08-10	İngilizce, Almanca
120	Kabin Memuru	2027-09-20	İngilizce, Arapça
121	Kabin Memuru	2027-10-31	İngilizce, Rusça
122	Kabin Memuru	2027-12-11	İngilizce
123	Kabin Memuru	2028-01-21	İngilizce, Almanca
124	Kabin Memuru	2027-01-27	İngilizce, Arapça
125	Kabin Memuru	2027-03-09	İngilizce, Rusça
126	Kabin Memuru	2027-04-19	İngilizce
127	Kabin Memuru	2027-05-30	İngilizce, Almanca
128	Kabin Memuru	2027-07-10	İngilizce, Arapça
129	Kabin Memuru	2027-08-20	İngilizce, Rusça
130	Kabin Memuru	2027-09-30	İngilizce
131	Kabin Memuru	2027-11-10	İngilizce, Almanca
132	Kabin Memuru	2027-12-21	İngilizce, Arapça
133	Kabin Memuru	2028-01-31	İngilizce, Rusça
134	Kabin Memuru	2027-02-06	İngilizce
135	Kabin Memuru	2027-03-19	İngilizce, Almanca
136	Kabin Memuru	2027-04-29	İngilizce, Arapça
159	Kabin Memuru	2027-12-15	İngilizce,fransızca,kürtçe
464	Kabin Amiri	2027-11-30	İngilizce
465	Kabin Amiri	2027-11-30	İngilizce
466	Kabin Amiri	2027-11-30	İngilizce, Almanca
467	Kabin Amiri	2027-11-30	İngilizce
468	Kabin Amiri	2027-11-30	İngilizce
469	Kabin Amiri	2027-11-30	İngilizce, Almanca
470	Kabin Amiri	2027-11-30	İngilizce
471	Kabin Amiri	2027-11-30	İngilizce
472	Kabin Amiri	2027-11-30	İngilizce, Almanca
473	Kabin Amiri	2027-11-30	İngilizce
474	Kabin Amiri	2027-11-30	İngilizce
475	Kabin Amiri	2027-11-30	İngilizce, Almanca
476	Kabin Amiri	2027-11-30	İngilizce
477	Kabin Amiri	2027-11-30	İngilizce
478	Kabin Amiri	2027-11-30	İngilizce, Almanca
479	Kabin Amiri	2027-11-30	İngilizce
480	Kabin Memuru	2027-11-30	İngilizce
481	Kabin Memuru	2027-11-30	İngilizce, Almanca
482	Kabin Memuru	2027-11-30	İngilizce
483	Kabin Memuru	2027-11-30	İngilizce
484	Kabin Memuru	2027-11-30	İngilizce, Almanca
485	Kabin Memuru	2027-11-30	İngilizce
486	Kabin Memuru	2027-11-30	İngilizce
487	Kabin Memuru	2027-11-30	İngilizce, Almanca
488	Kabin Memuru	2027-11-30	İngilizce
489	Kabin Memuru	2027-11-30	İngilizce
490	Kabin Memuru	2027-11-30	İngilizce, Almanca
491	Kabin Memuru	2027-11-30	İngilizce
492	Kabin Memuru	2027-11-30	İngilizce
493	Kabin Memuru	2027-11-30	İngilizce, Almanca
494	Kabin Memuru	2027-11-30	İngilizce
495	Kabin Memuru	2027-11-30	İngilizce
496	Kabin Memuru	2027-11-30	İngilizce, Almanca
497	Kabin Memuru	2027-11-30	İngilizce
498	Kabin Memuru	2027-11-30	İngilizce
499	Kabin Memuru	2027-11-30	İngilizce, Almanca
500	Kabin Memuru	2027-11-30	İngilizce
501	Kabin Memuru	2027-11-30	İngilizce
502	Kabin Memuru	2027-11-30	İngilizce, Almanca
503	Kabin Memuru	2027-11-30	İngilizce
504	Kabin Memuru	2027-11-30	İngilizce
505	Kabin Memuru	2027-11-30	İngilizce, Almanca
506	Kabin Memuru	2027-11-30	İngilizce
507	Kabin Memuru	2027-11-30	İngilizce
508	Kabin Memuru	2027-11-30	İngilizce, Almanca
509	Kabin Memuru	2027-11-30	İngilizce
\.


--
-- Data for Name: kapi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.kapi (havalimani_id, kod, dis_hat) FROM stdin;
1	A1	f
1	A2	f
1	A3	f
1	A4	f
1	A5	f
1	A6	f
1	A7	f
1	A8	f
1	A9	f
1	A10	f
1	A11	f
1	A12	f
1	A13	f
1	A14	f
1	A15	f
1	A16	f
1	A17	f
1	A18	f
1	A19	f
1	A20	f
1	B1	f
1	B2	f
1	B3	f
1	B4	f
1	B5	f
1	B6	f
1	B7	f
1	B8	f
1	B9	f
1	B10	f
1	B11	f
1	B12	f
1	B13	f
1	B14	f
1	B15	f
1	B16	f
1	B17	f
1	B18	f
1	B19	f
1	B20	f
1	C1	t
1	C2	t
1	C3	t
1	C4	t
1	C5	t
1	C6	t
1	C7	t
1	C8	t
1	C9	t
1	C10	t
1	C11	t
1	C12	t
1	C13	t
1	C14	t
1	C15	t
1	C16	t
1	C17	t
1	C18	t
1	C19	t
1	C20	t
1	D1	t
1	D2	t
1	D3	t
1	D4	t
1	D5	t
1	D6	t
1	D7	t
1	D8	t
1	D9	t
1	D10	t
1	D11	t
1	D12	t
1	D13	t
1	D14	t
1	D15	t
1	D16	t
1	D17	t
1	D18	t
1	D19	t
1	D20	t
2	A1	f
2	A2	f
2	A3	f
2	A4	f
2	A5	f
2	A6	f
2	A7	f
2	A8	f
2	C1	t
2	C2	t
2	C3	t
2	C4	t
3	A1	f
3	A2	f
3	A3	f
3	A4	f
3	A5	f
3	A6	f
3	A7	f
3	A8	f
3	C1	t
3	C2	t
3	C3	t
3	C4	t
4	A1	f
4	A2	f
4	A3	f
4	A4	f
4	A5	f
4	A6	f
4	A7	f
4	A8	f
4	C1	t
4	C2	t
4	C3	t
4	C4	t
5	A1	f
5	A2	f
5	A3	f
5	A4	f
5	A5	f
5	A6	f
5	A7	f
5	A8	f
5	C1	t
5	C2	t
5	C3	t
5	C4	t
6	A1	f
6	A2	f
6	A3	f
6	A4	f
6	A5	f
6	A6	f
6	A7	f
6	A8	f
6	C1	t
6	C2	t
6	C3	t
6	C4	t
7	A1	f
7	A2	f
7	A3	f
7	A4	f
7	A5	f
7	A6	f
7	A7	f
7	A8	f
7	C1	t
7	C2	t
7	C3	t
7	C4	t
8	A1	f
8	A2	f
8	A3	f
8	A4	f
8	A5	f
8	A6	f
8	A7	f
8	A8	f
8	C1	t
8	C2	t
8	C3	t
8	C4	t
23	A1	f
23	A2	f
23	A3	f
23	A4	f
23	A5	f
23	A6	f
23	A7	f
23	A8	f
23	C1	t
23	C2	t
23	C3	t
23	C4	t
24	A1	f
24	A2	f
24	A3	f
24	A4	f
24	A5	f
24	A6	f
24	A7	f
24	A8	f
24	C1	t
24	C2	t
24	C3	t
24	C4	t
25	A1	f
25	A2	f
25	A3	f
25	A4	f
25	A5	f
25	A6	f
25	A7	f
25	A8	f
25	C1	t
25	C2	t
25	C3	t
25	C4	t
26	A1	f
26	A2	f
26	A3	f
26	A4	f
26	A5	f
26	A6	f
26	A7	f
26	A8	f
26	C1	t
26	C2	t
26	C3	t
26	C4	t
27	A1	f
27	A2	f
27	A3	f
27	A4	f
27	A5	f
27	A6	f
27	A7	f
27	A8	f
27	C1	t
27	C2	t
27	C3	t
27	C4	t
28	A1	f
28	A2	f
28	A3	f
28	A4	f
28	A5	f
28	A6	f
28	A7	f
28	A8	f
28	C1	t
28	C2	t
28	C3	t
28	C4	t
29	A1	f
29	A2	f
29	A3	f
29	A4	f
29	A5	f
29	A6	f
29	A7	f
29	A8	f
29	C1	t
29	C2	t
29	C3	t
29	C4	t
\.


--
-- Data for Name: kullanici; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.kullanici (id, calisan_id, kullanici_adi, sifre_hash, aktif) FROM stdin;
1	1	admin	$2a$08$PLoEZp6eRZ8hjbfMQ9NucuqI8o9BS3D5bYBHc/s1iHbXuOChFmacO	t
2	2	operasyon	$2a$08$l4F4a4WV78Skr5nVggdLJ.ok.FjVexhtXSmH1pG6FTmmNrSKjFroi	t
3	3	baspilot	$2a$08$UdC.KtsG0d0o55ZoQ1YRf.NQTsERKWt5zH1ki0qUXZBq3OCUw13xa	t
4	4	kabinsef	$2a$08$MGkEPLGgHMzhZKdqyHTPAeOvWpYB8FSOETAOjpVBA3LWeVxc6hlOe	t
5	5	bakimsef	$2a$08$7fFIUdg197Qd0wRRZijLfe4wyi6a5ptjroivgVXOyW3OIVx2doD5O	t
6	6	havalimanisef	$2a$08$VgRdUaF0O4Vqwh6w6CzE7ugvr4PsxGLxowEOREP7rkLLypBN4irz6	t
7	7	satissef	$2a$08$/raOOOobva85tAzLNLrj8eyD997iCtPjMHZMCg12P/16dTCawGkS2	t
8	8	iksef	$2a$08$XCjpQlLlpf0loAWsbgFNV.zOgEZjzMK/APkNQRKrvA/vIzzL8eqDO	t
9	9	ayse	$2a$08$IpXFMTGXwJPamP6m.oRwfuvxnEBrGcb1wctwzAHRuE3DX7rZq9E3u	t
10	10	mehmet	$2a$08$ZuN908nvuFsxqiKApVGWpeRieXLp4FqGyGFoD0Cg5hRuckBokaRiq	t
11	11	zeynep	$2a$08$cvtNRnrZR72UpOfsMcUPYOOG4DwhZXraosAD7y7RGFlAbrsh6K3di	t
12	12	eski	$2a$08$C.XCu0e1sCO48Ro//YKNye8jWroG1nMZfon9IgHAbOtc9yViUynte	t
13	13	emre	$2a$08$ByIbbWjrNy4niAKcxyS9Zuj2Ha/jDqXVXl6bPyTZYMTb2a7TVoIm6	t
14	14	ahmet.arslan	$2a$08$w0v/ksEMLlL5JMnxRPmkAOO6X3W69uYt32BaGvMLO7.0qSqbQlcme	t
15	16	elif.yurt	$2a$08$JL2ur9jy1FmI5ET9KLD.yeL5iWi6AtGdriqsLcWtEsk4Kp06bvVL.	t
16	19	seda.ay	$2a$08$wk1h.78mWsdiB58OgvkRWuJNq2xdAGmIAjRTQoHL4iP6PYhCPuxMq	t
17	20	pinar.gok	$2a$08$MwGL606oE7oU6Vs0AlAWBeVGOJr9ECdFJ0IyFZHs17LsCuoy.8GDa	t
18	25	yusuf	$2a$08$.Y19/mMjK7IhKwRc7EVh2usVo1pad6SgO3erpHWPJ4PY/20w0v94G	t
19	510	gelir	$2a$11$h/ocEcM.q70SofvMlWtU6uJenY/tnyiwJBdPOR/yti9H/wDbpiHV6	t
\.


--
-- Data for Name: otel; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.otel (havalimani_id, ad, adres, telefon) FROM stdin;
2	İstanbul Crew Hotel	İstanbul Havalimanı yanı, ekip girişi	+90 212 555 0102
3	Ankara Crew Hotel	Ankara Havalimanı yanı, ekip girişi	+90 212 555 0103
4	İzmir Crew Hotel	İzmir Havalimanı yanı, ekip girişi	+90 212 555 0104
5	Antalya Crew Hotel	Antalya Havalimanı yanı, ekip girişi	+90 212 555 0105
6	Trabzon Crew Hotel	Trabzon Havalimanı yanı, ekip girişi	+90 212 555 0106
7	Berlin Crew Hotel	Berlin Havalimanı yanı, ekip girişi	+90 212 555 0107
8	Amsterdam Crew Hotel	Amsterdam Havalimanı yanı, ekip girişi	+90 212 555 0108
23	Gaziantep Crew Hotel	Gaziantep Havalimanı yanı, ekip girişi	+90 212 555 0123
24	Adana Crew Hotel	Adana Havalimanı yanı, ekip girişi	+90 212 555 0124
25	Dalaman Crew Hotel	Dalaman Havalimanı yanı, ekip girişi	+90 212 555 0125
26	Bodrum Crew Hotel	Bodrum Havalimanı yanı, ekip girişi	+90 212 555 0126
27	Londra Crew Hotel	Londra Havalimanı yanı, ekip girişi	+90 212 555 0127
28	Frankfurt Crew Hotel	Frankfurt Havalimanı yanı, ekip girişi	+90 212 555 0128
29	Paris Crew Hotel	Paris Havalimanı yanı, ekip girişi	+90 212 555 0129
\.


--
-- Data for Name: pilot; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.pilot (calisan_id, rutbe, lisans_no, lisans_turu, saglik_rapor_bitis, son_egitim_tarihi, toplam_ucus_saati) FROM stdin;
3	Kaptan	TR-ATPL-1001	ATPL	2027-06-28	2026-10-11	12500.0
15	Kaptan	TR-ATPL-1003	ATPL	2026-11-30	2026-05-24	11000.0
16	Birinci Subay	TR-CPL-2001	CPL	2027-10-06	2026-11-10	2100.0
17	Birinci Subay	TR-CPL-2002	CPL	2026-12-30	2026-09-11	1800.0
18	Birinci Subay	TR-ATPL-2003	ATPL	2027-08-17	2026-10-31	3400.0
27	Birinci Subay	TR-CPL-2101	CPL	2027-03-18	2026-11-01	1411.0
28	Kaptan	TR-ATPL-1102	ATPL	2027-05-10	2026-10-03	6746.0
29	Birinci Subay	TR-CPL-2103	ATPL	2027-07-02	2026-09-04	1833.0
30	Kaptan	TR-ATPL-1104	ATPL	2027-08-24	2026-08-06	7492.0
31	Birinci Subay	TR-CPL-2105	CPL	2027-10-16	2026-07-08	2255.0
32	Kaptan	TR-ATPL-1106	ATPL	2027-12-08	2026-11-06	8238.0
33	Birinci Subay	TR-CPL-2107	ATPL	2026-12-22	2026-10-08	2677.0
34	Kaptan	TR-ATPL-1108	ATPL	2027-05-08	2026-09-09	8984.0
35	Birinci Subay	TR-CPL-2109	CPL	2027-06-30	2026-08-11	3099.0
36	Kaptan	TR-ATPL-1110	ATPL	2027-08-22	2026-07-13	9730.0
37	Birinci Subay	TR-CPL-2111	ATPL	2027-10-14	2026-11-11	3521.0
38	Kaptan	TR-ATPL-1112	ATPL	2027-12-06	2026-10-13	10476.0
39	Birinci Subay	TR-CPL-2113	CPL	2027-03-14	2026-09-14	3943.0
40	Kaptan	TR-ATPL-1114	ATPL	2027-05-06	2026-08-16	11222.0
41	Birinci Subay	TR-CPL-2115	ATPL	2027-06-28	2026-07-18	1365.0
42	Kaptan	TR-ATPL-1116	ATPL	2027-08-20	2026-11-16	11968.0
43	Birinci Subay	TR-CPL-2117	CPL	2027-10-12	2026-10-18	1787.0
44	Kaptan	TR-ATPL-1118	ATPL	2027-12-04	2026-09-19	12714.0
45	Birinci Subay	TR-CPL-2119	ATPL	2027-03-12	2026-08-21	2209.0
46	Kaptan	TR-ATPL-1120	ATPL	2027-05-04	2026-07-23	13460.0
47	Birinci Subay	TR-CPL-2121	CPL	2027-06-26	2026-11-21	2631.0
48	Kaptan	TR-ATPL-1122	ATPL	2027-08-18	2026-10-23	14206.0
49	Birinci Subay	TR-CPL-2123	ATPL	2027-10-10	2026-09-24	3053.0
50	Kaptan	TR-ATPL-1124	ATPL	2027-12-02	2026-08-26	14952.0
51	Birinci Subay	TR-CPL-2125	CPL	2027-03-10	2026-07-28	3475.0
52	Kaptan	TR-ATPL-1126	ATPL	2027-05-02	2026-11-26	6698.0
53	Birinci Subay	TR-CPL-2127	ATPL	2027-06-24	2026-10-28	3897.0
54	Kaptan	TR-ATPL-1128	ATPL	2027-08-16	2026-09-29	7444.0
55	Birinci Subay	TR-CPL-2129	CPL	2027-10-08	2026-08-31	1319.0
56	Kaptan	TR-ATPL-1130	ATPL	2027-11-30	2026-08-02	8190.0
57	Birinci Subay	TR-CPL-2131	ATPL	2027-03-08	2026-07-04	1741.0
58	Kaptan	TR-ATPL-1132	ATPL	2027-04-30	2026-11-02	8936.0
59	Birinci Subay	TR-CPL-2133	CPL	2027-06-22	2026-10-04	2163.0
60	Kaptan	TR-ATPL-1134	ATPL	2027-08-14	2026-09-05	9682.0
61	Birinci Subay	TR-CPL-2135	ATPL	2027-10-06	2026-08-07	2585.0
62	Kaptan	TR-ATPL-1136	ATPL	2027-11-28	2026-07-09	10428.0
63	Birinci Subay	TR-CPL-2137	CPL	2027-03-06	2026-11-07	3007.0
64	Kaptan	TR-ATPL-1138	ATPL	2027-04-28	2026-10-09	11174.0
65	Birinci Subay	TR-CPL-2139	ATPL	2027-06-20	2026-09-10	3429.0
66	Kaptan	TR-ATPL-1140	ATPL	2027-08-12	2026-08-12	11920.0
440	Kaptan	TR-ATPL-3001	ATPL	2027-09-30	2026-11-15	7200.0
441	Kaptan	TR-ATPL-3002	ATPL	2027-09-30	2026-11-15	7200.0
442	Kaptan	TR-ATPL-3003	ATPL	2027-09-30	2026-11-15	7200.0
443	Kaptan	TR-ATPL-3004	ATPL	2027-09-30	2026-11-15	7200.0
444	Kaptan	TR-ATPL-3005	ATPL	2027-09-30	2026-11-15	7200.0
445	Kaptan	TR-ATPL-3006	ATPL	2027-09-30	2026-11-15	7200.0
446	Kaptan	TR-ATPL-3007	ATPL	2027-09-30	2026-11-15	7200.0
447	Kaptan	TR-ATPL-3008	ATPL	2027-09-30	2026-11-15	7200.0
448	Kaptan	TR-ATPL-3009	ATPL	2027-09-30	2026-11-15	7200.0
449	Kaptan	TR-ATPL-3010	ATPL	2027-09-30	2026-11-15	7200.0
450	Kaptan	TR-ATPL-3011	ATPL	2027-09-30	2026-11-15	7200.0
451	Kaptan	TR-ATPL-3012	ATPL	2027-09-30	2026-11-15	7200.0
452	Kaptan	TR-ATPL-3013	ATPL	2027-09-30	2026-11-15	7200.0
453	Birinci Subay	TR-CPL-3014	CPL	2027-09-30	2026-11-15	1900.0
454	Birinci Subay	TR-CPL-3015	CPL	2027-09-30	2026-11-15	1900.0
455	Birinci Subay	TR-CPL-3016	CPL	2027-09-30	2026-11-15	1900.0
456	Birinci Subay	TR-CPL-3017	CPL	2027-09-30	2026-11-15	1900.0
457	Birinci Subay	TR-CPL-3018	CPL	2027-09-30	2026-11-15	1900.0
458	Birinci Subay	TR-CPL-3019	CPL	2027-09-30	2026-11-15	1900.0
459	Birinci Subay	TR-CPL-3020	CPL	2027-09-30	2026-11-15	1900.0
460	Birinci Subay	TR-CPL-3021	CPL	2027-09-30	2026-11-15	1900.0
461	Birinci Subay	TR-CPL-3022	CPL	2027-09-30	2026-11-15	1900.0
462	Birinci Subay	TR-CPL-3023	CPL	2027-09-30	2026-11-15	1900.0
463	Birinci Subay	TR-CPL-3024	CPL	2027-09-30	2026-11-15	1900.0
14	Kaptan	TR-ATPL-1002	ATPL	2027-01-15	2026-09-01	9800.0
511	Kaptan	TR-ATPL-2101	ATPL	2027-09-30	2026-11-15	9800.0
512	Birinci Subay	TR-CPL-3104	CPL	2027-09-30	2026-11-15	1600.0
513	Birinci Subay	TR-CPL-3102	CPL	2027-09-30	2026-11-15	1750.0
514	Kaptan	TR-ATPL-2102	ATPL	2027-09-30	2026-11-15	8600.0
515	Birinci Subay	TR-CPL-3101	CPL	2027-09-30	2026-11-15	2100.0
516	Birinci Subay	TR-CPL-3103	CPL	2027-09-30	2026-11-15	2400.0
\.


--
-- Data for Name: pilot_tip_yetkisi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.pilot_tip_yetkisi (pilot_id, model_id) FROM stdin;
3	1
3	2
3	3
14	1
14	2
15	3
16	1
16	2
17	3
17	4
18	4
18	1
18	2
27	1
27	2
28	1
28	2
29	1
29	2
30	1
30	2
31	1
31	2
32	1
32	2
33	1
33	2
34	1
34	2
35	1
35	2
36	1
36	2
37	1
37	2
38	1
38	2
39	1
39	2
40	1
40	2
41	1
41	2
42	1
42	2
43	1
43	2
44	1
44	2
45	3
46	3
47	3
48	3
49	3
50	3
51	3
52	3
53	3
54	3
55	3
56	3
57	3
58	3
59	3
60	3
61	4
62	4
63	4
64	4
65	4
66	4
440	1
440	2
441	1
441	2
442	1
442	2
443	1
443	2
444	1
444	2
445	3
446	3
447	3
448	3
449	4
450	4
451	4
452	4
453	1
453	2
454	1
454	2
455	1
455	2
456	1
456	2
457	1
457	2
458	3
459	3
460	3
461	3
462	4
463	4
511	1
511	2
512	1
512	2
513	1
513	2
514	1
514	2
515	1
515	2
516	1
516	2
\.


--
-- Data for Name: rotar_maliyet; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.rotar_maliyet (kalem, tutar, aciklama) FROM stdin;
Otel	2500.00	Aynı gün alternatif uçuş yoksa yolcu başı bir gece konaklama
Ikram	400.00	2 saati aşan bekleyişte yolcu başı yemek
Tazminat Ic Hat	3700.00	SHY-Yolcu: iç hat 100 EUR karşılığı
Tazminat Dis Hat	9250.00	SHY-Yolcu: dış hat 250 EUR karşılığı
Asgari Aktarma Suresi	60.00	Dakika: aktarma için gereken en kısa süre
\.


--
-- Data for Name: sefer; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.sefer (id, sefer_no, program_id, kalkis_id, varis_id, ucak_id, kalkis_zamani, sure_dakika, kapi, fiyat, business_fiyat, durum, gecikme_dakika, rotar_kodu, rotar_aciklama, gercek_kalkis, gercek_inis, varis_kapi) FROM stdin;
3101	AK709	63	1	29	20	2026-12-06 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-06 09:00:00	2026-12-06 12:35:00	\N
3102	AK603	64	1	24	20	2026-12-06 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-06 19:30:00	2026-12-06 21:05:00	\N
3103	AK604	65	24	1	20	2026-12-06 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-06 21:50:00	2026-12-06 23:25:00	\N
3104	AK710	66	29	1	20	2026-12-06 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-06 14:00:00	2026-12-06 17:30:00	\N
3105	AK707	67	1	28	21	2026-12-06 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-06 14:00:00	2026-12-06 17:05:00	\N
3106	AK601	68	1	23	21	2026-12-06 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-06 07:45:00	2026-12-06 09:20:00	\N
3107	AK602	69	23	1	21	2026-12-06 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-06 10:10:00	2026-12-06 11:45:00	\N
3108	AK708	70	28	1	21	2026-12-06 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-06 18:30:00	2026-12-06 21:30:00	\N
3109	AK705	71	1	27	22	2026-12-06 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-06 08:30:00	2026-12-06 12:30:00	\N
3110	AK706	72	27	1	22	2026-12-06 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-06 14:30:00	2026-12-06 18:25:00	\N
3111	AK803	73	1	26	24	2026-12-06 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-06 14:15:00	2026-12-06 15:30:00	\N
3112	AK801	74	1	25	24	2026-12-06 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-06 08:45:00	2026-12-06 10:00:00	\N
3113	AK802	75	25	1	24	2026-12-06 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-06 10:50:00	2026-12-06 12:05:00	\N
3114	AK804	76	26	1	24	2026-12-06 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-06 16:20:00	2026-12-06 17:35:00	\N
3115	AK405	77	2	3	25	2026-12-06 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-06 09:00:00	2026-12-06 10:15:00	\N
3116	AK406	78	3	2	25	2026-12-06 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-06 11:00:00	2026-12-06 12:15:00	\N
3117	AK709	63	1	29	20	2026-12-07 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-07 09:00:00	2026-12-07 12:35:00	\N
3118	AK603	64	1	24	20	2026-12-07 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-07 19:30:00	2026-12-07 21:05:00	\N
3119	AK604	65	24	1	20	2026-12-07 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-07 21:50:00	2026-12-07 23:25:00	\N
3120	AK710	66	29	1	20	2026-12-07 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-07 14:00:00	2026-12-07 17:30:00	\N
3121	AK707	67	1	28	21	2026-12-07 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-07 14:00:00	2026-12-07 17:05:00	\N
3122	AK601	68	1	23	21	2026-12-07 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-07 07:45:00	2026-12-07 09:20:00	\N
3123	AK602	69	23	1	21	2026-12-07 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-07 10:10:00	2026-12-07 11:45:00	\N
3124	AK708	70	28	1	21	2026-12-07 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-07 18:30:00	2026-12-07 21:30:00	\N
3125	AK705	71	1	27	22	2026-12-07 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-07 08:30:00	2026-12-07 12:30:00	\N
3126	AK706	72	27	1	22	2026-12-07 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-07 14:30:00	2026-12-07 18:25:00	\N
3127	AK803	73	1	26	24	2026-12-07 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-07 14:15:00	2026-12-07 15:30:00	\N
3128	AK801	74	1	25	24	2026-12-07 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-07 08:45:00	2026-12-07 10:00:00	\N
3129	AK802	75	25	1	24	2026-12-07 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-07 10:50:00	2026-12-07 12:05:00	\N
3130	AK804	76	26	1	24	2026-12-07 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-07 16:20:00	2026-12-07 17:35:00	\N
3131	AK405	77	2	3	25	2026-12-07 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-07 09:00:00	2026-12-07 10:15:00	\N
3132	AK406	78	3	2	25	2026-12-07 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-07 11:00:00	2026-12-07 12:15:00	\N
3133	AK709	63	1	29	20	2026-12-08 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-08 09:00:00	2026-12-08 12:35:00	\N
3134	AK603	64	1	24	20	2026-12-08 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-08 19:30:00	2026-12-08 21:05:00	\N
3135	AK604	65	24	1	20	2026-12-08 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-08 21:50:00	2026-12-08 23:25:00	\N
3136	AK710	66	29	1	20	2026-12-08 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-08 14:00:00	2026-12-08 17:30:00	\N
3137	AK707	67	1	28	21	2026-12-08 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-08 14:00:00	2026-12-08 17:05:00	\N
3138	AK601	68	1	23	21	2026-12-08 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-08 07:45:00	2026-12-08 09:20:00	\N
3139	AK602	69	23	1	21	2026-12-08 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-08 10:10:00	2026-12-08 11:45:00	\N
3140	AK708	70	28	1	21	2026-12-08 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-08 18:30:00	2026-12-08 21:30:00	\N
3141	AK705	71	1	27	22	2026-12-08 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-08 08:30:00	2026-12-08 12:30:00	\N
3142	AK706	72	27	1	22	2026-12-08 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-08 14:30:00	2026-12-08 18:25:00	\N
3143	AK803	73	1	26	24	2026-12-08 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-08 14:15:00	2026-12-08 15:30:00	\N
3144	AK801	74	1	25	24	2026-12-08 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-08 08:45:00	2026-12-08 10:00:00	\N
3145	AK802	75	25	1	24	2026-12-08 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-08 10:50:00	2026-12-08 12:05:00	\N
3146	AK804	76	26	1	24	2026-12-08 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-08 16:20:00	2026-12-08 17:35:00	\N
3147	AK405	77	2	3	25	2026-12-08 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-08 09:00:00	2026-12-08 10:15:00	\N
3148	AK406	78	3	2	25	2026-12-08 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-08 11:00:00	2026-12-08 12:15:00	\N
3149	AK709	63	1	29	20	2026-12-09 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-09 09:00:00	2026-12-09 12:35:00	\N
3150	AK603	64	1	24	20	2026-12-09 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-09 19:30:00	2026-12-09 21:05:00	\N
3151	AK604	65	24	1	20	2026-12-09 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-09 21:50:00	2026-12-09 23:25:00	\N
3152	AK710	66	29	1	20	2026-12-09 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-09 14:00:00	2026-12-09 17:30:00	\N
3153	AK707	67	1	28	21	2026-12-09 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-09 14:00:00	2026-12-09 17:05:00	\N
3154	AK601	68	1	23	21	2026-12-09 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-09 07:45:00	2026-12-09 09:20:00	\N
3155	AK602	69	23	1	21	2026-12-09 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-09 10:10:00	2026-12-09 11:45:00	\N
3156	AK708	70	28	1	21	2026-12-09 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-09 18:30:00	2026-12-09 21:30:00	\N
3157	AK705	71	1	27	22	2026-12-09 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-09 08:30:00	2026-12-09 12:30:00	\N
3158	AK706	72	27	1	22	2026-12-09 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-09 14:30:00	2026-12-09 18:25:00	\N
3159	AK803	73	1	26	24	2026-12-09 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-09 14:15:00	2026-12-09 15:30:00	\N
3160	AK801	74	1	25	24	2026-12-09 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-09 08:45:00	2026-12-09 10:00:00	\N
3161	AK802	75	25	1	24	2026-12-09 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-09 10:50:00	2026-12-09 12:05:00	\N
3162	AK804	76	26	1	24	2026-12-09 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-09 16:20:00	2026-12-09 17:35:00	\N
3163	AK405	77	2	3	25	2026-12-09 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-09 09:00:00	2026-12-09 10:15:00	\N
3164	AK406	78	3	2	25	2026-12-09 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-09 11:00:00	2026-12-09 12:15:00	\N
3165	AK709	63	1	29	20	2026-12-10 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-10 09:00:00	2026-12-10 12:35:00	\N
3166	AK603	64	1	24	20	2026-12-10 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-10 19:30:00	2026-12-10 21:05:00	\N
3167	AK604	65	24	1	20	2026-12-10 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-10 21:50:00	2026-12-10 23:25:00	\N
3168	AK710	66	29	1	20	2026-12-10 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-10 14:00:00	2026-12-10 17:30:00	\N
3169	AK707	67	1	28	21	2026-12-10 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-10 14:00:00	2026-12-10 17:05:00	\N
3170	AK601	68	1	23	21	2026-12-10 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-10 07:45:00	2026-12-10 09:20:00	\N
3171	AK602	69	23	1	21	2026-12-10 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-10 10:10:00	2026-12-10 11:45:00	\N
3172	AK708	70	28	1	21	2026-12-10 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-10 18:30:00	2026-12-10 21:30:00	\N
3173	AK705	71	1	27	22	2026-12-10 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-10 08:30:00	2026-12-10 12:30:00	\N
3174	AK706	72	27	1	22	2026-12-10 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-10 14:30:00	2026-12-10 18:25:00	\N
3175	AK803	73	1	26	24	2026-12-10 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-10 14:15:00	2026-12-10 15:30:00	\N
3176	AK801	74	1	25	24	2026-12-10 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-10 08:45:00	2026-12-10 10:00:00	\N
3177	AK802	75	25	1	24	2026-12-10 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-10 10:50:00	2026-12-10 12:05:00	\N
3178	AK804	76	26	1	24	2026-12-10 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-10 16:20:00	2026-12-10 17:35:00	\N
3179	AK405	77	2	3	25	2026-12-10 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-10 09:00:00	2026-12-10 10:15:00	\N
3180	AK406	78	3	2	25	2026-12-10 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-10 11:00:00	2026-12-10 12:15:00	\N
3181	AK709	63	1	29	20	2026-12-11 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-11 09:00:00	2026-12-11 12:35:00	\N
3182	AK603	64	1	24	20	2026-12-11 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-11 19:30:00	2026-12-11 21:05:00	\N
3183	AK604	65	24	1	20	2026-12-11 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-11 21:50:00	2026-12-11 23:25:00	\N
3184	AK710	66	29	1	20	2026-12-11 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-11 14:00:00	2026-12-11 17:30:00	\N
3185	AK707	67	1	28	21	2026-12-11 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-11 14:00:00	2026-12-11 17:05:00	\N
3186	AK601	68	1	23	21	2026-12-11 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-11 07:45:00	2026-12-11 09:20:00	\N
3187	AK602	69	23	1	21	2026-12-11 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-11 10:10:00	2026-12-11 11:45:00	\N
3188	AK708	70	28	1	21	2026-12-11 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-11 18:30:00	2026-12-11 21:30:00	\N
3189	AK705	71	1	27	22	2026-12-11 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-11 08:30:00	2026-12-11 12:30:00	\N
3190	AK706	72	27	1	22	2026-12-11 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-11 14:30:00	2026-12-11 18:25:00	\N
3191	AK803	73	1	26	24	2026-12-11 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-11 14:15:00	2026-12-11 15:30:00	\N
3192	AK801	74	1	25	24	2026-12-11 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-11 08:45:00	2026-12-11 10:00:00	\N
3193	AK802	75	25	1	24	2026-12-11 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-11 10:50:00	2026-12-11 12:05:00	\N
3194	AK804	76	26	1	24	2026-12-11 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-11 16:20:00	2026-12-11 17:35:00	\N
3195	AK405	77	2	3	25	2026-12-11 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-11 09:00:00	2026-12-11 10:15:00	\N
3196	AK406	78	3	2	25	2026-12-11 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-11 11:00:00	2026-12-11 12:15:00	\N
3197	AK709	63	1	29	20	2026-12-12 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-12 09:00:00	2026-12-12 12:35:00	\N
3198	AK603	64	1	24	20	2026-12-12 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-12 19:30:00	2026-12-12 21:05:00	\N
3199	AK604	65	24	1	20	2026-12-12 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-12 21:50:00	2026-12-12 23:25:00	\N
3200	AK710	66	29	1	20	2026-12-12 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-12 14:00:00	2026-12-12 17:30:00	\N
3201	AK707	67	1	28	21	2026-12-12 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-12 14:00:00	2026-12-12 17:05:00	\N
3202	AK601	68	1	23	21	2026-12-12 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-12 07:45:00	2026-12-12 09:20:00	\N
3203	AK602	69	23	1	21	2026-12-12 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-12 10:10:00	2026-12-12 11:45:00	\N
3204	AK708	70	28	1	21	2026-12-12 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-12 18:30:00	2026-12-12 21:30:00	\N
3205	AK705	71	1	27	22	2026-12-12 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-12 08:30:00	2026-12-12 12:30:00	\N
3206	AK706	72	27	1	22	2026-12-12 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-12 14:30:00	2026-12-12 18:25:00	\N
3207	AK803	73	1	26	24	2026-12-12 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-12 14:15:00	2026-12-12 15:30:00	\N
3208	AK801	74	1	25	24	2026-12-12 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-12 08:45:00	2026-12-12 10:00:00	\N
3209	AK802	75	25	1	24	2026-12-12 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-12 10:50:00	2026-12-12 12:05:00	\N
3210	AK804	76	26	1	24	2026-12-12 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-12 16:20:00	2026-12-12 17:35:00	\N
3211	AK405	77	2	3	25	2026-12-12 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-12 09:00:00	2026-12-12 10:15:00	\N
3212	AK406	78	3	2	25	2026-12-12 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-12 11:00:00	2026-12-12 12:15:00	\N
3213	AK709	63	1	29	20	2026-12-13 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-13 09:00:00	2026-12-13 12:35:00	\N
3214	AK603	64	1	24	20	2026-12-13 19:30:00	95	A12	1600.00	3900.00	Indi	0	\N		2026-12-13 19:30:00	2026-12-13 21:05:00	\N
1922	AK101	1	1	3	1	2027-01-08 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
3216	AK710	66	29	1	20	2026-12-13 14:00:00	210	C14	4200.00	9900.00	Indi	0	\N		2026-12-13 14:00:00	2026-12-13 17:30:00	\N
3217	AK707	67	1	28	21	2026-12-13 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-13 14:00:00	2026-12-13 17:05:00	\N
3218	AK601	68	1	23	21	2026-12-13 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-13 07:45:00	2026-12-13 09:20:00	\N
3219	AK602	69	23	1	21	2026-12-13 10:10:00	95	B17	1650.00	4000.00	Indi	0	\N		2026-12-13 10:10:00	2026-12-13 11:45:00	\N
3220	AK708	70	28	1	21	2026-12-13 18:30:00	180	C18	3900.00	9500.00	Indi	0	\N		2026-12-13 18:30:00	2026-12-13 21:30:00	\N
3221	AK705	71	1	27	22	2026-12-13 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-13 08:30:00	2026-12-13 12:30:00	\N
3222	AK706	72	27	1	22	2026-12-13 14:30:00	235	A2	4900.00	11500.00	Indi	0	\N		2026-12-13 14:30:00	2026-12-13 18:25:00	\N
3223	AK803	73	1	26	24	2026-12-13 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-13 14:15:00	2026-12-13 15:30:00	\N
3224	AK801	74	1	25	24	2026-12-13 08:45:00	75	C4	1500.00	3700.00	Indi	0	\N		2026-12-13 08:45:00	2026-12-13 10:00:00	\N
3225	AK802	75	25	1	24	2026-12-13 10:50:00	75	D5	1500.00	3700.00	Indi	0	\N		2026-12-13 10:50:00	2026-12-13 12:05:00	\N
3226	AK804	76	26	1	24	2026-12-13 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-13 16:20:00	2026-12-13 17:35:00	\N
3227	AK405	77	2	3	25	2026-12-13 09:00:00	75	B7	1250.00	1250.00	Indi	0	\N		2026-12-13 09:00:00	2026-12-13 10:15:00	\N
3228	AK406	78	3	2	25	2026-12-13 11:00:00	75	C8	1250.00	1250.00	Indi	0	\N		2026-12-13 11:00:00	2026-12-13 12:15:00	\N
1952	AK101	1	1	3	1	2027-01-09 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
3323	AK405	77	2	3	25	2026-12-19 09:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-19 09:00:00	2026-12-19 10:15:00	A1
1334	AK104	4	3	1	1	2026-12-19 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-19 12:50:00	2026-12-19 14:00:00	A1
1332	AK103	3	1	3	1	2026-12-19 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-19 11:00:00	2026-12-19 12:10:00	A1
1346	AK106	6	3	1	1	2026-12-19 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-19 19:00:00	2026-12-19 20:10:00	A1
1341	AK105	5	1	3	1	2026-12-19 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-19 17:00:00	2026-12-19 18:10:00	A1
1347	AK205	11	1	4	2	2026-12-19 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-19 19:30:00	2026-12-19 20:35:00	A1
1345	AK505	25	1	5	6	2026-12-19 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-19 18:00:00	2026-12-19 19:15:00	A1
1344	AK404	20	6	1	4	2026-12-19 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-19 17:25:00	2026-12-19 19:05:00	A1
1340	AK403	19	1	6	4	2026-12-19 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-19 15:00:00	2026-12-19 16:35:00	A1
3311	AK604	65	24	1	20	2026-12-19 21:50:00	95	A1	1600.00	3900.00	Indi	0	\N		2026-12-19 21:50:00	2026-12-19 23:25:00	A1
3310	AK603	64	1	24	20	2026-12-19 19:30:00	95	C1	1600.00	3900.00	Indi	0	\N		2026-12-19 19:30:00	2026-12-19 21:05:00	A1
3322	AK804	76	26	1	24	2026-12-19 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-19 16:20:00	2026-12-19 17:35:00	A1
3319	AK803	73	1	26	24	2026-12-19 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-19 14:15:00	2026-12-19 15:30:00	A6
1622	AK101	1	1	3	1	2026-12-29 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1652	AK101	1	1	3	1	2026-12-30 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1682	AK101	1	1	3	1	2026-12-31 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1712	AK101	1	1	3	1	2027-01-01 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1742	AK101	1	1	3	1	2027-01-02 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1327	AK102	2	3	1	1	2026-12-19 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-19 08:50:00	2026-12-19 10:00:00	A10
1322	AK101	1	1	3	1	2026-12-19 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-19 07:00:00	2026-12-19 08:10:00	A1
3324	AK406	78	3	2	25	2026-12-19 11:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-19 11:00:00	2026-12-19 12:15:00	A1
1251	AK105	5	1	3	1	2026-12-16 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-16 17:00:00	2026-12-16 18:10:00	A1
1267	AK102	2	3	1	1	2026-12-17 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-17 08:50:00	2026-12-17 10:00:00	A10
1262	AK101	1	1	3	1	2026-12-17 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-17 07:00:00	2026-12-17 08:10:00	A1
1772	AK101	1	1	3	1	2027-01-03 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1802	AK101	1	1	3	1	2027-01-04 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1832	AK101	1	1	3	1	2027-01-05 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1892	AK101	1	1	3	1	2027-01-07 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1627	AK102	2	3	1	1	2026-12-29 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3484	AK406	78	3	2	25	2026-12-29 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3483	AK405	77	2	3	25	2026-12-29 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1634	AK104	4	3	1	1	2026-12-29 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1632	AK103	3	1	3	1	2026-12-29 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1646	AK106	6	3	1	1	2026-12-29 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1641	AK105	5	1	3	1	2026-12-29 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1657	AK102	2	3	1	1	2026-12-30 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3500	AK406	78	3	2	25	2026-12-30 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3499	AK405	77	2	3	25	2026-12-30 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1664	AK104	4	3	1	1	2026-12-30 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1662	AK103	3	1	3	1	2026-12-30 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1676	AK106	6	3	1	1	2026-12-30 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1671	AK105	5	1	3	1	2026-12-30 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1687	AK102	2	3	1	1	2026-12-31 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3516	AK406	78	3	2	25	2026-12-31 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3515	AK405	77	2	3	25	2026-12-31 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1694	AK104	4	3	1	1	2026-12-31 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1692	AK103	3	1	3	1	2026-12-31 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1706	AK106	6	3	1	1	2026-12-31 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1702	AK105	5	1	3	1	2026-12-31 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1717	AK102	2	3	1	1	2027-01-01 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3532	AK406	78	3	2	25	2027-01-01 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3531	AK405	77	2	3	25	2027-01-01 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1724	AK104	4	3	1	1	2027-01-01 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1722	AK103	3	1	3	1	2027-01-01 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1736	AK106	6	3	1	1	2027-01-01 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1732	AK105	5	1	3	1	2027-01-01 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1747	AK102	2	3	1	1	2027-01-02 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3548	AK406	78	3	2	25	2027-01-02 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3547	AK405	77	2	3	25	2027-01-02 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1754	AK104	4	3	1	1	2027-01-02 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1752	AK103	3	1	3	1	2027-01-02 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1766	AK106	6	3	1	1	2027-01-02 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1761	AK105	5	1	3	1	2027-01-02 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1791	AK105	5	1	3	1	2027-01-03 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1807	AK102	2	3	1	1	2027-01-04 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3580	AK406	78	3	2	25	2027-01-04 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3579	AK405	77	2	3	25	2027-01-04 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1814	AK104	4	3	1	1	2027-01-04 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1812	AK103	3	1	3	1	2027-01-04 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1826	AK106	6	3	1	1	2027-01-04 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1821	AK105	5	1	3	1	2027-01-04 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1837	AK102	2	3	1	1	2027-01-05 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3596	AK406	78	3	2	25	2027-01-05 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3595	AK405	77	2	3	25	2027-01-05 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1844	AK104	4	3	1	1	2027-01-05 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1842	AK103	3	1	3	1	2027-01-05 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1856	AK106	6	3	1	1	2027-01-05 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1882	AK105	5	1	3	1	2027-01-06 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1897	AK102	2	3	1	1	2027-01-07 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3628	AK406	78	3	2	25	2027-01-07 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1862	AK101	1	1	3	1	2027-01-06 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1851	AK105	5	1	3	1	2027-01-05 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1867	AK102	2	3	1	1	2027-01-06 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3612	AK406	78	3	2	25	2027-01-06 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3611	AK405	77	2	3	25	2027-01-06 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1874	AK104	4	3	1	1	2027-01-06 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1872	AK103	3	1	3	1	2027-01-06 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1886	AK106	6	3	1	1	2027-01-06 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3627	AK405	77	2	3	25	2027-01-07 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1904	AK104	4	3	1	1	2027-01-07 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1902	AK103	3	1	3	1	2027-01-07 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1916	AK106	6	3	1	1	2027-01-07 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1912	AK105	5	1	3	1	2027-01-07 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1927	AK102	2	3	1	1	2027-01-08 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3644	AK406	78	3	2	25	2027-01-08 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3643	AK405	77	2	3	25	2027-01-08 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1934	AK104	4	3	1	1	2027-01-08 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1932	AK103	3	1	3	1	2027-01-08 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1946	AK106	6	3	1	1	2027-01-08 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1941	AK105	5	1	3	1	2027-01-08 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1957	AK102	2	3	1	1	2027-01-09 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3660	AK406	78	3	2	25	2027-01-09 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3659	AK405	77	2	3	25	2027-01-09 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1964	AK104	4	3	1	1	2027-01-09 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1962	AK103	3	1	3	1	2027-01-09 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1976	AK106	6	3	1	1	2027-01-09 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1971	AK105	5	1	3	1	2027-01-09 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1319	AK206	12	4	1	2	2026-12-18 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-18 21:20:00	2026-12-18 22:25:00	A1
1329	AK202	8	4	1	2	2026-12-19 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-19 09:20:00	2026-12-19 10:25:00	A1
1323	AK201	7	1	4	2	2026-12-19 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-19 07:30:00	2026-12-19 08:35:00	A1
1337	AK504	24	4	1	6	2026-12-19 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-19 13:50:00	2026-12-19 14:55:00	A1
1333	AK503	23	1	4	6	2026-12-19 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-19 12:00:00	2026-12-19 13:05:00	A1
1338	AK204	10	4	1	2	2026-12-19 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-19 14:50:00	2026-12-19 15:55:00	A1
1335	AK203	9	1	4	2	2026-12-19 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-19 13:00:00	2026-12-19 14:05:00	A1
1349	AK206	12	4	1	2	2026-12-19 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-19 21:20:00	2026-12-19 22:25:00	A1
1629	AK202	8	4	1	2	2026-12-29 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1623	AK201	7	1	4	2	2026-12-29 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1637	AK504	24	4	1	6	2026-12-29 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1633	AK503	23	1	4	6	2026-12-29 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1638	AK204	10	4	1	2	2026-12-29 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1636	AK203	9	1	4	2	2026-12-29 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1649	AK206	12	4	1	2	2026-12-29 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1647	AK205	11	1	4	2	2026-12-29 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1659	AK202	8	4	1	2	2026-12-30 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1653	AK201	7	1	4	2	2026-12-30 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1667	AK504	24	4	1	6	2026-12-30 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1663	AK503	23	1	4	6	2026-12-30 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1668	AK204	10	4	1	2	2026-12-30 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1665	AK203	9	1	4	2	2026-12-30 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1679	AK206	12	4	1	2	2026-12-30 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1677	AK205	11	1	4	2	2026-12-30 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1689	AK202	8	4	1	2	2026-12-31 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1683	AK201	7	1	4	2	2026-12-31 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1697	AK504	24	4	1	6	2026-12-31 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1693	AK503	23	1	4	6	2026-12-31 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1698	AK204	10	4	1	2	2026-12-31 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1695	AK203	9	1	4	2	2026-12-31 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1709	AK206	12	4	1	2	2026-12-31 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1707	AK205	11	1	4	2	2026-12-31 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1719	AK202	8	4	1	2	2027-01-01 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1713	AK201	7	1	4	2	2027-01-01 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1727	AK504	24	4	1	6	2027-01-01 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1723	AK503	23	1	4	6	2027-01-01 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1728	AK204	10	4	1	2	2027-01-01 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1725	AK203	9	1	4	2	2027-01-01 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1739	AK206	12	4	1	2	2027-01-01 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1737	AK205	11	1	4	2	2027-01-01 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1749	AK202	8	4	1	2	2027-01-02 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1743	AK201	7	1	4	2	2027-01-02 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1757	AK504	24	4	1	6	2027-01-02 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1753	AK503	23	1	4	6	2027-01-02 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1758	AK204	10	4	1	2	2027-01-02 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1756	AK203	9	1	4	2	2027-01-02 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1769	AK206	12	4	1	2	2027-01-02 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1767	AK205	11	1	4	2	2027-01-02 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1779	AK202	8	4	1	2	2027-01-03 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1773	AK201	7	1	4	2	2027-01-03 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1787	AK504	24	4	1	6	2027-01-03 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1783	AK503	23	1	4	6	2027-01-03 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1788	AK204	10	4	1	2	2027-01-03 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1785	AK203	9	1	4	2	2027-01-03 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1799	AK206	12	4	1	2	2027-01-03 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1797	AK205	11	1	4	2	2027-01-03 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1809	AK202	8	4	1	2	2027-01-04 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1803	AK201	7	1	4	2	2027-01-04 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1817	AK504	24	4	1	6	2027-01-04 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1813	AK503	23	1	4	6	2027-01-04 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1818	AK204	10	4	1	2	2027-01-04 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1816	AK203	9	1	4	2	2027-01-04 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1829	AK206	12	4	1	2	2027-01-04 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1827	AK205	11	1	4	2	2027-01-04 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1839	AK202	8	4	1	2	2027-01-05 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1833	AK201	7	1	4	2	2027-01-05 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1847	AK504	24	4	1	6	2027-01-05 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1843	AK503	23	1	4	6	2027-01-05 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1848	AK204	10	4	1	2	2027-01-05 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1846	AK203	9	1	4	2	2027-01-05 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1859	AK206	12	4	1	2	2027-01-05 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1857	AK205	11	1	4	2	2027-01-05 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1869	AK202	8	4	1	2	2027-01-06 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1863	AK201	7	1	4	2	2027-01-06 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1877	AK504	24	4	1	6	2027-01-06 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1873	AK503	23	1	4	6	2027-01-06 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1878	AK204	10	4	1	2	2027-01-06 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1875	AK203	9	1	4	2	2027-01-06 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1889	AK206	12	4	1	2	2027-01-06 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1887	AK205	11	1	4	2	2027-01-06 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1899	AK202	8	4	1	2	2027-01-07 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1893	AK201	7	1	4	2	2027-01-07 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1907	AK504	24	4	1	6	2027-01-07 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1903	AK503	23	1	4	6	2027-01-07 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1908	AK204	10	4	1	2	2027-01-07 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1906	AK203	9	1	4	2	2027-01-07 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1919	AK206	12	4	1	2	2027-01-07 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1917	AK205	11	1	4	2	2027-01-07 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1929	AK202	8	4	1	2	2027-01-08 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1923	AK201	7	1	4	2	2027-01-08 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1937	AK504	24	4	1	6	2027-01-08 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1933	AK503	23	1	4	6	2027-01-08 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1938	AK204	10	4	1	2	2027-01-08 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1936	AK203	9	1	4	2	2027-01-08 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1949	AK206	12	4	1	2	2027-01-08 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1947	AK205	11	1	4	2	2027-01-08 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1959	AK202	8	4	1	2	2027-01-09 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1953	AK201	7	1	4	2	2027-01-09 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1967	AK504	24	4	1	6	2027-01-09 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1963	AK503	23	1	4	6	2027-01-09 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1968	AK204	10	4	1	2	2027-01-09 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1966	AK203	9	1	4	2	2027-01-09 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1979	AK206	12	4	1	2	2027-01-09 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1977	AK205	11	1	4	2	2027-01-09 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1318	AK506	26	5	1	6	2026-12-18 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-18 20:05:00	2026-12-18 21:20:00	A1
1326	AK502	22	5	1	6	2026-12-19 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-19 08:35:00	2026-12-19 09:50:00	A16
1321	AK501	21	1	5	6	2026-12-19 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-19 06:30:00	2026-12-19 07:45:00	A1
1330	AK302	14	5	1	3	2026-12-19 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-19 10:05:00	2026-12-19 11:20:00	A1
1324	AK301	13	1	5	3	2026-12-19 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-19 08:00:00	2026-12-19 09:15:00	A1
1343	AK304	16	5	1	3	2026-12-19 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-19 17:05:00	2026-12-19 18:20:00	A1
1339	AK303	15	1	5	3	2026-12-19 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-19 15:00:00	2026-12-19 16:15:00	A1
1348	AK506	26	5	1	6	2026-12-19 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-19 20:05:00	2026-12-19 21:20:00	A1
1626	AK502	22	5	1	6	2026-12-29 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1621	AK501	21	1	5	6	2026-12-29 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1630	AK302	14	5	1	3	2026-12-29 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1624	AK301	13	1	5	3	2026-12-29 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1643	AK304	16	5	1	3	2026-12-29 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1639	AK303	15	1	5	3	2026-12-29 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1648	AK506	26	5	1	6	2026-12-29 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1645	AK505	25	1	5	6	2026-12-29 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1656	AK502	22	5	1	6	2026-12-30 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1651	AK501	21	1	5	6	2026-12-30 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1660	AK302	14	5	1	3	2026-12-30 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1654	AK301	13	1	5	3	2026-12-30 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1673	AK304	16	5	1	3	2026-12-30 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1669	AK303	15	1	5	3	2026-12-30 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1678	AK506	26	5	1	6	2026-12-30 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1675	AK505	25	1	5	6	2026-12-30 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1686	AK502	22	5	1	6	2026-12-31 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1681	AK501	21	1	5	6	2026-12-31 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1690	AK302	14	5	1	3	2026-12-31 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1684	AK301	13	1	5	3	2026-12-31 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1703	AK304	16	5	1	3	2026-12-31 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1699	AK303	15	1	5	3	2026-12-31 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1708	AK506	26	5	1	6	2026-12-31 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1705	AK505	25	1	5	6	2026-12-31 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1716	AK502	22	5	1	6	2027-01-01 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1711	AK501	21	1	5	6	2027-01-01 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1720	AK302	14	5	1	3	2027-01-01 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1714	AK301	13	1	5	3	2027-01-01 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1733	AK304	16	5	1	3	2027-01-01 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1730	AK303	15	1	5	3	2027-01-01 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1738	AK506	26	5	1	6	2027-01-01 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1735	AK505	25	1	5	6	2027-01-01 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1746	AK502	22	5	1	6	2027-01-02 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1741	AK501	21	1	5	6	2027-01-02 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1750	AK302	14	5	1	3	2027-01-02 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1744	AK301	13	1	5	3	2027-01-02 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1763	AK304	16	5	1	3	2027-01-02 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1760	AK303	15	1	5	3	2027-01-02 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1768	AK506	26	5	1	6	2027-01-02 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1765	AK505	25	1	5	6	2027-01-02 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1776	AK502	22	5	1	6	2027-01-03 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1771	AK501	21	1	5	6	2027-01-03 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1780	AK302	14	5	1	3	2027-01-03 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1774	AK301	13	1	5	3	2027-01-03 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1793	AK304	16	5	1	3	2027-01-03 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1790	AK303	15	1	5	3	2027-01-03 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1798	AK506	26	5	1	6	2027-01-03 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1795	AK505	25	1	5	6	2027-01-03 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1806	AK502	22	5	1	6	2027-01-04 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1801	AK501	21	1	5	6	2027-01-04 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1810	AK302	14	5	1	3	2027-01-04 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1804	AK301	13	1	5	3	2027-01-04 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1823	AK304	16	5	1	3	2027-01-04 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1819	AK303	15	1	5	3	2027-01-04 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1828	AK506	26	5	1	6	2027-01-04 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1825	AK505	25	1	5	6	2027-01-04 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1836	AK502	22	5	1	6	2027-01-05 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1831	AK501	21	1	5	6	2027-01-05 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1840	AK302	14	5	1	3	2027-01-05 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1855	AK505	25	1	5	6	2027-01-05 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1866	AK502	22	5	1	6	2027-01-06 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1861	AK501	21	1	5	6	2027-01-06 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1834	AK301	13	1	5	3	2027-01-05 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1853	AK304	16	5	1	3	2027-01-05 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1850	AK303	15	1	5	3	2027-01-05 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1858	AK506	26	5	1	6	2027-01-05 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1870	AK302	14	5	1	3	2027-01-06 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1864	AK301	13	1	5	3	2027-01-06 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1883	AK304	16	5	1	3	2027-01-06 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1880	AK303	15	1	5	3	2027-01-06 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1888	AK506	26	5	1	6	2027-01-06 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1885	AK505	25	1	5	6	2027-01-06 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1896	AK502	22	5	1	6	2027-01-07 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1891	AK501	21	1	5	6	2027-01-07 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1900	AK302	14	5	1	3	2027-01-07 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1894	AK301	13	1	5	3	2027-01-07 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1913	AK304	16	5	1	3	2027-01-07 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1909	AK303	15	1	5	3	2027-01-07 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1918	AK506	26	5	1	6	2027-01-07 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1915	AK505	25	1	5	6	2027-01-07 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1926	AK502	22	5	1	6	2027-01-08 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1921	AK501	21	1	5	6	2027-01-08 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1930	AK302	14	5	1	3	2027-01-08 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1924	AK301	13	1	5	3	2027-01-08 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1943	AK304	16	5	1	3	2027-01-08 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1940	AK303	15	1	5	3	2027-01-08 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1948	AK506	26	5	1	6	2027-01-08 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1945	AK505	25	1	5	6	2027-01-08 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1956	AK502	22	5	1	6	2027-01-09 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1951	AK501	21	1	5	6	2027-01-09 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1960	AK302	14	5	1	3	2027-01-09 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1954	AK301	13	1	5	3	2027-01-09 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1973	AK304	16	5	1	3	2027-01-09 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1969	AK303	15	1	5	3	2027-01-09 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1978	AK506	26	5	1	6	2027-01-09 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1975	AK505	25	1	5	6	2027-01-09 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
3215	AK604	65	24	1	20	2026-12-13 21:50:00	95	B13	1600.00	3900.00	Indi	0	\N		2026-12-13 21:50:00	2026-12-13 23:25:00	A1
1331	AK402	18	6	1	4	2026-12-19 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-19 10:40:00	2026-12-19 12:20:00	A1
1325	AK401	17	1	6	4	2026-12-19 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-19 08:15:00	2026-12-19 09:50:00	A1
1631	AK402	18	6	1	4	2026-12-29 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1625	AK401	17	1	6	4	2026-12-29 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1644	AK404	20	6	1	4	2026-12-29 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1640	AK403	19	1	6	4	2026-12-29 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1661	AK402	18	6	1	4	2026-12-30 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1655	AK401	17	1	6	4	2026-12-30 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1674	AK404	20	6	1	4	2026-12-30 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1670	AK403	19	1	6	4	2026-12-30 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1691	AK402	18	6	1	4	2026-12-31 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1685	AK401	17	1	6	4	2026-12-31 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1704	AK404	20	6	1	4	2026-12-31 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1700	AK403	19	1	6	4	2026-12-31 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1721	AK402	18	6	1	4	2027-01-01 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1715	AK401	17	1	6	4	2027-01-01 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1734	AK404	20	6	1	4	2027-01-01 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1729	AK403	19	1	6	4	2027-01-01 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1751	AK402	18	6	1	4	2027-01-02 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1745	AK401	17	1	6	4	2027-01-02 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1764	AK404	20	6	1	4	2027-01-02 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1759	AK403	19	1	6	4	2027-01-02 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1781	AK402	18	6	1	4	2027-01-03 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1775	AK401	17	1	6	4	2027-01-03 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1794	AK404	20	6	1	4	2027-01-03 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1789	AK403	19	1	6	4	2027-01-03 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1811	AK402	18	6	1	4	2027-01-04 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1805	AK401	17	1	6	4	2027-01-04 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1824	AK404	20	6	1	4	2027-01-04 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1820	AK403	19	1	6	4	2027-01-04 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1841	AK402	18	6	1	4	2027-01-05 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1835	AK401	17	1	6	4	2027-01-05 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1854	AK404	20	6	1	4	2027-01-05 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1849	AK403	19	1	6	4	2027-01-05 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1871	AK402	18	6	1	4	2027-01-06 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1865	AK401	17	1	6	4	2027-01-06 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1884	AK404	20	6	1	4	2027-01-06 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1879	AK403	19	1	6	4	2027-01-06 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1901	AK402	18	6	1	4	2027-01-07 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1895	AK401	17	1	6	4	2027-01-07 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1914	AK404	20	6	1	4	2027-01-07 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1910	AK403	19	1	6	4	2027-01-07 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1931	AK402	18	6	1	4	2027-01-08 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1925	AK401	17	1	6	4	2027-01-08 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1944	AK404	20	6	1	4	2027-01-08 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1939	AK403	19	1	6	4	2027-01-08 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1961	AK402	18	6	1	4	2027-01-09 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1955	AK401	17	1	6	4	2027-01-09 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1974	AK404	20	6	1	4	2027-01-09 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1970	AK403	19	1	6	4	2027-01-09 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1336	AK702	28	7	1	7	2026-12-19 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-19 13:00:00	2026-12-19 15:55:00	C1
1328	AK701	27	1	7	7	2026-12-19 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-19 09:00:00	2026-12-19 12:00:00	C1
1635	AK702	28	7	1	7	2026-12-29 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1628	AK701	27	1	7	7	2026-12-29 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1666	AK702	28	7	1	7	2026-12-30 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1658	AK701	27	1	7	7	2026-12-30 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1696	AK702	28	7	1	7	2026-12-31 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1688	AK701	27	1	7	7	2026-12-31 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1726	AK702	28	7	1	7	2027-01-01 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1718	AK701	27	1	7	7	2027-01-01 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1755	AK702	28	7	1	7	2027-01-02 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1748	AK701	27	1	7	7	2027-01-02 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1786	AK702	28	7	1	7	2027-01-03 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1778	AK701	27	1	7	7	2027-01-03 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1815	AK702	28	7	1	7	2027-01-04 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1808	AK701	27	1	7	7	2027-01-04 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1845	AK702	28	7	1	7	2027-01-05 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1838	AK701	27	1	7	7	2027-01-05 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1876	AK702	28	7	1	7	2027-01-06 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1868	AK701	27	1	7	7	2027-01-06 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1905	AK702	28	7	1	7	2027-01-07 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1898	AK701	27	1	7	7	2027-01-07 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1935	AK702	28	7	1	7	2027-01-08 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1928	AK701	27	1	7	7	2027-01-08 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1965	AK702	28	7	1	7	2027-01-09 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1958	AK701	27	1	7	7	2027-01-09 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1650	AK704	30	8	1	7	2026-12-29 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1642	AK703	29	1	8	7	2026-12-29 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1680	AK704	30	8	1	7	2026-12-30 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1672	AK703	29	1	8	7	2026-12-30 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1710	AK704	30	8	1	7	2026-12-31 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1701	AK703	29	1	8	7	2026-12-31 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1740	AK704	30	8	1	7	2027-01-01 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1731	AK703	29	1	8	7	2027-01-01 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1770	AK704	30	8	1	7	2027-01-02 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1762	AK703	29	1	8	7	2027-01-02 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1800	AK704	30	8	1	7	2027-01-03 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1792	AK703	29	1	8	7	2027-01-03 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1830	AK704	30	8	1	7	2027-01-04 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1822	AK703	29	1	8	7	2027-01-04 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1860	AK704	30	8	1	7	2027-01-05 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1852	AK703	29	1	8	7	2027-01-05 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1890	AK704	30	8	1	7	2027-01-06 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1881	AK703	29	1	8	7	2027-01-06 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1920	AK704	30	8	1	7	2027-01-07 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1972	AK703	29	1	8	7	2027-01-09 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1387	AK102	2	3	1	1	2026-12-21 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
1382	AK101	1	1	3	1	2026-12-21 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1320	AK704	30	8	1	7	2026-12-18 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-18 21:35:00	2026-12-19 01:00:00	C1
1342	AK703	29	1	8	7	2026-12-19 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-19 17:00:00	2026-12-19 20:35:00	C1
1911	AK703	29	1	8	7	2027-01-07 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1950	AK704	30	8	1	7	2027-01-08 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1942	AK703	29	1	8	7	2027-01-08 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1980	AK704	30	8	1	7	2027-01-09 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	\N
3356	AK406	78	3	2	25	2026-12-21 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3355	AK405	77	2	3	25	2026-12-21 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1394	AK104	4	3	1	1	2026-12-21 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1392	AK103	3	1	3	1	2026-12-21 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1406	AK106	6	3	1	1	2026-12-21 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1402	AK105	5	1	3	1	2026-12-21 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3371	AK405	77	2	3	25	2026-12-22 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1424	AK104	4	3	1	1	2026-12-22 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1422	AK103	3	1	3	1	2026-12-22 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1436	AK106	6	3	1	1	2026-12-22 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1431	AK105	5	1	3	1	2026-12-22 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1447	AK102	2	3	1	1	2026-12-23 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3388	AK406	78	3	2	25	2026-12-23 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3387	AK405	77	2	3	25	2026-12-23 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3475	AK602	69	23	1	21	2026-12-29 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3474	AK601	68	1	23	21	2026-12-29 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3491	AK602	69	23	1	21	2026-12-30 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3490	AK601	68	1	23	21	2026-12-30 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3507	AK602	69	23	1	21	2026-12-31 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3506	AK601	68	1	23	21	2026-12-31 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3523	AK602	69	23	1	21	2027-01-01 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3522	AK601	68	1	23	21	2027-01-01 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3539	AK602	69	23	1	21	2027-01-02 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3538	AK601	68	1	23	21	2027-01-02 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3555	AK602	69	23	1	21	2027-01-03 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3554	AK601	68	1	23	21	2027-01-03 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3571	AK602	69	23	1	21	2027-01-04 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3570	AK601	68	1	23	21	2027-01-04 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3587	AK602	69	23	1	21	2027-01-05 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3586	AK601	68	1	23	21	2027-01-05 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3603	AK602	69	23	1	21	2027-01-06 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3602	AK601	68	1	23	21	2027-01-06 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3619	AK602	69	23	1	21	2027-01-07 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3618	AK601	68	1	23	21	2027-01-07 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3635	AK602	69	23	1	21	2027-01-08 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3634	AK601	68	1	23	21	2027-01-08 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3651	AK602	69	23	1	21	2027-01-09 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3650	AK601	68	1	23	21	2027-01-09 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
1454	AK104	4	3	1	1	2026-12-23 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1452	AK103	3	1	3	1	2026-12-23 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1466	AK106	6	3	1	1	2026-12-23 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1461	AK105	5	1	3	1	2026-12-23 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3404	AK406	78	3	2	25	2026-12-24 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3403	AK405	77	2	3	25	2026-12-24 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1507	AK102	2	3	1	1	2026-12-25 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3420	AK406	78	3	2	25	2026-12-25 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3419	AK405	77	2	3	25	2026-12-25 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1514	AK104	4	3	1	1	2026-12-25 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1512	AK103	3	1	3	1	2026-12-25 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1526	AK106	6	3	1	1	2026-12-25 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1521	AK105	5	1	3	1	2026-12-25 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1537	AK102	2	3	1	1	2026-12-26 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3436	AK406	78	3	2	25	2026-12-26 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3435	AK405	77	2	3	25	2026-12-26 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1544	AK104	4	3	1	1	2026-12-26 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1542	AK103	3	1	3	1	2026-12-26 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
3487	AK604	65	24	1	20	2026-12-30 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3486	AK603	64	1	24	20	2026-12-30 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3503	AK604	65	24	1	20	2026-12-31 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3315	AK602	69	23	1	21	2026-12-19 10:10:00	95	A1	1650.00	4000.00	Indi	0	\N		2026-12-19 10:10:00	2026-12-19 11:45:00	D15
3314	AK601	68	1	23	21	2026-12-19 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-19 07:45:00	2026-12-19 09:20:00	A1
3295	AK604	65	24	1	20	2026-12-18 21:50:00	95	A1	1600.00	3900.00	Indi	0	\N		2026-12-18 21:50:00	2026-12-18 23:25:00	A1
1556	AK106	6	3	1	1	2026-12-26 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1551	AK105	5	1	3	1	2026-12-26 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1567	AK102	2	3	1	1	2026-12-27 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3471	AK604	65	24	1	20	2026-12-29 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3470	AK603	64	1	24	20	2026-12-29 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3502	AK603	64	1	24	20	2026-12-31 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3519	AK604	65	24	1	20	2027-01-01 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3518	AK603	64	1	24	20	2027-01-01 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3535	AK604	65	24	1	20	2027-01-02 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3534	AK603	64	1	24	20	2027-01-02 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3551	AK604	65	24	1	20	2027-01-03 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3550	AK603	64	1	24	20	2027-01-03 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3567	AK604	65	24	1	20	2027-01-04 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3566	AK603	64	1	24	20	2027-01-04 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3583	AK604	65	24	1	20	2027-01-05 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3582	AK603	64	1	24	20	2027-01-05 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3599	AK604	65	24	1	20	2027-01-06 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3598	AK603	64	1	24	20	2027-01-06 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3615	AK604	65	24	1	20	2027-01-07 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3614	AK603	64	1	24	20	2027-01-07 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3631	AK604	65	24	1	20	2027-01-08 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3630	AK603	64	1	24	20	2027-01-08 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3647	AK604	65	24	1	20	2027-01-09 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3646	AK603	64	1	24	20	2027-01-09 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3452	AK406	78	3	2	25	2026-12-27 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3451	AK405	77	2	3	25	2026-12-27 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1574	AK104	4	3	1	1	2026-12-27 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1592	AK101	1	1	3	1	2026-12-28 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1604	AK104	4	3	1	1	2026-12-28 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1602	AK103	3	1	3	1	2026-12-28 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1616	AK106	6	3	1	1	2026-12-28 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1611	AK105	5	1	3	1	2026-12-28 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1389	AK202	8	4	1	2	2026-12-21 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1383	AK201	7	1	4	2	2026-12-21 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1397	AK504	24	4	1	6	2026-12-21 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1393	AK503	23	1	4	6	2026-12-21 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1398	AK204	10	4	1	2	2026-12-21 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1396	AK203	9	1	4	2	2026-12-21 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1409	AK206	12	4	1	2	2026-12-21 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1407	AK205	11	1	4	2	2026-12-21 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
3481	AK802	75	25	1	24	2026-12-29 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3480	AK801	74	1	25	24	2026-12-29 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3497	AK802	75	25	1	24	2026-12-30 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3496	AK801	74	1	25	24	2026-12-30 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3513	AK802	75	25	1	24	2026-12-31 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3512	AK801	74	1	25	24	2026-12-31 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3529	AK802	75	25	1	24	2027-01-01 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3528	AK801	74	1	25	24	2027-01-01 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3545	AK802	75	25	1	24	2027-01-02 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3544	AK801	74	1	25	24	2027-01-02 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3561	AK802	75	25	1	24	2027-01-03 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3560	AK801	74	1	25	24	2027-01-03 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3577	AK802	75	25	1	24	2027-01-04 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3576	AK801	74	1	25	24	2027-01-04 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3593	AK802	75	25	1	24	2027-01-05 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3592	AK801	74	1	25	24	2027-01-05 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3609	AK802	75	25	1	24	2027-01-06 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3608	AK801	74	1	25	24	2027-01-06 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3625	AK802	75	25	1	24	2027-01-07 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3624	AK801	74	1	25	24	2027-01-07 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3641	AK802	75	25	1	24	2027-01-08 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3640	AK801	74	1	25	24	2027-01-08 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3657	AK802	75	25	1	24	2027-01-09 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3656	AK801	74	1	25	24	2027-01-09 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
1419	AK202	8	4	1	2	2026-12-22 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1413	AK201	7	1	4	2	2026-12-22 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1427	AK504	24	4	1	6	2026-12-22 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1423	AK503	23	1	4	6	2026-12-22 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1428	AK204	10	4	1	2	2026-12-22 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
3321	AK802	75	25	1	24	2026-12-19 10:50:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-19 10:50:00	2026-12-19 12:05:00	B3
3320	AK801	74	1	25	24	2026-12-19 08:45:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-19 08:45:00	2026-12-19 10:00:00	A1
1425	AK203	9	1	4	2	2026-12-22 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1439	AK206	12	4	1	2	2026-12-22 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1437	AK205	11	1	4	2	2026-12-22 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1449	AK202	8	4	1	2	2026-12-23 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1443	AK201	7	1	4	2	2026-12-23 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1457	AK504	24	4	1	6	2026-12-23 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1453	AK503	23	1	4	6	2026-12-23 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1458	AK204	10	4	1	2	2026-12-23 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1455	AK203	9	1	4	2	2026-12-23 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1469	AK206	12	4	1	2	2026-12-23 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1467	AK205	11	1	4	2	2026-12-23 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1509	AK202	8	4	1	2	2026-12-25 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1517	AK504	24	4	1	6	2026-12-25 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1513	AK503	23	1	4	6	2026-12-25 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1518	AK204	10	4	1	2	2026-12-25 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1516	AK203	9	1	4	2	2026-12-25 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1529	AK206	12	4	1	2	2026-12-25 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1527	AK205	11	1	4	2	2026-12-25 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1539	AK202	8	4	1	2	2026-12-26 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
3482	AK804	76	26	1	24	2026-12-29 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3479	AK803	73	1	26	24	2026-12-29 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3498	AK804	76	26	1	24	2026-12-30 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3495	AK803	73	1	26	24	2026-12-30 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3514	AK804	76	26	1	24	2026-12-31 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3511	AK803	73	1	26	24	2026-12-31 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3530	AK804	76	26	1	24	2027-01-01 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3527	AK803	73	1	26	24	2027-01-01 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3546	AK804	76	26	1	24	2027-01-02 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3543	AK803	73	1	26	24	2027-01-02 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3562	AK804	76	26	1	24	2027-01-03 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3559	AK803	73	1	26	24	2027-01-03 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3578	AK804	76	26	1	24	2027-01-04 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3575	AK803	73	1	26	24	2027-01-04 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3594	AK804	76	26	1	24	2027-01-05 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3591	AK803	73	1	26	24	2027-01-05 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3610	AK804	76	26	1	24	2027-01-06 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3607	AK803	73	1	26	24	2027-01-06 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3626	AK804	76	26	1	24	2027-01-07 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3623	AK803	73	1	26	24	2027-01-07 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3642	AK804	76	26	1	24	2027-01-08 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3639	AK803	73	1	26	24	2027-01-08 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3658	AK804	76	26	1	24	2027-01-09 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3655	AK803	73	1	26	24	2027-01-09 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
1533	AK201	7	1	4	2	2026-12-26 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1547	AK504	24	4	1	6	2026-12-26 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1543	AK503	23	1	4	6	2026-12-26 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1548	AK204	10	4	1	2	2026-12-26 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1546	AK203	9	1	4	2	2026-12-26 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1559	AK206	12	4	1	2	2026-12-26 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1557	AK205	11	1	4	2	2026-12-26 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1569	AK202	8	4	1	2	2026-12-27 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1563	AK201	7	1	4	2	2026-12-27 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1577	AK504	24	4	1	6	2026-12-27 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1573	AK503	23	1	4	6	2026-12-27 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1578	AK204	10	4	1	2	2026-12-27 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1576	AK203	9	1	4	2	2026-12-27 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1589	AK206	12	4	1	2	2026-12-27 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
3478	AK706	72	27	1	22	2026-12-29 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3477	AK705	71	1	27	22	2026-12-29 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3494	AK706	72	27	1	22	2026-12-30 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3493	AK705	71	1	27	22	2026-12-30 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3510	AK706	72	27	1	22	2026-12-31 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3509	AK705	71	1	27	22	2026-12-31 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3526	AK706	72	27	1	22	2027-01-01 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3525	AK705	71	1	27	22	2027-01-01 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3574	AK706	72	27	1	22	2027-01-04 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3573	AK705	71	1	27	22	2027-01-04 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3590	AK706	72	27	1	22	2027-01-05 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3318	AK706	72	27	1	22	2026-12-19 14:30:00	235	C1	4900.00	11500.00	Indi	0	\N		2026-12-19 14:30:00	2026-12-19 18:25:00	C2
3317	AK705	71	1	27	22	2026-12-19 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-19 08:30:00	2026-12-19 12:30:00	C1
3292	AK406	78	3	2	25	2026-12-17 11:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-17 11:00:00	2026-12-17 12:15:00	A1
3542	AK706	72	27	1	22	2027-01-02 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3541	AK705	71	1	27	22	2027-01-02 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3558	AK706	72	27	1	22	2027-01-03 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3557	AK705	71	1	27	22	2027-01-03 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3589	AK705	71	1	27	22	2027-01-05 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3606	AK706	72	27	1	22	2027-01-06 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3605	AK705	71	1	27	22	2027-01-06 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3622	AK706	72	27	1	22	2027-01-07 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3621	AK705	71	1	27	22	2027-01-07 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3638	AK706	72	27	1	22	2027-01-08 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3637	AK705	71	1	27	22	2027-01-08 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3654	AK706	72	27	1	22	2027-01-09 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3653	AK705	71	1	27	22	2027-01-09 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3540	AK708	70	28	1	21	2027-01-02 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3537	AK707	67	1	28	21	2027-01-02 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3556	AK708	70	28	1	21	2027-01-03 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3553	AK707	67	1	28	21	2027-01-03 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3572	AK708	70	28	1	21	2027-01-04 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3569	AK707	67	1	28	21	2027-01-04 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3588	AK708	70	28	1	21	2027-01-05 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3585	AK707	67	1	28	21	2027-01-05 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3604	AK708	70	28	1	21	2027-01-06 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3601	AK707	67	1	28	21	2027-01-06 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3620	AK708	70	28	1	21	2027-01-07 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3617	AK707	67	1	28	21	2027-01-07 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3636	AK708	70	28	1	21	2027-01-08 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3633	AK707	67	1	28	21	2027-01-08 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3652	AK708	70	28	1	21	2027-01-09 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3649	AK707	67	1	28	21	2027-01-09 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1587	AK205	11	1	4	2	2026-12-27 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1599	AK202	8	4	1	2	2026-12-28 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1593	AK201	7	1	4	2	2026-12-28 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1607	AK504	24	4	1	6	2026-12-28 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1603	AK503	23	1	4	6	2026-12-28 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1608	AK204	10	4	1	2	2026-12-28 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
3316	AK708	70	28	1	21	2026-12-19 18:30:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-19 18:30:00	2026-12-19 21:30:00	C1
3313	AK707	67	1	28	21	2026-12-19 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-19 14:00:00	2026-12-19 17:05:00	C1
3312	AK710	66	29	1	20	2026-12-19 14:00:00	210	C1	4200.00	9900.00	Indi	0	\N		2026-12-19 14:00:00	2026-12-19 17:30:00	C1
3309	AK709	63	1	29	20	2026-12-19 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-19 09:00:00	2026-12-19 12:35:00	C1
3291	AK405	77	2	3	25	2026-12-17 09:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-17 09:00:00	2026-12-17 10:15:00	A1
1274	AK104	4	3	1	1	2026-12-17 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-17 12:50:00	2026-12-17 14:00:00	A1
1272	AK103	3	1	3	1	2026-12-17 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-17 11:00:00	2026-12-17 12:10:00	A1
1286	AK106	6	3	1	1	2026-12-17 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-17 19:00:00	2026-12-17 20:10:00	A1
1282	AK105	5	1	3	1	2026-12-17 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-17 17:00:00	2026-12-17 18:10:00	A1
1297	AK102	2	3	1	1	2026-12-18 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-18 08:50:00	2026-12-18 10:00:00	A10
1293	AK201	7	1	4	2	2026-12-18 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-18 07:30:00	2026-12-18 08:35:00	A1
1307	AK504	24	4	1	6	2026-12-18 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-18 13:50:00	2026-12-18 14:55:00	A1
1303	AK503	23	1	4	6	2026-12-18 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-18 12:00:00	2026-12-18 13:05:00	A1
1308	AK204	10	4	1	2	2026-12-18 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-18 14:50:00	2026-12-18 15:55:00	A1
1306	AK203	9	1	4	2	2026-12-18 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-18 13:00:00	2026-12-18 14:05:00	A1
1317	AK205	11	1	4	2	2026-12-18 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-18 19:30:00	2026-12-18 20:35:00	A1
1108	AK506	26	5	1	6	2026-12-11 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-11 20:05:00	2026-12-11 21:20:00	A1
1105	AK505	25	1	5	6	2026-12-11 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-11 18:00:00	2026-12-11 19:15:00	A1
1116	AK502	22	5	1	6	2026-12-12 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-12 08:35:00	2026-12-12 09:50:00	A16
1111	AK501	21	1	5	6	2026-12-12 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-12 06:30:00	2026-12-12 07:45:00	A1
1120	AK302	14	5	1	3	2026-12-12 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-12 10:05:00	2026-12-12 11:20:00	A1
1114	AK301	13	1	5	3	2026-12-12 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-12 08:00:00	2026-12-12 09:15:00	A1
1133	AK304	16	5	1	3	2026-12-12 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-12 17:05:00	2026-12-12 18:20:00	A1
1130	AK303	15	1	5	3	2026-12-12 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-12 15:00:00	2026-12-12 16:15:00	A1
1138	AK506	26	5	1	6	2026-12-12 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-12 20:05:00	2026-12-12 21:20:00	A1
1135	AK505	25	1	5	6	2026-12-12 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-12 18:00:00	2026-12-12 19:15:00	A1
1146	AK502	22	5	1	6	2026-12-13 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-13 08:35:00	2026-12-13 09:50:00	A16
1605	AK203	9	1	4	2	2026-12-28 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1619	AK206	12	4	1	2	2026-12-28 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1617	AK205	11	1	4	2	2026-12-28 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1386	AK502	22	5	1	6	2026-12-21 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1381	AK501	21	1	5	6	2026-12-21 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1390	AK302	14	5	1	3	2026-12-21 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1384	AK301	13	1	5	3	2026-12-21 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1403	AK304	16	5	1	3	2026-12-21 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1399	AK303	15	1	5	3	2026-12-21 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1408	AK506	26	5	1	6	2026-12-21 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1405	AK505	25	1	5	6	2026-12-21 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1416	AK502	22	5	1	6	2026-12-22 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1411	AK501	21	1	5	6	2026-12-22 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1420	AK302	14	5	1	3	2026-12-22 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1414	AK301	13	1	5	3	2026-12-22 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1433	AK304	16	5	1	3	2026-12-22 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1430	AK303	15	1	5	3	2026-12-22 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1438	AK506	26	5	1	6	2026-12-22 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
3472	AK710	66	29	1	20	2026-12-29 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3469	AK709	63	1	29	20	2026-12-29 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3488	AK710	66	29	1	20	2026-12-30 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
1141	AK501	21	1	5	6	2026-12-13 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-13 06:30:00	2026-12-13 07:45:00	A1
1150	AK302	14	5	1	3	2026-12-13 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-13 10:05:00	2026-12-13 11:20:00	A1
1144	AK301	13	1	5	3	2026-12-13 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-13 08:00:00	2026-12-13 09:15:00	A1
1163	AK304	16	5	1	3	2026-12-13 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-13 17:05:00	2026-12-13 18:20:00	A1
1159	AK303	15	1	5	3	2026-12-13 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-13 15:00:00	2026-12-13 16:15:00	A1
1168	AK506	26	5	1	6	2026-12-13 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-13 20:05:00	2026-12-13 21:20:00	A1
1165	AK505	25	1	5	6	2026-12-13 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-13 18:00:00	2026-12-13 19:15:00	A1
1176	AK502	22	5	1	6	2026-12-14 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-14 08:35:00	2026-12-14 09:50:00	A16
1171	AK501	21	1	5	6	2026-12-14 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-14 06:30:00	2026-12-14 07:45:00	A1
1180	AK302	14	5	1	3	2026-12-14 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-14 10:05:00	2026-12-14 11:20:00	A1
1174	AK301	13	1	5	3	2026-12-14 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-14 08:00:00	2026-12-14 09:15:00	A1
1193	AK304	16	5	1	3	2026-12-14 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-14 17:05:00	2026-12-14 18:20:00	A1
1190	AK303	15	1	5	3	2026-12-14 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-14 15:00:00	2026-12-14 16:15:00	A1
1198	AK506	26	5	1	6	2026-12-14 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-14 20:05:00	2026-12-14 21:20:00	A1
1195	AK505	25	1	5	6	2026-12-14 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-14 18:00:00	2026-12-14 19:15:00	A1
1206	AK502	22	5	1	6	2026-12-15 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-15 08:35:00	2026-12-15 09:50:00	A16
1201	AK501	21	1	5	6	2026-12-15 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-15 06:30:00	2026-12-15 07:45:00	A1
1210	AK302	14	5	1	3	2026-12-15 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-15 10:05:00	2026-12-15 11:20:00	A1
1204	AK301	13	1	5	3	2026-12-15 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-15 08:00:00	2026-12-15 09:15:00	A1
1223	AK304	16	5	1	3	2026-12-15 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-15 17:05:00	2026-12-15 18:20:00	A1
1220	AK303	15	1	5	3	2026-12-15 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-15 15:00:00	2026-12-15 16:15:00	A1
1228	AK506	26	5	1	6	2026-12-15 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-15 20:05:00	2026-12-15 21:20:00	A1
1225	AK505	25	1	5	6	2026-12-15 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-15 18:00:00	2026-12-15 19:15:00	A1
1236	AK502	22	5	1	6	2026-12-16 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-16 08:35:00	2026-12-16 09:50:00	A16
1231	AK501	21	1	5	6	2026-12-16 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-16 06:30:00	2026-12-16 07:45:00	A1
1240	AK302	14	5	1	3	2026-12-16 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-16 10:05:00	2026-12-16 11:20:00	A1
1234	AK301	13	1	5	3	2026-12-16 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-16 08:00:00	2026-12-16 09:15:00	A1
1253	AK304	16	5	1	3	2026-12-16 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-16 17:05:00	2026-12-16 18:20:00	A1
1249	AK303	15	1	5	3	2026-12-16 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-16 15:00:00	2026-12-16 16:15:00	A1
1258	AK506	26	5	1	6	2026-12-16 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-16 20:05:00	2026-12-16 21:20:00	A1
1255	AK505	25	1	5	6	2026-12-16 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-16 18:00:00	2026-12-16 19:15:00	A1
1266	AK502	22	5	1	6	2026-12-17 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-17 08:35:00	2026-12-17 09:50:00	A16
1261	AK501	21	1	5	6	2026-12-17 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-17 06:30:00	2026-12-17 07:45:00	A1
1270	AK302	14	5	1	3	2026-12-17 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-17 10:05:00	2026-12-17 11:20:00	A1
1264	AK301	13	1	5	3	2026-12-17 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-17 08:00:00	2026-12-17 09:15:00	A1
1283	AK304	16	5	1	3	2026-12-17 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-17 17:05:00	2026-12-17 18:20:00	A1
1280	AK303	15	1	5	3	2026-12-17 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-17 15:00:00	2026-12-17 16:15:00	A1
1288	AK506	26	5	1	6	2026-12-17 20:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-17 20:05:00	2026-12-17 21:20:00	A1
1285	AK505	25	1	5	6	2026-12-17 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-17 18:00:00	2026-12-17 19:15:00	A1
1296	AK502	22	5	1	6	2026-12-18 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-18 08:35:00	2026-12-18 09:50:00	A16
1291	AK501	21	1	5	6	2026-12-18 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-18 06:30:00	2026-12-18 07:45:00	A1
1300	AK302	14	5	1	3	2026-12-18 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-18 10:05:00	2026-12-18 11:20:00	A1
1294	AK301	13	1	5	3	2026-12-18 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-18 08:00:00	2026-12-18 09:15:00	A1
1313	AK304	16	5	1	3	2026-12-18 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-18 17:05:00	2026-12-18 18:20:00	A1
1310	AK303	15	1	5	3	2026-12-18 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-18 15:00:00	2026-12-18 16:15:00	A1
1315	AK505	25	1	5	6	2026-12-18 18:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-18 18:00:00	2026-12-18 19:15:00	A1
1350	AK704	30	8	1	7	2026-12-19 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-19 21:35:00	2026-12-20 01:00:00	C1
1357	AK102	2	3	1	1	2026-12-20 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
1352	AK101	1	1	3	1	2026-12-20 07:00:00	70	A4	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
3340	AK406	78	3	2	25	2026-12-20 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3339	AK405	77	2	3	25	2026-12-20 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1364	AK104	4	3	1	1	2026-12-20 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1362	AK103	3	1	3	1	2026-12-20 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1376	AK106	6	3	1	1	2026-12-20 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1372	AK105	5	1	3	1	2026-12-20 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1359	AK202	8	4	1	2	2026-12-20 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1353	AK201	7	1	4	2	2026-12-20 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1367	AK504	24	4	1	6	2026-12-20 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1363	AK503	23	1	4	6	2026-12-20 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1368	AK204	10	4	1	2	2026-12-20 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1366	AK203	9	1	4	2	2026-12-20 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1377	AK205	11	1	4	2	2026-12-20 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1356	AK502	22	5	1	6	2026-12-20 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1351	AK501	21	1	5	6	2026-12-20 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1379	AK206	12	4	1	2	2026-12-20 21:20:00	65	A1	1400.00	3400.00	Boarding	0	\N		\N	\N	A1
1477	AK102	2	3	1	1	2026-12-24 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
1482	AK103	3	1	3	1	2026-12-24 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1479	AK202	8	4	1	2	2026-12-24 09:20:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1473	AK201	7	1	4	2	2026-12-24 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1483	AK503	23	1	4	6	2026-12-24 12:00:00	65	A16	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1435	AK505	25	1	5	6	2026-12-22 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1446	AK502	22	5	1	6	2026-12-23 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1441	AK501	21	1	5	6	2026-12-23 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1450	AK302	14	5	1	3	2026-12-23 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1444	AK301	13	1	5	3	2026-12-23 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1463	AK304	16	5	1	3	2026-12-23 17:05:00	75	A1	1800.00	4400.00	Planlandi	10	\N	Zincirleme rötar	\N	\N	A1
1459	AK303	15	1	5	3	2026-12-23 15:00:00	75	A10	1800.00	4400.00	Planlandi	25	\N	Hava trafiği yoğunluğu	\N	\N	A1
1468	AK506	26	5	1	6	2026-12-23 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1465	AK505	25	1	5	6	2026-12-23 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1476	AK502	22	5	1	6	2026-12-24 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1471	AK501	21	1	5	6	2026-12-24 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1474	AK301	13	1	5	3	2026-12-24 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1498	AK506	26	5	1	6	2026-12-24 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1506	AK502	22	5	1	6	2026-12-25 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1501	AK501	21	1	5	6	2026-12-25 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1510	AK302	14	5	1	3	2026-12-25 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1504	AK301	13	1	5	3	2026-12-25 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1523	AK304	16	5	1	3	2026-12-25 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1354	AK301	13	1	5	3	2026-12-20 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1380	AK704	30	8	1	7	2026-12-20 21:35:00	205	C1	4200.00	10500.00	Boarding	5	\N	Zincirleme rötar	\N	\N	C1
1373	AK304	16	5	1	3	2026-12-20 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1369	AK303	15	1	5	3	2026-12-20 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1375	AK505	25	1	5	6	2026-12-20 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1378	AK506	26	5	1	6	2026-12-20 20:05:00	75	A1	1750.00	4300.00	Planlandi	120	\N	hava muhalefeti	\N	\N	A1
1361	AK402	18	6	1	4	2026-12-20 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1355	AK401	17	1	6	4	2026-12-20 08:15:00	95	A2	1600.00	1600.00	Boarding	0	\N		\N	\N	A1
1374	AK404	20	6	1	4	2026-12-20 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1370	AK403	19	1	6	4	2026-12-20 15:00:00	95	A4	1650.00	1650.00	Boarding	0	\N		\N	\N	A1
1365	AK702	28	7	1	7	2026-12-20 13:00:00	175	C1	3900.00	9500.00	Planlandi	20	\N	Operasyon Kontrol	\N	\N	C1
1358	AK701	27	1	7	7	2026-12-20 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1371	AK703	29	1	8	7	2026-12-20 17:00:00	215	C1	4200.00	10500.00	Planlandi	30	\N	Operasyon Kontrol	\N	\N	C1
3331	AK602	69	23	1	21	2026-12-20 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3330	AK601	68	1	23	21	2026-12-20 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
1360	AK302	14	5	1	3	2026-12-20 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1484	AK104	4	3	1	1	2026-12-24 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1491	AK105	5	1	3	1	2026-12-24 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1487	AK504	24	4	1	6	2026-12-24 13:50:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1488	AK204	10	4	1	2	2026-12-24 14:50:00	65	A1	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1486	AK203	9	1	4	2	2026-12-24 13:00:00	65	A10	1250.00	3100.00	Planlandi	0	\N		\N	\N	A1
1480	AK302	14	5	1	3	2026-12-24 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1490	AK303	15	1	5	3	2026-12-24 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1495	AK505	25	1	5	6	2026-12-24 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1520	AK303	15	1	5	3	2026-12-25 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1528	AK506	26	5	1	6	2026-12-25 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1525	AK505	25	1	5	6	2026-12-25 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1536	AK502	22	5	1	6	2026-12-26 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1531	AK501	21	1	5	6	2026-12-26 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1540	AK302	14	5	1	3	2026-12-26 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1534	AK301	13	1	5	3	2026-12-26 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1553	AK304	16	5	1	3	2026-12-26 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1549	AK303	15	1	5	3	2026-12-26 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1558	AK506	26	5	1	6	2026-12-26 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1555	AK505	25	1	5	6	2026-12-26 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1566	AK502	22	5	1	6	2026-12-27 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1561	AK501	21	1	5	6	2026-12-27 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1570	AK302	14	5	1	3	2026-12-27 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1564	AK301	13	1	5	3	2026-12-27 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1583	AK304	16	5	1	3	2026-12-27 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1579	AK303	15	1	5	3	2026-12-27 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1588	AK506	26	5	1	6	2026-12-27 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1585	AK505	25	1	5	6	2026-12-27 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1596	AK502	22	5	1	6	2026-12-28 08:35:00	75	A1	1700.00	4200.00	Planlandi	0	\N		\N	\N	A16
1591	AK501	21	1	5	6	2026-12-28 06:30:00	75	A10	1700.00	4200.00	Planlandi	0	\N		\N	\N	A1
1600	AK302	14	5	1	3	2026-12-28 10:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1594	AK301	13	1	5	3	2026-12-28 08:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1613	AK304	16	5	1	3	2026-12-28 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1609	AK303	15	1	5	3	2026-12-28 15:00:00	75	A10	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1618	AK506	26	5	1	6	2026-12-28 20:05:00	75	A1	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1615	AK505	25	1	5	6	2026-12-28 18:00:00	75	A4	1750.00	4300.00	Planlandi	0	\N		\N	\N	A1
1391	AK402	18	6	1	4	2026-12-21 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1385	AK401	17	1	6	4	2026-12-21 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1404	AK404	20	6	1	4	2026-12-21 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1400	AK403	19	1	6	4	2026-12-21 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1421	AK402	18	6	1	4	2026-12-22 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1415	AK401	17	1	6	4	2026-12-22 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1434	AK404	20	6	1	4	2026-12-22 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1429	AK403	19	1	6	4	2026-12-22 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1451	AK402	18	6	1	4	2026-12-23 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1445	AK401	17	1	6	4	2026-12-23 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1464	AK404	20	6	1	4	2026-12-23 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1460	AK403	19	1	6	4	2026-12-23 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1481	AK402	18	6	1	4	2026-12-24 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1475	AK401	17	1	6	4	2026-12-24 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1494	AK404	20	6	1	4	2026-12-24 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1489	AK403	19	1	6	4	2026-12-24 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1511	AK402	18	6	1	4	2026-12-25 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1505	AK401	17	1	6	4	2026-12-25 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1524	AK404	20	6	1	4	2026-12-25 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1519	AK403	19	1	6	4	2026-12-25 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1541	AK402	18	6	1	4	2026-12-26 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1535	AK401	17	1	6	4	2026-12-26 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1554	AK404	20	6	1	4	2026-12-26 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1550	AK403	19	1	6	4	2026-12-26 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1571	AK402	18	6	1	4	2026-12-27 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1565	AK401	17	1	6	4	2026-12-27 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1584	AK404	20	6	1	4	2026-12-27 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1580	AK403	19	1	6	4	2026-12-27 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1601	AK402	18	6	1	4	2026-12-28 10:40:00	100	A1	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1595	AK401	17	1	6	4	2026-12-28 08:15:00	95	A2	1600.00	1600.00	Planlandi	0	\N		\N	\N	A1
1614	AK404	20	6	1	4	2026-12-28 17:25:00	100	A1	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1610	AK403	19	1	6	4	2026-12-28 15:00:00	95	A4	1650.00	1650.00	Planlandi	0	\N		\N	\N	A1
1395	AK702	28	7	1	7	2026-12-21 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1388	AK701	27	1	7	7	2026-12-21 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1426	AK702	28	7	1	7	2026-12-22 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1418	AK701	27	1	7	7	2026-12-22 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1456	AK702	28	7	1	7	2026-12-23 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1448	AK701	27	1	7	7	2026-12-23 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1485	AK702	28	7	1	7	2026-12-24 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1478	AK701	27	1	7	7	2026-12-24 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1515	AK702	28	7	1	7	2026-12-25 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1508	AK701	27	1	7	7	2026-12-25 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1545	AK702	28	7	1	7	2026-12-26 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1538	AK701	27	1	7	7	2026-12-26 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1575	AK702	28	7	1	7	2026-12-27 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1568	AK701	27	1	7	7	2026-12-27 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1606	AK702	28	7	1	7	2026-12-28 13:00:00	175	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3325	AK709	63	1	29	20	2026-12-20 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3332	AK708	70	28	1	21	2026-12-20 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1177	AK102	2	3	1	1	2026-12-14 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-14 08:50:00	2026-12-14 10:00:00	A10
1172	AK101	1	1	3	1	2026-12-14 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-14 07:00:00	2026-12-14 08:10:00	A1
3244	AK406	78	3	2	25	2026-12-14 11:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-14 11:00:00	2026-12-14 12:15:00	A1
3243	AK405	77	2	3	25	2026-12-14 09:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-14 09:00:00	2026-12-14 10:15:00	A1
1184	AK104	4	3	1	1	2026-12-14 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-14 12:50:00	2026-12-14 14:00:00	A1
1182	AK103	3	1	3	1	2026-12-14 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-14 11:00:00	2026-12-14 12:10:00	A1
1196	AK106	6	3	1	1	2026-12-14 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-14 19:00:00	2026-12-14 20:10:00	A1
1192	AK105	5	1	3	1	2026-12-14 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-14 17:00:00	2026-12-14 18:10:00	A1
1207	AK102	2	3	1	1	2026-12-15 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-15 08:50:00	2026-12-15 10:00:00	A10
1202	AK101	1	1	3	1	2026-12-15 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-15 07:00:00	2026-12-15 08:10:00	A1
3260	AK406	78	3	2	25	2026-12-15 11:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-15 11:00:00	2026-12-15 12:15:00	A1
3259	AK405	77	2	3	25	2026-12-15 09:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-15 09:00:00	2026-12-15 10:15:00	A1
1214	AK104	4	3	1	1	2026-12-15 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-15 12:50:00	2026-12-15 14:00:00	A1
1212	AK103	3	1	3	1	2026-12-15 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-15 11:00:00	2026-12-15 12:10:00	A1
1226	AK106	6	3	1	1	2026-12-15 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-15 19:00:00	2026-12-15 20:10:00	A1
1222	AK105	5	1	3	1	2026-12-15 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-15 17:00:00	2026-12-15 18:10:00	A1
1237	AK102	2	3	1	1	2026-12-16 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-16 08:50:00	2026-12-16 10:00:00	A10
1232	AK101	1	1	3	1	2026-12-16 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-16 07:00:00	2026-12-16 08:10:00	A1
3276	AK406	78	3	2	25	2026-12-16 11:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-16 11:00:00	2026-12-16 12:15:00	A1
3275	AK405	77	2	3	25	2026-12-16 09:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-16 09:00:00	2026-12-16 10:15:00	A1
1244	AK104	4	3	1	1	2026-12-16 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-16 12:50:00	2026-12-16 14:00:00	A1
1242	AK103	3	1	3	1	2026-12-16 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-16 11:00:00	2026-12-16 12:10:00	A1
3327	AK604	65	24	1	20	2026-12-20 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A2
3326	AK603	64	1	24	20	2026-12-20 19:30:00	95	C2	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3329	AK707	67	1	28	21	2026-12-20 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-20 15:53:38.97376	2026-12-20 15:53:43.403373	C1
3337	AK802	75	25	1	24	2026-12-20 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3336	AK801	74	1	25	24	2026-12-20 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
1256	AK106	6	3	1	1	2026-12-16 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-16 19:00:00	2026-12-16 20:10:00	A1
3338	AK804	76	26	1	24	2026-12-20 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3335	AK803	73	1	26	24	2026-12-20 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3334	AK706	72	27	1	22	2026-12-20 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3333	AK705	71	1	27	22	2026-12-20 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3328	AK710	66	29	1	20	2026-12-20 14:00:00	210	C1	4200.00	9900.00	Kalkti	0	\N		2026-12-20 15:54:17.260141	\N	C2
1496	AK106	6	3	1	1	2026-12-24 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1499	AK206	12	4	1	2	2026-12-24 21:20:00	65	A1	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1497	AK205	11	1	4	2	2026-12-24 19:30:00	65	A16	1400.00	3400.00	Planlandi	0	\N		\N	\N	A1
1503	AK201	7	1	4	2	2026-12-25 07:30:00	65	A1	1300.00	3200.00	Planlandi	0	\N		\N	\N	A1
1493	AK304	16	5	1	3	2026-12-24 17:05:00	75	A1	1800.00	4400.00	Planlandi	0	\N		\N	\N	A1
1292	AK101	1	1	3	1	2026-12-18 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-18 07:00:00	2026-12-18 08:10:00	A1
3308	AK406	78	3	2	25	2026-12-18 11:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-18 11:00:00	2026-12-18 12:15:00	A1
3307	AK405	77	2	3	25	2026-12-18 09:00:00	75	A1	1250.00	1250.00	Indi	0	\N		2026-12-18 09:00:00	2026-12-18 10:15:00	A1
1304	AK104	4	3	1	1	2026-12-18 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-18 12:50:00	2026-12-18 14:00:00	A1
1302	AK103	3	1	3	1	2026-12-18 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-18 11:00:00	2026-12-18 12:10:00	A1
1316	AK106	6	3	1	1	2026-12-18 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-18 19:00:00	2026-12-18 20:10:00	A1
1312	AK105	5	1	3	1	2026-12-18 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-18 17:00:00	2026-12-18 18:10:00	A1
1598	AK701	27	1	7	7	2026-12-28 09:00:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
1410	AK704	30	8	1	7	2026-12-21 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1401	AK703	29	1	8	7	2026-12-21 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1440	AK704	30	8	1	7	2026-12-22 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1432	AK703	29	1	8	7	2026-12-22 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1470	AK704	30	8	1	7	2026-12-23 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1462	AK703	29	1	8	7	2026-12-23 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1500	AK704	30	8	1	7	2026-12-24 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1492	AK703	29	1	8	7	2026-12-24 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1530	AK704	30	8	1	7	2026-12-25 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1522	AK703	29	1	8	7	2026-12-25 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1560	AK704	30	8	1	7	2026-12-26 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1552	AK703	29	1	8	7	2026-12-26 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1590	AK704	30	8	1	7	2026-12-27 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1581	AK703	29	1	8	7	2026-12-27 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1620	AK704	30	8	1	7	2026-12-28 21:35:00	205	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
1612	AK703	29	1	8	7	2026-12-28 17:00:00	215	C1	4200.00	10500.00	Planlandi	0	\N		\N	\N	C1
3347	AK602	69	23	1	21	2026-12-21 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3346	AK601	68	1	23	21	2026-12-21 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3363	AK602	69	23	1	21	2026-12-22 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3362	AK601	68	1	23	21	2026-12-22 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3379	AK602	69	23	1	21	2026-12-23 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3378	AK601	68	1	23	21	2026-12-23 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3395	AK602	69	23	1	21	2026-12-24 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3394	AK601	68	1	23	21	2026-12-24 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3411	AK602	69	23	1	21	2026-12-25 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3410	AK601	68	1	23	21	2026-12-25 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3427	AK602	69	23	1	21	2026-12-26 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3426	AK601	68	1	23	21	2026-12-26 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3443	AK602	69	23	1	21	2026-12-27 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3442	AK601	68	1	23	21	2026-12-27 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3459	AK602	69	23	1	21	2026-12-28 10:10:00	95	A1	1650.00	4000.00	Planlandi	0	\N		\N	\N	D15
3458	AK601	68	1	23	21	2026-12-28 07:45:00	95	A16	1650.00	4000.00	Planlandi	0	\N		\N	\N	A1
3343	AK604	65	24	1	20	2026-12-21 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3342	AK603	64	1	24	20	2026-12-21 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3359	AK604	65	24	1	20	2026-12-22 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3358	AK603	64	1	24	20	2026-12-22 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3375	AK604	65	24	1	20	2026-12-23 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3374	AK603	64	1	24	20	2026-12-23 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3391	AK604	65	24	1	20	2026-12-24 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3390	AK603	64	1	24	20	2026-12-24 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3407	AK604	65	24	1	20	2026-12-25 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3406	AK603	64	1	24	20	2026-12-25 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3423	AK604	65	24	1	20	2026-12-26 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3422	AK603	64	1	24	20	2026-12-26 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3439	AK604	65	24	1	20	2026-12-27 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3438	AK603	64	1	24	20	2026-12-27 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3455	AK604	65	24	1	20	2026-12-28 21:50:00	95	A1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3454	AK603	64	1	24	20	2026-12-28 19:30:00	95	C1	1600.00	3900.00	Planlandi	0	\N		\N	\N	A1
3353	AK802	75	25	1	24	2026-12-21 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3352	AK801	74	1	25	24	2026-12-21 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3369	AK802	75	25	1	24	2026-12-22 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3368	AK801	74	1	25	24	2026-12-22 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3385	AK802	75	25	1	24	2026-12-23 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3384	AK801	74	1	25	24	2026-12-23 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3401	AK802	75	25	1	24	2026-12-24 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3400	AK801	74	1	25	24	2026-12-24 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3417	AK802	75	25	1	24	2026-12-25 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3416	AK801	74	1	25	24	2026-12-25 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3433	AK802	75	25	1	24	2026-12-26 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3432	AK801	74	1	25	24	2026-12-26 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3449	AK802	75	25	1	24	2026-12-27 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3448	AK801	74	1	25	24	2026-12-27 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3465	AK802	75	25	1	24	2026-12-28 10:50:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	B3
3464	AK801	74	1	25	24	2026-12-28 08:45:00	75	A1	1500.00	3700.00	Planlandi	0	\N		\N	\N	A1
3354	AK804	76	26	1	24	2026-12-21 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3351	AK803	73	1	26	24	2026-12-21 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3370	AK804	76	26	1	24	2026-12-22 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3367	AK803	73	1	26	24	2026-12-22 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3386	AK804	76	26	1	24	2026-12-23 16:20:00	75	A6	1550.00	3800.00	Planlandi	25	\N	Zincirleme rötar	\N	\N	A1
3383	AK803	73	1	26	24	2026-12-23 14:15:00	75	B3	1550.00	3800.00	Planlandi	40	\N	Geç gelen aktarmalı yolcular	\N	\N	A6
3402	AK804	76	26	1	24	2026-12-24 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3399	AK803	73	1	26	24	2026-12-24 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3418	AK804	76	26	1	24	2026-12-25 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3415	AK803	73	1	26	24	2026-12-25 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3434	AK804	76	26	1	24	2026-12-26 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3431	AK803	73	1	26	24	2026-12-26 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3450	AK804	76	26	1	24	2026-12-27 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3447	AK803	73	1	26	24	2026-12-27 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3466	AK804	76	26	1	24	2026-12-28 16:20:00	75	A6	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3463	AK803	73	1	26	24	2026-12-28 14:15:00	75	B3	1550.00	3800.00	Planlandi	0	\N		\N	\N	A6
3350	AK706	72	27	1	22	2026-12-21 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3349	AK705	71	1	27	22	2026-12-21 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3366	AK706	72	27	1	22	2026-12-22 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3365	AK705	71	1	27	22	2026-12-22 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3382	AK706	72	27	1	22	2026-12-23 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3381	AK705	71	1	27	22	2026-12-23 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3398	AK706	72	27	1	22	2026-12-24 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3397	AK705	71	1	27	22	2026-12-24 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3414	AK706	72	27	1	22	2026-12-25 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3413	AK705	71	1	27	22	2026-12-25 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3430	AK706	72	27	1	22	2026-12-26 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3429	AK705	71	1	27	22	2026-12-26 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3446	AK706	72	27	1	22	2026-12-27 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3445	AK705	71	1	27	22	2026-12-27 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3462	AK706	72	27	1	22	2026-12-28 14:30:00	235	C1	4900.00	11500.00	Planlandi	0	\N		\N	\N	C2
3461	AK705	71	1	27	22	2026-12-28 08:30:00	240	D19	4900.00	11500.00	Planlandi	0	\N		\N	\N	C1
3344	AK710	66	29	1	20	2026-12-21 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3341	AK709	63	1	29	20	2026-12-21 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3360	AK710	66	29	1	20	2026-12-22 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3357	AK709	63	1	29	20	2026-12-22 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3376	AK710	66	29	1	20	2026-12-23 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3373	AK709	63	1	29	20	2026-12-23 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3392	AK710	66	29	1	20	2026-12-24 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3389	AK709	63	1	29	20	2026-12-24 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3408	AK710	66	29	1	20	2026-12-25 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3405	AK709	63	1	29	20	2026-12-25 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3424	AK710	66	29	1	20	2026-12-26 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3421	AK709	63	1	29	20	2026-12-26 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3440	AK710	66	29	1	20	2026-12-27 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3437	AK709	63	1	29	20	2026-12-27 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3456	AK710	66	29	1	20	2026-12-28 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3453	AK709	63	1	29	20	2026-12-28 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
1089	AK202	8	4	1	2	2026-12-11 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-11 09:20:00	2026-12-11 10:25:00	A1
1083	AK201	7	1	4	2	2026-12-11 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-11 07:30:00	2026-12-11 08:35:00	A1
1097	AK504	24	4	1	6	2026-12-11 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-11 13:50:00	2026-12-11 14:55:00	A1
1093	AK503	23	1	4	6	2026-12-11 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-11 12:00:00	2026-12-11 13:05:00	A1
1098	AK204	10	4	1	2	2026-12-11 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-11 14:50:00	2026-12-11 15:55:00	A1
1096	AK203	9	1	4	2	2026-12-11 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-11 13:00:00	2026-12-11 14:05:00	A1
1109	AK206	12	4	1	2	2026-12-11 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-11 21:20:00	2026-12-11 22:25:00	A1
1107	AK205	11	1	4	2	2026-12-11 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-11 19:30:00	2026-12-11 20:35:00	A1
1119	AK202	8	4	1	2	2026-12-12 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-12 09:20:00	2026-12-12 10:25:00	A1
1113	AK201	7	1	4	2	2026-12-12 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-12 07:30:00	2026-12-12 08:35:00	A1
1127	AK504	24	4	1	6	2026-12-12 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-12 13:50:00	2026-12-12 14:55:00	A1
1123	AK503	23	1	4	6	2026-12-12 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-12 12:00:00	2026-12-12 13:05:00	A1
1128	AK204	10	4	1	2	2026-12-12 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-12 14:50:00	2026-12-12 15:55:00	A1
1125	AK203	9	1	4	2	2026-12-12 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-12 13:00:00	2026-12-12 14:05:00	A1
1139	AK206	12	4	1	2	2026-12-12 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-12 21:20:00	2026-12-12 22:25:00	A1
1137	AK205	11	1	4	2	2026-12-12 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-12 19:30:00	2026-12-12 20:35:00	A1
1149	AK202	8	4	1	2	2026-12-13 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-13 09:20:00	2026-12-13 10:25:00	A1
1143	AK201	7	1	4	2	2026-12-13 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-13 07:30:00	2026-12-13 08:35:00	A1
1157	AK504	24	4	1	6	2026-12-13 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-13 13:50:00	2026-12-13 14:55:00	A1
1153	AK503	23	1	4	6	2026-12-13 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-13 12:00:00	2026-12-13 13:05:00	A1
1158	AK204	10	4	1	2	2026-12-13 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-13 14:50:00	2026-12-13 15:55:00	A1
1155	AK203	9	1	4	2	2026-12-13 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-13 13:00:00	2026-12-13 14:05:00	A1
1169	AK206	12	4	1	2	2026-12-13 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-13 21:20:00	2026-12-13 22:25:00	A1
1167	AK205	11	1	4	2	2026-12-13 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-13 19:30:00	2026-12-13 20:35:00	A1
1179	AK202	8	4	1	2	2026-12-14 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-14 09:20:00	2026-12-14 10:25:00	A1
1173	AK201	7	1	4	2	2026-12-14 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-14 07:30:00	2026-12-14 08:35:00	A1
1187	AK504	24	4	1	6	2026-12-14 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-14 13:50:00	2026-12-14 14:55:00	A1
1183	AK503	23	1	4	6	2026-12-14 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-14 12:00:00	2026-12-14 13:05:00	A1
1188	AK204	10	4	1	2	2026-12-14 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-14 14:50:00	2026-12-14 15:55:00	A1
1186	AK203	9	1	4	2	2026-12-14 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-14 13:00:00	2026-12-14 14:05:00	A1
1199	AK206	12	4	1	2	2026-12-14 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-14 21:20:00	2026-12-14 22:25:00	A1
1197	AK205	11	1	4	2	2026-12-14 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-14 19:30:00	2026-12-14 20:35:00	A1
1209	AK202	8	4	1	2	2026-12-15 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-15 09:20:00	2026-12-15 10:25:00	A1
1203	AK201	7	1	4	2	2026-12-15 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-15 07:30:00	2026-12-15 08:35:00	A1
1217	AK504	24	4	1	6	2026-12-15 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-15 13:50:00	2026-12-15 14:55:00	A1
1213	AK503	23	1	4	6	2026-12-15 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-15 12:00:00	2026-12-15 13:05:00	A1
1218	AK204	10	4	1	2	2026-12-15 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-15 14:50:00	2026-12-15 15:55:00	A1
1216	AK203	9	1	4	2	2026-12-15 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-15 13:00:00	2026-12-15 14:05:00	A1
1229	AK206	12	4	1	2	2026-12-15 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-15 21:20:00	2026-12-15 22:25:00	A1
1227	AK205	11	1	4	2	2026-12-15 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-15 19:30:00	2026-12-15 20:35:00	A1
1239	AK202	8	4	1	2	2026-12-16 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-16 09:20:00	2026-12-16 10:25:00	A1
1233	AK201	7	1	4	2	2026-12-16 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-16 07:30:00	2026-12-16 08:35:00	A1
1247	AK504	24	4	1	6	2026-12-16 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-16 13:50:00	2026-12-16 14:55:00	A1
1243	AK503	23	1	4	6	2026-12-16 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-16 12:00:00	2026-12-16 13:05:00	A1
1248	AK204	10	4	1	2	2026-12-16 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-16 14:50:00	2026-12-16 15:55:00	A1
1246	AK203	9	1	4	2	2026-12-16 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-16 13:00:00	2026-12-16 14:05:00	A1
1259	AK206	12	4	1	2	2026-12-16 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-16 21:20:00	2026-12-16 22:25:00	A1
1257	AK205	11	1	4	2	2026-12-16 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-16 19:30:00	2026-12-16 20:35:00	A1
1269	AK202	8	4	1	2	2026-12-17 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-17 09:20:00	2026-12-17 10:25:00	A1
1263	AK201	7	1	4	2	2026-12-17 07:30:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-17 07:30:00	2026-12-17 08:35:00	A1
1277	AK504	24	4	1	6	2026-12-17 13:50:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-17 13:50:00	2026-12-17 14:55:00	A1
1273	AK503	23	1	4	6	2026-12-17 12:00:00	65	A16	1300.00	3200.00	Indi	0	\N		2026-12-17 12:00:00	2026-12-17 13:05:00	A1
1278	AK204	10	4	1	2	2026-12-17 14:50:00	65	A1	1250.00	3100.00	Indi	0	\N		2026-12-17 14:50:00	2026-12-17 15:55:00	A1
1276	AK203	9	1	4	2	2026-12-17 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-17 13:00:00	2026-12-17 14:05:00	A1
1289	AK206	12	4	1	2	2026-12-17 21:20:00	65	A1	1400.00	3400.00	Indi	0	\N		2026-12-17 21:20:00	2026-12-17 22:25:00	A1
1287	AK205	11	1	4	2	2026-12-17 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-17 19:30:00	2026-12-17 20:35:00	A1
1299	AK202	8	4	1	2	2026-12-18 09:20:00	65	A1	1300.00	3200.00	Indi	0	\N		2026-12-18 09:20:00	2026-12-18 10:25:00	A1
1086	AK502	22	5	1	6	2026-12-11 08:35:00	75	A1	1700.00	4200.00	Indi	0	\N		2026-12-11 08:35:00	2026-12-11 09:50:00	A16
1081	AK501	21	1	5	6	2026-12-11 06:30:00	75	A10	1700.00	4200.00	Indi	0	\N		2026-12-11 06:30:00	2026-12-11 07:45:00	A1
1090	AK302	14	5	1	3	2026-12-11 10:05:00	75	A1	1750.00	4300.00	Indi	0	\N		2026-12-11 10:05:00	2026-12-11 11:20:00	A1
1084	AK301	13	1	5	3	2026-12-11 08:00:00	75	A4	1750.00	4300.00	Indi	0	\N		2026-12-11 08:00:00	2026-12-11 09:15:00	A1
1103	AK304	16	5	1	3	2026-12-11 17:05:00	75	A1	1800.00	4400.00	Indi	0	\N		2026-12-11 17:05:00	2026-12-11 18:20:00	A1
1099	AK303	15	1	5	3	2026-12-11 15:00:00	75	A10	1800.00	4400.00	Indi	0	\N		2026-12-11 15:00:00	2026-12-11 16:15:00	A1
1091	AK402	18	6	1	4	2026-12-11 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-11 10:40:00	2026-12-11 12:20:00	A1
1085	AK401	17	1	6	4	2026-12-11 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-11 08:15:00	2026-12-11 09:50:00	A1
1104	AK404	20	6	1	4	2026-12-11 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-11 17:25:00	2026-12-11 19:05:00	A1
1100	AK403	19	1	6	4	2026-12-11 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-11 15:00:00	2026-12-11 16:35:00	A1
1121	AK402	18	6	1	4	2026-12-12 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-12 10:40:00	2026-12-12 12:20:00	A1
1115	AK401	17	1	6	4	2026-12-12 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-12 08:15:00	2026-12-12 09:50:00	A1
1134	AK404	20	6	1	4	2026-12-12 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-12 17:25:00	2026-12-12 19:05:00	A1
1129	AK403	19	1	6	4	2026-12-12 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-12 15:00:00	2026-12-12 16:35:00	A1
1151	AK402	18	6	1	4	2026-12-13 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-13 10:40:00	2026-12-13 12:20:00	A1
1145	AK401	17	1	6	4	2026-12-13 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-13 08:15:00	2026-12-13 09:50:00	A1
1164	AK404	20	6	1	4	2026-12-13 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-13 17:25:00	2026-12-13 19:05:00	A1
1160	AK403	19	1	6	4	2026-12-13 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-13 15:00:00	2026-12-13 16:35:00	A1
1181	AK402	18	6	1	4	2026-12-14 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-14 10:40:00	2026-12-14 12:20:00	A1
1175	AK401	17	1	6	4	2026-12-14 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-14 08:15:00	2026-12-14 09:50:00	A1
1194	AK404	20	6	1	4	2026-12-14 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-14 17:25:00	2026-12-14 19:05:00	A1
1189	AK403	19	1	6	4	2026-12-14 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-14 15:00:00	2026-12-14 16:35:00	A1
1211	AK402	18	6	1	4	2026-12-15 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-15 10:40:00	2026-12-15 12:20:00	A1
1205	AK401	17	1	6	4	2026-12-15 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-15 08:15:00	2026-12-15 09:50:00	A1
1224	AK404	20	6	1	4	2026-12-15 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-15 17:25:00	2026-12-15 19:05:00	A1
1219	AK403	19	1	6	4	2026-12-15 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-15 15:00:00	2026-12-15 16:35:00	A1
1241	AK402	18	6	1	4	2026-12-16 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-16 10:40:00	2026-12-16 12:20:00	A1
1235	AK401	17	1	6	4	2026-12-16 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-16 08:15:00	2026-12-16 09:50:00	A1
1254	AK404	20	6	1	4	2026-12-16 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-16 17:25:00	2026-12-16 19:05:00	A1
1250	AK403	19	1	6	4	2026-12-16 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-16 15:00:00	2026-12-16 16:35:00	A1
1271	AK402	18	6	1	4	2026-12-17 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-17 10:40:00	2026-12-17 12:20:00	A1
1265	AK401	17	1	6	4	2026-12-17 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-17 08:15:00	2026-12-17 09:50:00	A1
1284	AK404	20	6	1	4	2026-12-17 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-17 17:25:00	2026-12-17 19:05:00	A1
1279	AK403	19	1	6	4	2026-12-17 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-17 15:00:00	2026-12-17 16:35:00	A1
1301	AK402	18	6	1	4	2026-12-18 10:40:00	100	A1	1600.00	1600.00	Indi	0	\N		2026-12-18 10:40:00	2026-12-18 12:20:00	A1
1295	AK401	17	1	6	4	2026-12-18 08:15:00	95	A2	1600.00	1600.00	Indi	0	\N		2026-12-18 08:15:00	2026-12-18 09:50:00	A1
1314	AK404	20	6	1	4	2026-12-18 17:25:00	100	A1	1650.00	1650.00	Indi	0	\N		2026-12-18 17:25:00	2026-12-18 19:05:00	A1
1309	AK403	19	1	6	4	2026-12-18 15:00:00	95	A4	1650.00	1650.00	Indi	0	\N		2026-12-18 15:00:00	2026-12-18 16:35:00	A1
1095	AK702	28	7	1	7	2026-12-11 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-11 13:00:00	2026-12-11 15:55:00	C1
1088	AK701	27	1	7	7	2026-12-11 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-11 09:00:00	2026-12-11 12:00:00	C1
1126	AK702	28	7	1	7	2026-12-12 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-12 13:00:00	2026-12-12 15:55:00	C1
1118	AK701	27	1	7	7	2026-12-12 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-12 09:00:00	2026-12-12 12:00:00	C1
1156	AK702	28	7	1	7	2026-12-13 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-13 13:00:00	2026-12-13 15:55:00	C1
1148	AK701	27	1	7	7	2026-12-13 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-13 09:00:00	2026-12-13 12:00:00	C1
1185	AK702	28	7	1	7	2026-12-14 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-14 13:00:00	2026-12-14 15:55:00	C1
1178	AK701	27	1	7	7	2026-12-14 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-14 09:00:00	2026-12-14 12:00:00	C1
1215	AK702	28	7	1	7	2026-12-15 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-15 13:00:00	2026-12-15 15:55:00	C1
1208	AK701	27	1	7	7	2026-12-15 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-15 09:00:00	2026-12-15 12:00:00	C1
1245	AK702	28	7	1	7	2026-12-16 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-16 13:00:00	2026-12-16 15:55:00	C1
1238	AK701	27	1	7	7	2026-12-16 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-16 09:00:00	2026-12-16 12:00:00	C1
1275	AK702	28	7	1	7	2026-12-17 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-17 13:00:00	2026-12-17 15:55:00	C1
1268	AK701	27	1	7	7	2026-12-17 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-17 09:00:00	2026-12-17 12:00:00	C1
1305	AK702	28	7	1	7	2026-12-18 13:00:00	175	C1	3900.00	9500.00	Indi	0	\N		2026-12-18 13:00:00	2026-12-18 15:55:00	C1
1298	AK701	27	1	7	7	2026-12-18 09:00:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-18 09:00:00	2026-12-18 12:00:00	C1
1110	AK704	30	8	1	7	2026-12-11 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-11 21:35:00	2026-12-12 01:00:00	C1
1102	AK703	29	1	8	7	2026-12-11 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-11 17:00:00	2026-12-11 20:35:00	C1
1140	AK704	30	8	1	7	2026-12-12 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-12 21:35:00	2026-12-13 01:00:00	C1
1132	AK703	29	1	8	7	2026-12-12 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-12 17:00:00	2026-12-12 20:35:00	C1
1170	AK704	30	8	1	7	2026-12-13 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-13 21:35:00	2026-12-14 01:00:00	C1
1162	AK703	29	1	8	7	2026-12-13 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-13 17:00:00	2026-12-13 20:35:00	C1
1200	AK704	30	8	1	7	2026-12-14 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-14 21:35:00	2026-12-15 01:00:00	C1
1191	AK703	29	1	8	7	2026-12-14 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-14 17:00:00	2026-12-14 20:35:00	C1
1230	AK704	30	8	1	7	2026-12-15 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-15 21:35:00	2026-12-16 01:00:00	C1
1221	AK703	29	1	8	7	2026-12-15 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-15 17:00:00	2026-12-15 20:35:00	C1
1260	AK704	30	8	1	7	2026-12-16 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-16 21:35:00	2026-12-17 01:00:00	C1
1252	AK703	29	1	8	7	2026-12-16 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-16 17:00:00	2026-12-16 20:35:00	C1
1290	AK704	30	8	1	7	2026-12-17 21:35:00	205	C1	4200.00	10500.00	Indi	0	\N		2026-12-17 21:35:00	2026-12-18 01:00:00	C1
1281	AK703	29	1	8	7	2026-12-17 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-17 17:00:00	2026-12-17 20:35:00	C1
1311	AK703	29	1	8	7	2026-12-18 17:00:00	215	C1	4200.00	10500.00	Indi	0	\N		2026-12-18 17:00:00	2026-12-18 20:35:00	C1
3235	AK602	69	23	1	21	2026-12-14 10:10:00	95	A1	1650.00	4000.00	Indi	0	\N		2026-12-14 10:10:00	2026-12-14 11:45:00	D15
3234	AK601	68	1	23	21	2026-12-14 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-14 07:45:00	2026-12-14 09:20:00	A1
3251	AK602	69	23	1	21	2026-12-15 10:10:00	95	A1	1650.00	4000.00	Indi	0	\N		2026-12-15 10:10:00	2026-12-15 11:45:00	D15
3250	AK601	68	1	23	21	2026-12-15 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-15 07:45:00	2026-12-15 09:20:00	A1
3267	AK602	69	23	1	21	2026-12-16 10:10:00	95	A1	1650.00	4000.00	Indi	0	\N		2026-12-16 10:10:00	2026-12-16 11:45:00	D15
3266	AK601	68	1	23	21	2026-12-16 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-16 07:45:00	2026-12-16 09:20:00	A1
3283	AK602	69	23	1	21	2026-12-17 10:10:00	95	A1	1650.00	4000.00	Indi	0	\N		2026-12-17 10:10:00	2026-12-17 11:45:00	D15
3282	AK601	68	1	23	21	2026-12-17 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-17 07:45:00	2026-12-17 09:20:00	A1
3299	AK602	69	23	1	21	2026-12-18 10:10:00	95	A1	1650.00	4000.00	Indi	0	\N		2026-12-18 10:10:00	2026-12-18 11:45:00	D15
3298	AK601	68	1	23	21	2026-12-18 07:45:00	95	A16	1650.00	4000.00	Indi	0	\N		2026-12-18 07:45:00	2026-12-18 09:20:00	A1
3231	AK604	65	24	1	20	2026-12-14 21:50:00	95	A1	1600.00	3900.00	Indi	0	\N		2026-12-14 21:50:00	2026-12-14 23:25:00	A1
3230	AK603	64	1	24	20	2026-12-14 19:30:00	95	C1	1600.00	3900.00	Indi	0	\N		2026-12-14 19:30:00	2026-12-14 21:05:00	A1
3247	AK604	65	24	1	20	2026-12-15 21:50:00	95	A1	1600.00	3900.00	Indi	0	\N		2026-12-15 21:50:00	2026-12-15 23:25:00	A1
3246	AK603	64	1	24	20	2026-12-15 19:30:00	95	C1	1600.00	3900.00	Indi	0	\N		2026-12-15 19:30:00	2026-12-15 21:05:00	A1
3263	AK604	65	24	1	20	2026-12-16 21:50:00	95	A1	1600.00	3900.00	Indi	0	\N		2026-12-16 21:50:00	2026-12-16 23:25:00	A1
3262	AK603	64	1	24	20	2026-12-16 19:30:00	95	C1	1600.00	3900.00	Indi	0	\N		2026-12-16 19:30:00	2026-12-16 21:05:00	A1
3279	AK604	65	24	1	20	2026-12-17 21:50:00	95	A1	1600.00	3900.00	Indi	0	\N		2026-12-17 21:50:00	2026-12-17 23:25:00	A1
3278	AK603	64	1	24	20	2026-12-17 19:30:00	95	C1	1600.00	3900.00	Indi	0	\N		2026-12-17 19:30:00	2026-12-17 21:05:00	A1
3294	AK603	64	1	24	20	2026-12-18 19:30:00	95	C1	1600.00	3900.00	Indi	0	\N		2026-12-18 19:30:00	2026-12-18 21:05:00	A1
3241	AK802	75	25	1	24	2026-12-14 10:50:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-14 10:50:00	2026-12-14 12:05:00	B3
3240	AK801	74	1	25	24	2026-12-14 08:45:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-14 08:45:00	2026-12-14 10:00:00	A1
3257	AK802	75	25	1	24	2026-12-15 10:50:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-15 10:50:00	2026-12-15 12:05:00	B3
3256	AK801	74	1	25	24	2026-12-15 08:45:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-15 08:45:00	2026-12-15 10:00:00	A1
3273	AK802	75	25	1	24	2026-12-16 10:50:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-16 10:50:00	2026-12-16 12:05:00	B3
3272	AK801	74	1	25	24	2026-12-16 08:45:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-16 08:45:00	2026-12-16 10:00:00	A1
3289	AK802	75	25	1	24	2026-12-17 10:50:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-17 10:50:00	2026-12-17 12:05:00	B3
3288	AK801	74	1	25	24	2026-12-17 08:45:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-17 08:45:00	2026-12-17 10:00:00	A1
3305	AK802	75	25	1	24	2026-12-18 10:50:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-18 10:50:00	2026-12-18 12:05:00	B3
3304	AK801	74	1	25	24	2026-12-18 08:45:00	75	A1	1500.00	3700.00	Indi	0	\N		2026-12-18 08:45:00	2026-12-18 10:00:00	A1
1417	AK102	2	3	1	1	2026-12-22 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
1412	AK101	1	1	3	1	2026-12-22 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
3372	AK406	78	3	2	25	2026-12-22 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1442	AK101	1	1	3	1	2026-12-23 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1472	AK101	1	1	3	1	2026-12-24 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1502	AK101	1	1	3	1	2026-12-25 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
3242	AK804	76	26	1	24	2026-12-14 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-14 16:20:00	2026-12-14 17:35:00	A1
3239	AK803	73	1	26	24	2026-12-14 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-14 14:15:00	2026-12-14 15:30:00	A6
3258	AK804	76	26	1	24	2026-12-15 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-15 16:20:00	2026-12-15 17:35:00	A1
3255	AK803	73	1	26	24	2026-12-15 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-15 14:15:00	2026-12-15 15:30:00	A6
3274	AK804	76	26	1	24	2026-12-16 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-16 16:20:00	2026-12-16 17:35:00	A1
3271	AK803	73	1	26	24	2026-12-16 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-16 14:15:00	2026-12-16 15:30:00	A6
3290	AK804	76	26	1	24	2026-12-17 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-17 16:20:00	2026-12-17 17:35:00	A1
3287	AK803	73	1	26	24	2026-12-17 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-17 14:15:00	2026-12-17 15:30:00	A6
3306	AK804	76	26	1	24	2026-12-18 16:20:00	75	A6	1550.00	3800.00	Indi	0	\N		2026-12-18 16:20:00	2026-12-18 17:35:00	A1
3303	AK803	73	1	26	24	2026-12-18 14:15:00	75	B3	1550.00	3800.00	Indi	0	\N		2026-12-18 14:15:00	2026-12-18 15:30:00	A6
3238	AK706	72	27	1	22	2026-12-14 14:30:00	235	C1	4900.00	11500.00	Indi	0	\N		2026-12-14 14:30:00	2026-12-14 18:25:00	C2
1532	AK101	1	1	3	1	2026-12-26 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
1562	AK101	1	1	3	1	2026-12-27 07:00:00	70	A4	2390.00	5934.00	Planlandi	0	\N		\N	\N	A1
3237	AK705	71	1	27	22	2026-12-14 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-14 08:30:00	2026-12-14 12:30:00	C1
3254	AK706	72	27	1	22	2026-12-15 14:30:00	235	C1	4900.00	11500.00	Indi	0	\N		2026-12-15 14:30:00	2026-12-15 18:25:00	C2
3253	AK705	71	1	27	22	2026-12-15 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-15 08:30:00	2026-12-15 12:30:00	C1
3270	AK706	72	27	1	22	2026-12-16 14:30:00	235	C1	4900.00	11500.00	Indi	0	\N		2026-12-16 14:30:00	2026-12-16 18:25:00	C2
3269	AK705	71	1	27	22	2026-12-16 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-16 08:30:00	2026-12-16 12:30:00	C1
3286	AK706	72	27	1	22	2026-12-17 14:30:00	235	C1	4900.00	11500.00	Indi	0	\N		2026-12-17 14:30:00	2026-12-17 18:25:00	C2
3285	AK705	71	1	27	22	2026-12-17 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-17 08:30:00	2026-12-17 12:30:00	C1
3302	AK706	72	27	1	22	2026-12-18 14:30:00	235	C1	4900.00	11500.00	Indi	0	\N		2026-12-18 14:30:00	2026-12-18 18:25:00	C2
3301	AK705	71	1	27	22	2026-12-18 08:30:00	240	D19	4900.00	11500.00	Indi	0	\N		2026-12-18 08:30:00	2026-12-18 12:30:00	C1
3236	AK708	70	28	1	21	2026-12-14 18:30:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-14 18:30:00	2026-12-14 21:30:00	C1
3233	AK707	67	1	28	21	2026-12-14 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-14 14:00:00	2026-12-14 17:05:00	C1
3252	AK708	70	28	1	21	2026-12-15 18:30:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-15 18:30:00	2026-12-15 21:30:00	C1
3249	AK707	67	1	28	21	2026-12-15 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-15 14:00:00	2026-12-15 17:05:00	C1
3268	AK708	70	28	1	21	2026-12-16 18:30:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-16 18:30:00	2026-12-16 21:30:00	C1
3265	AK707	67	1	28	21	2026-12-16 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-16 14:00:00	2026-12-16 17:05:00	C1
3284	AK708	70	28	1	21	2026-12-17 18:30:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-17 18:30:00	2026-12-17 21:30:00	C1
3281	AK707	67	1	28	21	2026-12-17 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-17 14:00:00	2026-12-17 17:05:00	C1
3300	AK708	70	28	1	21	2026-12-18 18:30:00	180	C1	3900.00	9500.00	Indi	0	\N		2026-12-18 18:30:00	2026-12-18 21:30:00	C1
3297	AK707	67	1	28	21	2026-12-18 14:00:00	185	D15	3900.00	9500.00	Indi	0	\N		2026-12-18 14:00:00	2026-12-18 17:05:00	C1
1572	AK103	3	1	3	1	2026-12-27 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1586	AK106	6	3	1	1	2026-12-27 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1582	AK105	5	1	3	1	2026-12-27 17:00:00	70	A16	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
1597	AK102	2	3	1	1	2026-12-28 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3468	AK406	78	3	2	25	2026-12-28 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3467	AK405	77	2	3	25	2026-12-28 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3232	AK710	66	29	1	20	2026-12-14 14:00:00	210	C1	4200.00	9900.00	Indi	0	\N		2026-12-14 14:00:00	2026-12-14 17:30:00	C1
3229	AK709	63	1	29	20	2026-12-14 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-14 09:00:00	2026-12-14 12:35:00	C1
3248	AK710	66	29	1	20	2026-12-15 14:00:00	210	C1	4200.00	9900.00	Indi	0	\N		2026-12-15 14:00:00	2026-12-15 17:30:00	C1
3245	AK709	63	1	29	20	2026-12-15 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-15 09:00:00	2026-12-15 12:35:00	C1
3264	AK710	66	29	1	20	2026-12-16 14:00:00	210	C1	4200.00	9900.00	Indi	0	\N		2026-12-16 14:00:00	2026-12-16 17:30:00	C1
3261	AK709	63	1	29	20	2026-12-16 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-16 09:00:00	2026-12-16 12:35:00	C1
3280	AK710	66	29	1	20	2026-12-17 14:00:00	210	C1	4200.00	9900.00	Indi	0	\N		2026-12-17 14:00:00	2026-12-17 17:30:00	C1
3277	AK709	63	1	29	20	2026-12-17 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-17 09:00:00	2026-12-17 12:35:00	C1
3296	AK710	66	29	1	20	2026-12-18 14:00:00	210	C1	4200.00	9900.00	Indi	0	\N		2026-12-18 14:00:00	2026-12-18 17:30:00	C1
3293	AK709	63	1	29	20	2026-12-18 09:00:00	215	D11	4200.00	9900.00	Indi	0	\N		2026-12-18 09:00:00	2026-12-18 12:35:00	C1
1777	AK102	2	3	1	1	2027-01-03 08:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A10
3564	AK406	78	3	2	25	2027-01-03 11:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
3563	AK405	77	2	3	25	2027-01-03 09:00:00	75	A1	1250.00	1250.00	Planlandi	0	\N		\N	\N	A1
1784	AK104	4	3	1	1	2027-01-03 12:50:00	70	A1	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1782	AK103	3	1	3	1	2027-01-03 11:00:00	70	A10	1450.00	3600.00	Planlandi	0	\N		\N	\N	A1
1796	AK106	6	3	1	1	2027-01-03 19:00:00	70	A1	1550.00	3800.00	Planlandi	0	\N		\N	\N	A1
3485	AK709	63	1	29	20	2026-12-30 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3504	AK710	66	29	1	20	2026-12-31 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3501	AK709	63	1	29	20	2026-12-31 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3520	AK710	66	29	1	20	2027-01-01 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3517	AK709	63	1	29	20	2027-01-01 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3536	AK710	66	29	1	20	2027-01-02 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3533	AK709	63	1	29	20	2027-01-02 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3552	AK710	66	29	1	20	2027-01-03 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3549	AK709	63	1	29	20	2027-01-03 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3568	AK710	66	29	1	20	2027-01-04 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3565	AK709	63	1	29	20	2027-01-04 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3584	AK710	66	29	1	20	2027-01-05 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3581	AK709	63	1	29	20	2027-01-05 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3600	AK710	66	29	1	20	2027-01-06 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3597	AK709	63	1	29	20	2027-01-06 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3616	AK710	66	29	1	20	2027-01-07 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3613	AK709	63	1	29	20	2027-01-07 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3632	AK710	66	29	1	20	2027-01-08 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3629	AK709	63	1	29	20	2027-01-08 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3648	AK710	66	29	1	20	2027-01-09 14:00:00	210	C1	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
3645	AK709	63	1	29	20	2027-01-09 09:00:00	215	D11	4200.00	9900.00	Planlandi	0	\N		\N	\N	C1
1087	AK102	2	3	1	1	2026-12-11 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-11 08:50:00	2026-12-11 10:00:00	A10
1082	AK101	1	1	3	1	2026-12-11 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-11 07:00:00	2026-12-11 08:10:00	A1
1094	AK104	4	3	1	1	2026-12-11 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-11 12:50:00	2026-12-11 14:00:00	A1
1092	AK103	3	1	3	1	2026-12-11 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-11 11:00:00	2026-12-11 12:10:00	A1
1106	AK106	6	3	1	1	2026-12-11 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-11 19:00:00	2026-12-11 20:10:00	A1
1101	AK105	5	1	3	1	2026-12-11 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-11 17:00:00	2026-12-11 18:10:00	A1
1117	AK102	2	3	1	1	2026-12-12 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-12 08:50:00	2026-12-12 10:00:00	A10
1112	AK101	1	1	3	1	2026-12-12 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-12 07:00:00	2026-12-12 08:10:00	A1
1124	AK104	4	3	1	1	2026-12-12 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-12 12:50:00	2026-12-12 14:00:00	A1
1122	AK103	3	1	3	1	2026-12-12 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-12 11:00:00	2026-12-12 12:10:00	A1
1136	AK106	6	3	1	1	2026-12-12 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-12 19:00:00	2026-12-12 20:10:00	A1
1131	AK105	5	1	3	1	2026-12-12 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-12 17:00:00	2026-12-12 18:10:00	A1
1147	AK102	2	3	1	1	2026-12-13 08:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-13 08:50:00	2026-12-13 10:00:00	A10
1142	AK101	1	1	3	1	2026-12-13 07:00:00	70	A4	1450.00	3600.00	Indi	0	\N		2026-12-13 07:00:00	2026-12-13 08:10:00	A1
1154	AK104	4	3	1	1	2026-12-13 12:50:00	70	A1	1450.00	3600.00	Indi	0	\N		2026-12-13 12:50:00	2026-12-13 14:00:00	A1
1152	AK103	3	1	3	1	2026-12-13 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-13 11:00:00	2026-12-13 12:10:00	A1
1166	AK106	6	3	1	1	2026-12-13 19:00:00	70	A1	1550.00	3800.00	Indi	0	\N		2026-12-13 19:00:00	2026-12-13 20:10:00	A1
1161	AK105	5	1	3	1	2026-12-13 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-13 17:00:00	2026-12-13 18:10:00	A1
1038	AK204	10	4	1	2	2026-12-09 14:50:00	65	B13	1250.00	3100.00	Iptal	0	\N	Hava muhalefeti nedeniyle iptal	\N	\N	\N
3348	AK708	70	28	1	21	2026-12-21 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3345	AK707	67	1	28	21	2026-12-21 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3364	AK708	70	28	1	21	2026-12-22 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3361	AK707	67	1	28	21	2026-12-22 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3380	AK708	70	28	1	21	2026-12-23 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3377	AK707	67	1	28	21	2026-12-23 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3396	AK708	70	28	1	21	2026-12-24 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3393	AK707	67	1	28	21	2026-12-24 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3412	AK708	70	28	1	21	2026-12-25 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3409	AK707	67	1	28	21	2026-12-25 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3428	AK708	70	28	1	21	2026-12-26 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3425	AK707	67	1	28	21	2026-12-26 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3444	AK708	70	28	1	21	2026-12-27 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3441	AK707	67	1	28	21	2026-12-27 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3460	AK708	70	28	1	21	2026-12-28 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3457	AK707	67	1	28	21	2026-12-28 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3476	AK708	70	28	1	21	2026-12-29 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3473	AK707	67	1	28	21	2026-12-29 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3492	AK708	70	28	1	21	2026-12-30 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3489	AK707	67	1	28	21	2026-12-30 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3508	AK708	70	28	1	21	2026-12-31 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3505	AK707	67	1	28	21	2026-12-31 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3524	AK708	70	28	1	21	2027-01-01 18:30:00	180	C1	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
3521	AK707	67	1	28	21	2027-01-01 14:00:00	185	D15	3900.00	9500.00	Planlandi	0	\N		\N	\N	C1
931	AK501	21	1	5	6	2026-12-06 06:30:00	75	A10	1700.00	4200.00	Indi	1	\N		2026-12-06 06:31:00	2026-12-06 07:44:00	\N
932	AK101	1	1	3	1	2026-12-06 07:00:00	70	A4	1450.00	3600.00	Indi	8	\N		2026-12-06 07:08:00	2026-12-06 08:18:00	\N
933	AK201	7	1	4	2	2026-12-06 07:30:00	65	A4	1300.00	3200.00	Indi	6	\N		2026-12-06 07:36:00	2026-12-06 08:43:00	\N
934	AK301	13	1	5	3	2026-12-06 08:00:00	75	A4	1750.00	4300.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-06 08:19:00	2026-12-06 09:38:00	\N
935	AK401	17	1	6	4	2026-12-06 08:15:00	95	A16	1600.00	1600.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-06 08:38:00	2026-12-06 10:08:00	\N
936	AK502	22	5	1	6	2026-12-06 08:35:00	75	B13	1700.00	4200.00	Indi	0	\N		2026-12-06 08:35:00	2026-12-06 09:47:00	\N
937	AK102	2	3	1	1	2026-12-06 08:50:00	70	B7	1450.00	3600.00	Indi	7	\N		2026-12-06 08:57:00	2026-12-06 10:06:00	\N
938	AK701	27	1	7	7	2026-12-06 09:00:00	180	A10	3900.00	9500.00	Indi	5	\N		2026-12-06 09:05:00	2026-12-06 12:06:00	\N
939	AK202	8	4	1	2	2026-12-06 09:20:00	65	B7	1300.00	3200.00	Indi	3	\N		2026-12-06 09:23:00	2026-12-06 10:31:00	\N
940	AK302	14	5	1	3	2026-12-06 10:05:00	75	B7	1750.00	4300.00	Indi	1	\N		2026-12-06 10:06:00	2026-12-06 11:26:00	\N
941	AK402	18	6	1	4	2026-12-06 10:40:00	100	B1	1600.00	1600.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-06 11:07:00	2026-12-06 12:43:00	\N
942	AK103	3	1	3	1	2026-12-06 11:00:00	70	A10	1450.00	3600.00	Indi	34	93	Önceki uçuştan geç gelen uçak	2026-12-06 11:34:00	2026-12-06 12:42:00	\N
943	AK503	23	1	4	6	2026-12-06 12:00:00	65	A16	1300.00	3200.00	Indi	4	\N		2026-12-06 12:04:00	2026-12-06 13:09:00	\N
944	AK104	4	3	1	1	2026-12-06 12:50:00	70	B13	1450.00	3600.00	Indi	2	\N		2026-12-06 12:52:00	2026-12-06 14:04:00	\N
945	AK203	9	1	4	2	2026-12-06 13:00:00	65	A10	1250.00	3100.00	Indi	0	\N		2026-12-06 13:00:00	2026-12-06 14:09:00	\N
946	AK702	28	7	1	7	2026-12-06 13:00:00	175	B13	3900.00	9500.00	Indi	7	\N		2026-12-06 13:07:00	2026-12-06 15:57:00	\N
947	AK504	24	4	1	6	2026-12-06 13:50:00	65	B1	1300.00	3200.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-06 14:37:00	2026-12-06 15:39:00	\N
948	AK204	10	4	1	2	2026-12-06 14:50:00	65	B13	1250.00	3100.00	Indi	46	41	Teknik arıza	2026-12-06 15:36:00	2026-12-06 16:40:00	\N
949	AK403	19	1	6	4	2026-12-06 15:00:00	95	A4	1650.00	1650.00	Indi	1	\N		2026-12-06 15:01:00	2026-12-06 16:37:00	\N
950	AK303	15	1	5	3	2026-12-06 15:00:00	75	A10	1800.00	4400.00	Indi	8	\N		2026-12-06 15:08:00	2026-12-06 16:26:00	\N
951	AK703	29	1	8	7	2026-12-06 17:00:00	215	A16	4200.00	10500.00	Indi	6	\N		2026-12-06 17:06:00	2026-12-06 20:46:00	\N
952	AK105	5	1	3	1	2026-12-06 17:00:00	70	A16	1550.00	3800.00	Indi	4	\N		2026-12-06 17:04:00	2026-12-06 18:10:00	\N
953	AK304	16	5	1	3	2026-12-06 17:05:00	75	B13	1800.00	4400.00	Indi	2	\N		2026-12-06 17:07:00	2026-12-06 18:20:00	\N
954	AK404	20	6	1	4	2026-12-06 17:25:00	100	B7	1650.00	1650.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-06 17:44:00	2026-12-06 19:24:00	\N
955	AK505	25	1	5	6	2026-12-06 18:00:00	75	A4	1750.00	4300.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-06 18:23:00	2026-12-06 19:40:00	\N
956	AK106	6	3	1	1	2026-12-06 19:00:00	70	B1	1550.00	3800.00	Indi	5	\N		2026-12-06 19:05:00	2026-12-06 20:19:00	\N
957	AK205	11	1	4	2	2026-12-06 19:30:00	65	A16	1400.00	3400.00	Indi	3	\N		2026-12-06 19:33:00	2026-12-06 20:33:00	\N
958	AK506	26	5	1	6	2026-12-06 20:05:00	75	B7	1750.00	4300.00	Indi	1	\N		2026-12-06 20:06:00	2026-12-06 21:18:00	\N
959	AK206	12	4	1	2	2026-12-06 21:20:00	65	B1	1400.00	3400.00	Indi	8	\N		2026-12-06 21:28:00	2026-12-06 22:32:00	\N
960	AK704	30	8	1	7	2026-12-06 21:35:00	205	B1	4200.00	10500.00	Indi	6	\N		2026-12-06 21:41:00	2026-12-07 01:07:00	\N
961	AK501	21	1	5	6	2026-12-07 06:30:00	75	A10	1700.00	4200.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-07 06:57:00	2026-12-07 08:15:00	\N
962	AK101	1	1	3	1	2026-12-07 07:00:00	70	A4	1450.00	3600.00	Indi	24	93	Önceki uçuştan geç gelen uçak	2026-12-07 07:24:00	2026-12-07 08:39:00	\N
963	AK201	7	1	4	2	2026-12-07 07:30:00	65	A4	1300.00	3200.00	Indi	0	\N		2026-12-07 07:30:00	2026-12-07 08:31:00	\N
964	AK301	13	1	5	3	2026-12-07 08:00:00	75	A4	1750.00	4300.00	Indi	7	\N		2026-12-07 08:07:00	2026-12-07 09:20:00	\N
965	AK401	17	1	6	4	2026-12-07 08:15:00	95	A16	1600.00	1600.00	Indi	5	\N		2026-12-07 08:20:00	2026-12-07 09:55:00	\N
966	AK502	22	5	1	6	2026-12-07 08:35:00	75	B13	1700.00	4200.00	Indi	3	\N		2026-12-07 08:38:00	2026-12-07 09:55:00	\N
967	AK102	2	3	1	1	2026-12-07 08:50:00	70	B7	1450.00	3600.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-07 09:37:00	2026-12-07 10:51:00	\N
968	AK701	27	1	7	7	2026-12-07 09:00:00	180	A10	3900.00	9500.00	Indi	46	41	Teknik arıza	2026-12-07 09:46:00	2026-12-07 12:41:00	\N
969	AK202	8	4	1	2	2026-12-07 09:20:00	65	B7	1300.00	3200.00	Indi	6	\N		2026-12-07 09:26:00	2026-12-07 10:28:00	\N
970	AK302	14	5	1	3	2026-12-07 10:05:00	75	B7	1750.00	4300.00	Indi	4	\N		2026-12-07 10:09:00	2026-12-07 11:23:00	\N
971	AK402	18	6	1	4	2026-12-07 10:40:00	100	B1	1600.00	1600.00	Indi	2	\N		2026-12-07 10:42:00	2026-12-07 12:23:00	\N
972	AK103	3	1	3	1	2026-12-07 11:00:00	70	A10	1450.00	3600.00	Indi	0	\N		2026-12-07 11:00:00	2026-12-07 12:13:00	\N
973	AK503	23	1	4	6	2026-12-07 12:00:00	65	A16	1300.00	3200.00	Indi	7	\N		2026-12-07 12:07:00	2026-12-07 13:17:00	\N
974	AK104	4	3	1	1	2026-12-07 12:50:00	70	B13	1450.00	3600.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-07 13:09:00	2026-12-07 14:15:00	\N
975	AK203	9	1	4	2	2026-12-07 13:00:00	65	A10	1250.00	3100.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-07 13:23:00	2026-12-07 14:26:00	\N
976	AK702	28	7	1	7	2026-12-07 13:00:00	175	B13	3900.00	9500.00	Indi	1	\N		2026-12-07 13:01:00	2026-12-07 15:56:00	\N
977	AK504	24	4	1	6	2026-12-07 13:50:00	65	B1	1300.00	3200.00	Indi	8	\N		2026-12-07 13:58:00	2026-12-07 15:05:00	\N
978	AK204	10	4	1	2	2026-12-07 14:50:00	65	B13	1250.00	3100.00	Indi	6	\N		2026-12-07 14:56:00	2026-12-07 16:05:00	\N
979	AK303	15	1	5	3	2026-12-07 15:00:00	75	A10	1800.00	4400.00	Indi	4	\N		2026-12-07 15:04:00	2026-12-07 16:14:00	\N
980	AK403	19	1	6	4	2026-12-07 15:00:00	95	A4	1650.00	1650.00	Indi	2	\N		2026-12-07 15:02:00	2026-12-07 16:34:00	\N
981	AK703	29	1	8	7	2026-12-07 17:00:00	215	A16	4200.00	10500.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-07 17:27:00	2026-12-07 21:01:00	\N
982	AK105	5	1	3	1	2026-12-07 17:00:00	70	A16	1550.00	3800.00	Indi	29	93	Önceki uçuştan geç gelen uçak	2026-12-07 17:29:00	2026-12-07 18:40:00	\N
983	AK304	16	5	1	3	2026-12-07 17:05:00	75	B13	1800.00	4400.00	Indi	5	\N		2026-12-07 17:10:00	2026-12-07 18:28:00	\N
984	AK404	20	6	1	4	2026-12-07 17:25:00	100	B7	1650.00	1650.00	Indi	3	\N		2026-12-07 17:28:00	2026-12-07 19:13:00	\N
985	AK505	25	1	5	6	2026-12-07 18:00:00	75	A4	1750.00	4300.00	Indi	1	\N		2026-12-07 18:01:00	2026-12-07 19:12:00	\N
986	AK106	6	3	1	1	2026-12-07 19:00:00	70	B1	1550.00	3800.00	Indi	8	\N		2026-12-07 19:08:00	2026-12-07 20:16:00	\N
987	AK205	11	1	4	2	2026-12-07 19:30:00	65	A16	1400.00	3400.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-07 20:17:00	2026-12-07 21:22:00	\N
988	AK506	26	5	1	6	2026-12-07 20:05:00	75	B7	1750.00	4300.00	Indi	46	41	Teknik arıza	2026-12-07 20:51:00	2026-12-07 22:08:00	\N
989	AK206	12	4	1	2	2026-12-07 21:20:00	65	B1	1400.00	3400.00	Indi	2	\N		2026-12-07 21:22:00	2026-12-07 22:31:00	\N
990	AK704	30	8	1	7	2026-12-07 21:35:00	205	B1	4200.00	10500.00	Indi	0	\N		2026-12-07 21:35:00	2026-12-08 00:55:00	\N
991	AK501	21	1	5	6	2026-12-08 06:30:00	75	A10	1700.00	4200.00	Indi	7	\N		2026-12-08 06:37:00	2026-12-08 07:49:00	\N
992	AK101	1	1	3	1	2026-12-08 07:00:00	70	A4	1450.00	3600.00	Indi	5	\N		2026-12-08 07:05:00	2026-12-08 08:14:00	\N
993	AK201	7	1	4	2	2026-12-08 07:30:00	65	A4	1300.00	3200.00	Indi	3	\N		2026-12-08 07:33:00	2026-12-08 08:39:00	\N
994	AK301	13	1	5	3	2026-12-08 08:00:00	75	A4	1750.00	4300.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-08 08:19:00	2026-12-08 09:37:00	\N
995	AK401	17	1	6	4	2026-12-08 08:15:00	95	A16	1600.00	1600.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-08 08:38:00	2026-12-08 10:18:00	\N
996	AK502	22	5	1	6	2026-12-08 08:35:00	75	B13	1700.00	4200.00	Indi	6	\N		2026-12-08 08:41:00	2026-12-08 09:52:00	\N
997	AK102	2	3	1	1	2026-12-08 08:50:00	70	B7	1450.00	3600.00	Indi	4	\N		2026-12-08 08:54:00	2026-12-08 10:02:00	\N
998	AK701	27	1	7	7	2026-12-08 09:00:00	180	A10	3900.00	9500.00	Indi	2	\N		2026-12-08 09:02:00	2026-12-08 12:02:00	\N
999	AK202	8	4	1	2	2026-12-08 09:20:00	65	B7	1300.00	3200.00	Indi	0	\N		2026-12-08 09:20:00	2026-12-08 10:27:00	\N
1000	AK302	14	5	1	3	2026-12-08 10:05:00	75	B7	1750.00	4300.00	Indi	7	\N		2026-12-08 10:12:00	2026-12-08 11:31:00	\N
1001	AK402	18	6	1	4	2026-12-08 10:40:00	100	B1	1600.00	1600.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-08 11:07:00	2026-12-08 12:42:00	\N
1002	AK103	3	1	3	1	2026-12-08 11:00:00	70	A10	1450.00	3600.00	Indi	34	93	Önceki uçuştan geç gelen uçak	2026-12-08 11:34:00	2026-12-08 12:41:00	\N
1003	AK503	23	1	4	6	2026-12-08 12:00:00	65	A16	1300.00	3200.00	Indi	1	\N		2026-12-08 12:01:00	2026-12-08 13:05:00	\N
1004	AK104	4	3	1	1	2026-12-08 12:50:00	70	B13	1450.00	3600.00	Indi	8	\N		2026-12-08 12:58:00	2026-12-08 14:09:00	\N
1005	AK203	9	1	4	2	2026-12-08 13:00:00	65	A10	1250.00	3100.00	Indi	6	\N		2026-12-08 13:06:00	2026-12-08 14:14:00	\N
1006	AK702	28	7	1	7	2026-12-08 13:00:00	175	B13	3900.00	9500.00	Indi	4	\N		2026-12-08 13:04:00	2026-12-08 16:04:00	\N
1007	AK504	24	4	1	6	2026-12-08 13:50:00	65	B1	1300.00	3200.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-08 14:37:00	2026-12-08 15:38:00	\N
1008	AK204	10	4	1	2	2026-12-08 14:50:00	65	B13	1250.00	3100.00	Indi	46	41	Teknik arıza	2026-12-08 15:36:00	2026-12-08 16:39:00	\N
1009	AK403	19	1	6	4	2026-12-08 15:00:00	95	A4	1650.00	1650.00	Indi	7	\N		2026-12-08 15:07:00	2026-12-08 16:42:00	\N
1010	AK303	15	1	5	3	2026-12-08 15:00:00	75	A10	1800.00	4400.00	Indi	5	\N		2026-12-08 15:05:00	2026-12-08 16:22:00	\N
1011	AK703	29	1	8	7	2026-12-08 17:00:00	215	A16	4200.00	10500.00	Indi	3	\N		2026-12-08 17:03:00	2026-12-08 20:42:00	\N
1012	AK105	5	1	3	1	2026-12-08 17:00:00	70	A16	1550.00	3800.00	Indi	1	\N		2026-12-08 17:01:00	2026-12-08 18:06:00	\N
1013	AK304	16	5	1	3	2026-12-08 17:05:00	75	B13	1800.00	4400.00	Indi	8	\N		2026-12-08 17:13:00	2026-12-08 18:25:00	\N
1014	AK404	20	6	1	4	2026-12-08 17:25:00	100	B7	1650.00	1650.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-08 17:44:00	2026-12-08 19:23:00	\N
1015	AK505	25	1	5	6	2026-12-08 18:00:00	75	A4	1750.00	4300.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-08 18:23:00	2026-12-08 19:39:00	\N
1016	AK106	6	3	1	1	2026-12-08 19:00:00	70	B1	1550.00	3800.00	Indi	2	\N		2026-12-08 19:02:00	2026-12-08 20:15:00	\N
1017	AK205	11	1	4	2	2026-12-08 19:30:00	65	A16	1400.00	3400.00	Indi	0	\N		2026-12-08 19:30:00	2026-12-08 20:40:00	\N
1018	AK506	26	5	1	6	2026-12-08 20:05:00	75	B7	1750.00	4300.00	Indi	7	\N		2026-12-08 20:12:00	2026-12-08 21:23:00	\N
1019	AK206	12	4	1	2	2026-12-08 21:20:00	65	B1	1400.00	3400.00	Indi	5	\N		2026-12-08 21:25:00	2026-12-08 22:28:00	\N
1020	AK704	30	8	1	7	2026-12-08 21:35:00	205	B1	4200.00	10500.00	Indi	3	\N		2026-12-08 21:38:00	2026-12-09 01:03:00	\N
1021	AK501	21	1	5	6	2026-12-09 06:30:00	75	A10	1700.00	4200.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-09 06:57:00	2026-12-09 08:14:00	\N
1022	AK101	1	1	3	1	2026-12-09 07:00:00	70	A4	1450.00	3600.00	Indi	24	93	Önceki uçuştan geç gelen uçak	2026-12-09 07:24:00	2026-12-09 08:38:00	\N
1023	AK201	7	1	4	2	2026-12-09 07:30:00	65	A4	1300.00	3200.00	Indi	6	\N		2026-12-09 07:36:00	2026-12-09 08:36:00	\N
1024	AK301	13	1	5	3	2026-12-09 08:00:00	75	A4	1750.00	4300.00	Indi	4	\N		2026-12-09 08:04:00	2026-12-09 09:16:00	\N
1025	AK401	17	1	6	4	2026-12-09 08:15:00	95	A16	1600.00	1600.00	Indi	2	\N		2026-12-09 08:17:00	2026-12-09 09:51:00	\N
1026	AK502	22	5	1	6	2026-12-09 08:35:00	75	B13	1700.00	4200.00	Indi	0	\N		2026-12-09 08:35:00	2026-12-09 09:51:00	\N
1027	AK102	2	3	1	1	2026-12-09 08:50:00	70	B7	1450.00	3600.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-09 09:37:00	2026-12-09 10:50:00	\N
1028	AK701	27	1	7	7	2026-12-09 09:00:00	180	A10	3900.00	9500.00	Indi	46	41	Teknik arıza	2026-12-09 09:46:00	2026-12-09 12:51:00	\N
1029	AK202	8	4	1	2	2026-12-09 09:20:00	65	B7	1300.00	3200.00	Indi	3	\N		2026-12-09 09:23:00	2026-12-09 10:24:00	\N
1030	AK302	14	5	1	3	2026-12-09 10:05:00	75	B7	1750.00	4300.00	Indi	1	\N		2026-12-09 10:06:00	2026-12-09 11:19:00	\N
1031	AK402	18	6	1	4	2026-12-09 10:40:00	100	B1	1600.00	1600.00	Indi	8	\N		2026-12-09 10:48:00	2026-12-09 12:28:00	\N
1032	AK103	3	1	3	1	2026-12-09 11:00:00	70	A10	1450.00	3600.00	Indi	6	\N		2026-12-09 11:06:00	2026-12-09 12:18:00	\N
1033	AK503	23	1	4	6	2026-12-09 12:00:00	65	A16	1300.00	3200.00	Indi	4	\N		2026-12-09 12:04:00	2026-12-09 13:13:00	\N
1034	AK104	4	3	1	1	2026-12-09 12:50:00	70	B13	1450.00	3600.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-09 13:09:00	2026-12-09 14:14:00	\N
1035	AK203	9	1	4	2	2026-12-09 13:00:00	65	A10	1250.00	3100.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-09 13:23:00	2026-12-09 14:25:00	\N
1036	AK702	28	7	1	7	2026-12-09 13:00:00	175	B13	3900.00	9500.00	Indi	7	\N		2026-12-09 13:07:00	2026-12-09 16:01:00	\N
1037	AK504	24	4	1	6	2026-12-09 13:50:00	65	B1	1300.00	3200.00	Indi	5	\N		2026-12-09 13:55:00	2026-12-09 15:01:00	\N
1039	AK403	19	1	6	4	2026-12-09 15:00:00	95	A4	1650.00	1650.00	Indi	1	\N		2026-12-09 15:01:00	2026-12-09 16:41:00	\N
1040	AK303	15	1	5	3	2026-12-09 15:00:00	75	A10	1800.00	4400.00	Indi	8	\N		2026-12-09 15:08:00	2026-12-09 16:19:00	\N
1041	AK105	5	1	3	1	2026-12-09 17:00:00	70	A16	1550.00	3800.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-09 17:27:00	2026-12-09 18:35:00	\N
1042	AK703	29	1	8	7	2026-12-09 17:00:00	215	A16	4200.00	10500.00	Indi	29	93	Önceki uçuştan geç gelen uçak	2026-12-09 17:29:00	2026-12-09 21:04:00	\N
1043	AK304	16	5	1	3	2026-12-09 17:05:00	75	B13	1800.00	4400.00	Indi	2	\N		2026-12-09 17:07:00	2026-12-09 18:24:00	\N
1044	AK404	20	6	1	4	2026-12-09 17:25:00	100	B7	1650.00	1650.00	Indi	0	\N		2026-12-09 17:25:00	2026-12-09 19:09:00	\N
1045	AK505	25	1	5	6	2026-12-09 18:00:00	75	A4	1750.00	4300.00	Indi	7	\N		2026-12-09 18:07:00	2026-12-09 19:17:00	\N
1046	AK106	6	3	1	1	2026-12-09 19:00:00	70	B1	1550.00	3800.00	Indi	5	\N		2026-12-09 19:05:00	2026-12-09 20:12:00	\N
1047	AK205	11	1	4	2	2026-12-09 19:30:00	65	A16	1400.00	3400.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-09 20:17:00	2026-12-09 21:21:00	\N
1048	AK506	26	5	1	6	2026-12-09 20:05:00	75	B7	1750.00	4300.00	Indi	46	41	Teknik arıza	2026-12-09 20:51:00	2026-12-09 22:07:00	\N
1049	AK206	12	4	1	2	2026-12-09 21:20:00	65	B1	1400.00	3400.00	Indi	8	\N		2026-12-09 21:28:00	2026-12-09 22:36:00	\N
1050	AK704	30	8	1	7	2026-12-09 21:35:00	205	B1	4200.00	10500.00	Indi	6	\N		2026-12-09 21:41:00	2026-12-10 01:11:00	\N
1051	AK501	21	1	5	6	2026-12-10 06:30:00	75	A10	1700.00	4200.00	Indi	4	\N		2026-12-10 06:34:00	2026-12-10 07:45:00	\N
1052	AK101	1	1	3	1	2026-12-10 07:00:00	70	A4	1450.00	3600.00	Indi	2	\N		2026-12-10 07:02:00	2026-12-10 08:10:00	\N
1053	AK201	7	1	4	2	2026-12-10 07:30:00	65	A4	1300.00	3200.00	Indi	0	\N		2026-12-10 07:30:00	2026-12-10 08:35:00	\N
1054	AK301	13	1	5	3	2026-12-10 08:00:00	75	A4	1750.00	4300.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-10 08:19:00	2026-12-10 09:36:00	\N
1055	AK401	17	1	6	4	2026-12-10 08:15:00	95	A16	1600.00	1600.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-10 08:38:00	2026-12-10 10:17:00	\N
1056	AK502	22	5	1	6	2026-12-10 08:35:00	75	B13	1700.00	4200.00	Indi	3	\N		2026-12-10 08:38:00	2026-12-10 09:48:00	\N
1057	AK102	2	3	1	1	2026-12-10 08:50:00	70	B7	1450.00	3600.00	Indi	1	\N		2026-12-10 08:51:00	2026-12-10 09:58:00	\N
1058	AK701	27	1	7	7	2026-12-10 09:00:00	180	A10	3900.00	9500.00	Indi	8	\N		2026-12-10 09:08:00	2026-12-10 12:07:00	\N
1059	AK202	8	4	1	2	2026-12-10 09:20:00	65	B7	1300.00	3200.00	Indi	6	\N		2026-12-10 09:26:00	2026-12-10 10:32:00	\N
1060	AK302	14	5	1	3	2026-12-10 10:05:00	75	B7	1750.00	4300.00	Indi	4	\N		2026-12-10 10:09:00	2026-12-10 11:27:00	\N
1061	AK402	18	6	1	4	2026-12-10 10:40:00	100	B1	1600.00	1600.00	Indi	27	89	Kalkış meydanı kısıtlaması	2026-12-10 11:07:00	2026-12-10 12:52:00	\N
1062	AK103	3	1	3	1	2026-12-10 11:00:00	70	A10	1450.00	3600.00	Indi	34	93	Önceki uçuştan geç gelen uçak	2026-12-10 11:34:00	2026-12-10 12:40:00	\N
1063	AK503	23	1	4	6	2026-12-10 12:00:00	65	A16	1300.00	3200.00	Indi	7	\N		2026-12-10 12:07:00	2026-12-10 13:10:00	\N
1064	AK104	4	3	1	1	2026-12-10 12:50:00	70	B13	1450.00	3600.00	Indi	5	\N		2026-12-10 12:55:00	2026-12-10 14:05:00	\N
1065	AK702	28	7	1	7	2026-12-10 13:00:00	175	B13	3900.00	9500.00	Indi	3	\N		2026-12-10 13:03:00	2026-12-10 16:00:00	\N
1066	AK203	9	1	4	2	2026-12-10 13:00:00	65	A10	1250.00	3100.00	Indi	1	\N		2026-12-10 13:01:00	2026-12-10 14:10:00	\N
1067	AK504	24	4	1	6	2026-12-10 13:50:00	65	B1	1300.00	3200.00	Indi	47	71	Kalkış meydanında hava muhalefeti	2026-12-10 14:37:00	2026-12-10 15:37:00	\N
1068	AK204	10	4	1	2	2026-12-10 14:50:00	65	B13	1250.00	3100.00	Indi	46	41	Teknik arıza	2026-12-10 15:36:00	2026-12-10 16:38:00	\N
1069	AK303	15	1	5	3	2026-12-10 15:00:00	75	A10	1800.00	4400.00	Indi	4	\N		2026-12-10 15:04:00	2026-12-10 16:18:00	\N
1070	AK403	19	1	6	4	2026-12-10 15:00:00	95	A4	1650.00	1650.00	Indi	2	\N		2026-12-10 15:02:00	2026-12-10 16:38:00	\N
1071	AK105	5	1	3	1	2026-12-10 17:00:00	70	A16	1550.00	3800.00	Indi	0	\N		2026-12-10 17:00:00	2026-12-10 18:13:00	\N
1072	AK703	29	1	8	7	2026-12-10 17:00:00	215	A16	4200.00	10500.00	Indi	7	\N		2026-12-10 17:07:00	2026-12-10 20:47:00	\N
1073	AK304	16	5	1	3	2026-12-10 17:05:00	75	B13	1800.00	4400.00	Indi	5	\N		2026-12-10 17:10:00	2026-12-10 18:21:00	\N
1074	AK404	20	6	1	4	2026-12-10 17:25:00	100	B7	1650.00	1650.00	Indi	19	15	Boarding: geç gelen yolcu	2026-12-10 17:44:00	2026-12-10 19:22:00	\N
1075	AK505	25	1	5	6	2026-12-10 18:00:00	75	A4	1750.00	4300.00	Indi	23	93	Önceki uçuştan geç gelen uçak	2026-12-10 18:23:00	2026-12-10 19:38:00	\N
1076	AK106	6	3	1	1	2026-12-10 19:00:00	70	B1	1550.00	3800.00	Indi	8	\N		2026-12-10 19:08:00	2026-12-10 20:20:00	\N
1077	AK205	11	1	4	2	2026-12-10 19:30:00	65	A16	1400.00	3400.00	Indi	6	\N		2026-12-10 19:36:00	2026-12-10 20:45:00	\N
1078	AK506	26	5	1	6	2026-12-10 20:05:00	75	B7	1750.00	4300.00	Indi	4	\N		2026-12-10 20:09:00	2026-12-10 21:19:00	\N
1079	AK206	12	4	1	2	2026-12-10 21:20:00	65	B1	1400.00	3400.00	Indi	2	\N		2026-12-10 21:22:00	2026-12-10 22:24:00	\N
1080	AK704	30	8	1	7	2026-12-10 21:35:00	205	B1	4200.00	10500.00	Indi	0	\N		2026-12-10 21:35:00	2026-12-11 01:00:00	C1
\.


--
-- Data for Name: sefer_ekibi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.sefer_ekibi (sefer_id, calisan_id, gorev) FROM stdin;
932	3	Kaptan
937	3	Kaptan
942	3	Kaptan
944	3	Kaptan
932	16	Birinci Subay
937	16	Birinci Subay
942	16	Birinci Subay
944	16	Birinci Subay
932	4	Kabin Amiri
937	4	Kabin Amiri
942	4	Kabin Amiri
944	4	Kabin Amiri
932	20	Kabin Memuru
937	20	Kabin Memuru
942	20	Kabin Memuru
944	20	Kabin Memuru
932	21	Kabin Memuru
937	21	Kabin Memuru
942	21	Kabin Memuru
944	21	Kabin Memuru
932	22	Kabin Memuru
937	22	Kabin Memuru
942	22	Kabin Memuru
944	22	Kabin Memuru
952	14	Kaptan
956	14	Kaptan
952	18	Birinci Subay
956	18	Birinci Subay
952	19	Kabin Amiri
956	19	Kabin Amiri
952	23	Kabin Memuru
956	23	Kabin Memuru
952	24	Kabin Memuru
956	24	Kabin Memuru
952	83	Kabin Memuru
956	83	Kabin Memuru
962	28	Kaptan
967	28	Kaptan
972	28	Kaptan
974	28	Kaptan
962	27	Birinci Subay
967	27	Birinci Subay
972	27	Birinci Subay
974	27	Birinci Subay
962	67	Kabin Amiri
967	67	Kabin Amiri
972	67	Kabin Amiri
974	67	Kabin Amiri
962	84	Kabin Memuru
967	84	Kabin Memuru
972	84	Kabin Memuru
974	84	Kabin Memuru
962	85	Kabin Memuru
967	85	Kabin Memuru
972	85	Kabin Memuru
974	85	Kabin Memuru
962	86	Kabin Memuru
967	86	Kabin Memuru
972	86	Kabin Memuru
974	86	Kabin Memuru
982	30	Kaptan
986	30	Kaptan
982	29	Birinci Subay
986	29	Birinci Subay
982	68	Kabin Amiri
986	68	Kabin Amiri
982	87	Kabin Memuru
986	87	Kabin Memuru
982	88	Kabin Memuru
986	88	Kabin Memuru
982	89	Kabin Memuru
986	89	Kabin Memuru
992	32	Kaptan
997	32	Kaptan
1002	32	Kaptan
1004	32	Kaptan
992	31	Birinci Subay
997	31	Birinci Subay
1002	31	Birinci Subay
1004	31	Birinci Subay
992	69	Kabin Amiri
997	69	Kabin Amiri
1002	69	Kabin Amiri
1004	69	Kabin Amiri
992	90	Kabin Memuru
997	90	Kabin Memuru
1002	90	Kabin Memuru
1004	90	Kabin Memuru
992	91	Kabin Memuru
997	91	Kabin Memuru
1002	91	Kabin Memuru
1004	91	Kabin Memuru
992	92	Kabin Memuru
997	92	Kabin Memuru
1002	92	Kabin Memuru
1004	92	Kabin Memuru
1012	34	Kaptan
1016	34	Kaptan
1012	33	Birinci Subay
1016	33	Birinci Subay
1012	70	Kabin Amiri
1016	70	Kabin Amiri
1012	93	Kabin Memuru
1016	93	Kabin Memuru
1012	94	Kabin Memuru
1016	94	Kabin Memuru
1012	95	Kabin Memuru
1016	95	Kabin Memuru
1022	36	Kaptan
1027	36	Kaptan
1032	36	Kaptan
1034	36	Kaptan
1022	35	Birinci Subay
1027	35	Birinci Subay
1032	35	Birinci Subay
1034	35	Birinci Subay
1022	71	Kabin Amiri
1027	71	Kabin Amiri
1032	71	Kabin Amiri
1034	71	Kabin Amiri
1022	96	Kabin Memuru
1027	96	Kabin Memuru
1032	96	Kabin Memuru
1034	96	Kabin Memuru
1022	97	Kabin Memuru
1027	97	Kabin Memuru
1032	97	Kabin Memuru
1034	97	Kabin Memuru
1022	98	Kabin Memuru
1027	98	Kabin Memuru
1032	98	Kabin Memuru
1034	98	Kabin Memuru
1041	38	Kaptan
1046	38	Kaptan
1041	37	Birinci Subay
1046	37	Birinci Subay
1041	72	Kabin Amiri
1046	72	Kabin Amiri
1041	99	Kabin Memuru
1046	99	Kabin Memuru
1041	100	Kabin Memuru
1046	100	Kabin Memuru
1041	101	Kabin Memuru
1046	101	Kabin Memuru
1052	40	Kaptan
1057	40	Kaptan
1062	40	Kaptan
1064	40	Kaptan
1052	39	Birinci Subay
1057	39	Birinci Subay
1062	39	Birinci Subay
1064	39	Birinci Subay
1052	73	Kabin Amiri
1057	73	Kabin Amiri
1062	73	Kabin Amiri
1064	73	Kabin Amiri
1052	102	Kabin Memuru
1057	102	Kabin Memuru
1062	102	Kabin Memuru
1064	102	Kabin Memuru
1052	103	Kabin Memuru
1057	103	Kabin Memuru
1062	103	Kabin Memuru
1064	103	Kabin Memuru
1052	104	Kabin Memuru
1057	104	Kabin Memuru
1062	104	Kabin Memuru
1064	104	Kabin Memuru
1071	42	Kaptan
1076	42	Kaptan
1071	41	Birinci Subay
1076	41	Birinci Subay
1071	74	Kabin Amiri
1076	74	Kabin Amiri
1071	105	Kabin Memuru
1076	105	Kabin Memuru
1071	106	Kabin Memuru
1076	106	Kabin Memuru
1071	107	Kabin Memuru
1076	107	Kabin Memuru
1082	44	Kaptan
1087	44	Kaptan
1092	44	Kaptan
1094	44	Kaptan
1082	43	Birinci Subay
1087	43	Birinci Subay
1092	43	Birinci Subay
1094	43	Birinci Subay
1082	75	Kabin Amiri
1087	75	Kabin Amiri
1092	75	Kabin Amiri
1094	75	Kabin Amiri
1082	108	Kabin Memuru
1087	108	Kabin Memuru
1092	108	Kabin Memuru
1094	108	Kabin Memuru
1082	109	Kabin Memuru
1087	109	Kabin Memuru
1092	109	Kabin Memuru
1094	109	Kabin Memuru
1082	110	Kabin Memuru
1087	110	Kabin Memuru
1092	110	Kabin Memuru
1094	110	Kabin Memuru
1101	3	Kaptan
1106	3	Kaptan
1101	16	Birinci Subay
1106	16	Birinci Subay
1101	76	Kabin Amiri
1106	76	Kabin Amiri
1101	111	Kabin Memuru
1106	111	Kabin Memuru
1101	112	Kabin Memuru
1106	112	Kabin Memuru
1101	113	Kabin Memuru
1106	113	Kabin Memuru
1112	14	Kaptan
1117	14	Kaptan
1122	14	Kaptan
1124	14	Kaptan
1112	27	Birinci Subay
1117	27	Birinci Subay
1122	27	Birinci Subay
1124	27	Birinci Subay
1112	77	Kabin Amiri
1117	77	Kabin Amiri
1122	77	Kabin Amiri
1124	77	Kabin Amiri
1112	114	Kabin Memuru
1117	114	Kabin Memuru
1122	114	Kabin Memuru
1124	114	Kabin Memuru
1112	115	Kabin Memuru
1117	115	Kabin Memuru
1122	115	Kabin Memuru
1124	115	Kabin Memuru
1112	116	Kabin Memuru
1117	116	Kabin Memuru
1122	116	Kabin Memuru
1124	116	Kabin Memuru
1131	28	Kaptan
1136	28	Kaptan
1131	29	Birinci Subay
1136	29	Birinci Subay
1131	78	Kabin Amiri
1136	78	Kabin Amiri
1131	117	Kabin Memuru
1136	117	Kabin Memuru
1131	118	Kabin Memuru
1136	118	Kabin Memuru
1131	119	Kabin Memuru
1136	119	Kabin Memuru
1142	30	Kaptan
1147	30	Kaptan
1152	30	Kaptan
1154	30	Kaptan
1142	31	Birinci Subay
1147	31	Birinci Subay
1152	31	Birinci Subay
1154	31	Birinci Subay
1142	79	Kabin Amiri
1147	79	Kabin Amiri
1152	79	Kabin Amiri
1154	79	Kabin Amiri
1142	120	Kabin Memuru
1147	120	Kabin Memuru
1152	120	Kabin Memuru
1154	120	Kabin Memuru
1142	121	Kabin Memuru
1147	121	Kabin Memuru
1152	121	Kabin Memuru
1154	121	Kabin Memuru
1142	122	Kabin Memuru
1147	122	Kabin Memuru
1152	122	Kabin Memuru
1154	122	Kabin Memuru
1161	32	Kaptan
1166	32	Kaptan
1161	33	Birinci Subay
1166	33	Birinci Subay
1161	81	Kabin Amiri
1166	81	Kabin Amiri
1161	123	Kabin Memuru
1166	123	Kabin Memuru
1161	124	Kabin Memuru
1166	124	Kabin Memuru
1161	125	Kabin Memuru
1166	125	Kabin Memuru
1172	34	Kaptan
1177	34	Kaptan
1182	34	Kaptan
1184	34	Kaptan
1172	35	Birinci Subay
1177	35	Birinci Subay
1182	35	Birinci Subay
1184	35	Birinci Subay
1172	82	Kabin Amiri
1177	82	Kabin Amiri
1182	82	Kabin Amiri
1184	82	Kabin Amiri
1172	126	Kabin Memuru
1177	126	Kabin Memuru
1182	126	Kabin Memuru
1184	126	Kabin Memuru
1172	127	Kabin Memuru
1177	127	Kabin Memuru
1182	127	Kabin Memuru
1184	127	Kabin Memuru
1172	128	Kabin Memuru
1177	128	Kabin Memuru
1182	128	Kabin Memuru
1184	128	Kabin Memuru
1192	36	Kaptan
1196	36	Kaptan
1192	37	Birinci Subay
1196	37	Birinci Subay
1192	4	Kabin Amiri
1196	4	Kabin Amiri
1192	129	Kabin Memuru
1196	129	Kabin Memuru
1192	130	Kabin Memuru
1196	130	Kabin Memuru
1192	131	Kabin Memuru
1196	131	Kabin Memuru
1202	38	Kaptan
1207	38	Kaptan
1212	38	Kaptan
1214	38	Kaptan
1202	18	Birinci Subay
1207	18	Birinci Subay
1212	18	Birinci Subay
1214	18	Birinci Subay
1202	19	Kabin Amiri
1207	19	Kabin Amiri
1212	19	Kabin Amiri
1214	19	Kabin Amiri
1202	132	Kabin Memuru
1207	132	Kabin Memuru
1212	132	Kabin Memuru
1214	132	Kabin Memuru
1202	133	Kabin Memuru
1207	133	Kabin Memuru
1212	133	Kabin Memuru
1214	133	Kabin Memuru
1202	134	Kabin Memuru
1207	134	Kabin Memuru
1212	134	Kabin Memuru
1214	134	Kabin Memuru
1222	40	Kaptan
1226	40	Kaptan
1222	39	Birinci Subay
1226	39	Birinci Subay
1222	67	Kabin Amiri
1226	67	Kabin Amiri
1222	135	Kabin Memuru
1226	135	Kabin Memuru
1222	136	Kabin Memuru
1226	136	Kabin Memuru
1222	20	Kabin Memuru
1226	20	Kabin Memuru
1232	42	Kaptan
1237	42	Kaptan
1242	42	Kaptan
1244	42	Kaptan
1232	41	Birinci Subay
1237	41	Birinci Subay
1242	41	Birinci Subay
1244	41	Birinci Subay
1232	68	Kabin Amiri
1237	68	Kabin Amiri
1242	68	Kabin Amiri
1244	68	Kabin Amiri
1232	21	Kabin Memuru
1237	21	Kabin Memuru
1242	21	Kabin Memuru
1244	21	Kabin Memuru
1232	22	Kabin Memuru
1237	22	Kabin Memuru
1242	22	Kabin Memuru
1244	22	Kabin Memuru
1232	23	Kabin Memuru
1237	23	Kabin Memuru
1242	23	Kabin Memuru
1244	23	Kabin Memuru
1251	44	Kaptan
1256	44	Kaptan
1251	43	Birinci Subay
1256	43	Birinci Subay
1251	69	Kabin Amiri
1256	69	Kabin Amiri
1251	24	Kabin Memuru
1256	24	Kabin Memuru
1251	83	Kabin Memuru
1256	83	Kabin Memuru
1251	84	Kabin Memuru
1256	84	Kabin Memuru
1262	3	Kaptan
1267	3	Kaptan
1272	3	Kaptan
1274	3	Kaptan
1262	16	Birinci Subay
1267	16	Birinci Subay
1272	16	Birinci Subay
1274	16	Birinci Subay
1262	70	Kabin Amiri
1267	70	Kabin Amiri
1272	70	Kabin Amiri
1274	70	Kabin Amiri
1262	85	Kabin Memuru
1267	85	Kabin Memuru
1272	85	Kabin Memuru
1274	85	Kabin Memuru
1262	86	Kabin Memuru
1267	86	Kabin Memuru
1272	86	Kabin Memuru
1274	86	Kabin Memuru
1262	87	Kabin Memuru
1267	87	Kabin Memuru
1272	87	Kabin Memuru
1274	87	Kabin Memuru
1282	14	Kaptan
1286	14	Kaptan
1282	18	Birinci Subay
1286	18	Birinci Subay
1282	71	Kabin Amiri
1286	71	Kabin Amiri
1282	88	Kabin Memuru
1286	88	Kabin Memuru
1282	90	Kabin Memuru
1286	90	Kabin Memuru
1282	91	Kabin Memuru
1286	91	Kabin Memuru
1291	440	Kaptan
1291	453	Birinci Subay
1291	464	Kabin Amiri
1291	159	Kabin Memuru
1291	480	Kabin Memuru
1291	481	Kabin Memuru
1296	440	Kaptan
1296	453	Birinci Subay
1296	464	Kabin Amiri
1296	159	Kabin Memuru
1296	480	Kabin Memuru
1296	481	Kabin Memuru
1303	440	Kaptan
1303	453	Birinci Subay
1303	464	Kabin Amiri
1303	159	Kabin Memuru
1303	480	Kabin Memuru
1303	481	Kabin Memuru
1307	440	Kaptan
1307	453	Birinci Subay
1307	464	Kabin Amiri
1307	159	Kabin Memuru
1307	480	Kabin Memuru
1307	481	Kabin Memuru
1315	441	Kaptan
1315	454	Birinci Subay
1315	465	Kabin Amiri
1315	482	Kabin Memuru
1315	483	Kabin Memuru
1315	484	Kabin Memuru
1318	441	Kaptan
1318	454	Birinci Subay
1318	465	Kabin Amiri
1318	482	Kabin Memuru
1318	483	Kabin Memuru
1318	484	Kabin Memuru
1292	442	Kaptan
1292	455	Birinci Subay
1292	466	Kabin Amiri
1292	485	Kabin Memuru
1292	486	Kabin Memuru
1292	487	Kabin Memuru
1297	442	Kaptan
1297	455	Birinci Subay
1297	466	Kabin Amiri
1297	485	Kabin Memuru
1297	486	Kabin Memuru
1297	487	Kabin Memuru
1302	442	Kaptan
1302	455	Birinci Subay
1352	4	Kabin Amiri
1362	4	Kabin Amiri
1357	4	Kabin Amiri
1364	4	Kabin Amiri
1371	129	Kabin Memuru
1380	129	Kabin Memuru
1371	79	Kabin Amiri
1380	79	Kabin Amiri
1372	120	Kabin Memuru
1376	120	Kabin Memuru
1371	102	Kabin Memuru
1380	102	Kabin Memuru
1372	123	Kabin Memuru
1376	123	Kabin Memuru
1371	45	Birinci Subay
1380	45	Birinci Subay
3469	511	Kaptan
3469	512	Birinci Subay
3469	464	Kabin Amiri
3469	159	Kabin Memuru
3469	480	Kabin Memuru
3469	488	Kabin Memuru
3472	511	Kaptan
3472	512	Birinci Subay
3472	464	Kabin Amiri
3472	159	Kabin Memuru
3472	480	Kabin Memuru
3472	488	Kabin Memuru
3538	514	Kaptan
3538	513	Birinci Subay
3538	467	Kabin Amiri
3538	116	Kabin Memuru
3538	133	Kabin Memuru
3538	134	Kabin Memuru
3539	514	Kaptan
3539	513	Birinci Subay
3539	467	Kabin Amiri
3539	116	Kabin Memuru
3539	133	Kabin Memuru
3539	134	Kabin Memuru
3541	511	Kaptan
3541	515	Birinci Subay
3541	69	Kabin Amiri
3541	84	Kabin Memuru
3541	94	Kabin Memuru
3541	99	Kabin Memuru
3541	108	Kabin Memuru
3542	511	Kaptan
3542	515	Birinci Subay
3542	69	Kabin Amiri
3542	84	Kabin Memuru
3542	94	Kabin Memuru
3542	99	Kabin Memuru
3542	108	Kabin Memuru
1431	494	Kabin Memuru
1436	494	Kabin Memuru
1471	14	Kaptan
1471	18	Birinci Subay
1471	72	Kabin Amiri
1471	98	Kabin Memuru
1471	83	Kabin Memuru
1471	84	Kabin Memuru
1476	14	Kaptan
1476	18	Birinci Subay
1476	72	Kabin Amiri
1476	98	Kabin Memuru
1476	83	Kabin Memuru
1476	84	Kabin Memuru
1483	14	Kaptan
1483	18	Birinci Subay
1483	72	Kabin Amiri
1483	98	Kabin Memuru
1483	83	Kabin Memuru
1483	84	Kabin Memuru
1487	14	Kaptan
1487	18	Birinci Subay
1487	72	Kabin Amiri
1487	98	Kabin Memuru
1487	83	Kabin Memuru
1487	84	Kabin Memuru
1495	28	Kaptan
1495	27	Birinci Subay
1495	79	Kabin Amiri
1495	24	Kabin Memuru
1495	85	Kabin Memuru
1495	87	Kabin Memuru
1498	28	Kaptan
1498	27	Birinci Subay
1498	79	Kabin Amiri
1498	24	Kabin Memuru
1498	85	Kabin Memuru
1498	87	Kabin Memuru
1472	32	Kaptan
1472	29	Birinci Subay
1472	81	Kabin Amiri
1472	88	Kabin Memuru
1472	89	Kabin Memuru
1472	91	Kabin Memuru
1477	32	Kaptan
1477	29	Birinci Subay
1477	81	Kabin Amiri
1477	88	Kabin Memuru
1477	89	Kabin Memuru
1477	91	Kabin Memuru
1482	32	Kaptan
1482	29	Birinci Subay
1482	81	Kabin Amiri
1482	88	Kabin Memuru
1482	89	Kabin Memuru
1482	91	Kabin Memuru
1484	32	Kaptan
1484	29	Birinci Subay
1484	81	Kabin Amiri
1484	88	Kabin Memuru
1484	89	Kabin Memuru
1484	91	Kabin Memuru
1491	34	Kaptan
1491	31	Birinci Subay
1491	82	Kabin Amiri
1491	90	Kabin Memuru
1491	92	Kabin Memuru
1491	93	Kabin Memuru
1496	34	Kaptan
1496	31	Birinci Subay
1496	82	Kabin Amiri
1496	90	Kabin Memuru
1496	92	Kabin Memuru
1496	93	Kabin Memuru
1473	52	Kaptan
1473	45	Birinci Subay
1473	479	Kabin Amiri
1473	94	Kabin Memuru
1473	97	Kabin Memuru
1473	101	Kabin Memuru
1479	52	Kaptan
1479	45	Birinci Subay
1479	479	Kabin Amiri
1479	94	Kabin Memuru
1479	97	Kabin Memuru
1479	101	Kabin Memuru
1486	52	Kaptan
1486	45	Birinci Subay
1486	479	Kabin Amiri
1486	94	Kabin Memuru
1486	97	Kabin Memuru
1486	101	Kabin Memuru
1488	52	Kaptan
1488	45	Birinci Subay
1488	479	Kabin Amiri
1488	94	Kabin Memuru
1488	97	Kabin Memuru
1488	101	Kabin Memuru
1497	54	Kaptan
1497	47	Birinci Subay
1497	19	Kabin Amiri
1497	95	Kabin Memuru
1497	99	Kabin Memuru
1497	100	Kabin Memuru
1499	54	Kaptan
1499	47	Birinci Subay
1499	19	Kabin Amiri
1499	95	Kabin Memuru
1499	99	Kabin Memuru
1499	100	Kabin Memuru
3394	38	Kaptan
3394	39	Birinci Subay
3394	67	Kabin Amiri
3394	103	Kabin Memuru
3394	114	Kabin Memuru
3394	117	Kabin Memuru
3395	38	Kaptan
3395	39	Birinci Subay
3395	67	Kabin Amiri
3395	103	Kabin Memuru
3395	114	Kabin Memuru
3395	117	Kabin Memuru
3393	40	Kaptan
3393	41	Birinci Subay
3393	69	Kabin Amiri
3393	102	Kabin Memuru
3393	111	Kabin Memuru
3393	112	Kabin Memuru
3396	40	Kaptan
3396	41	Birinci Subay
3396	69	Kabin Amiri
3396	102	Kabin Memuru
3396	111	Kabin Memuru
3396	112	Kabin Memuru
1474	44	Kaptan
1474	43	Birinci Subay
1474	70	Kabin Amiri
1474	113	Kabin Memuru
1474	115	Kabin Memuru
1474	116	Kabin Memuru
1474	120	Kabin Memuru
1480	44	Kaptan
1480	43	Birinci Subay
1480	70	Kabin Amiri
1480	113	Kabin Memuru
1480	115	Kabin Memuru
1480	116	Kabin Memuru
1480	120	Kabin Memuru
1490	44	Kaptan
1490	43	Birinci Subay
1490	70	Kabin Amiri
1490	113	Kabin Memuru
1490	115	Kabin Memuru
1490	116	Kabin Memuru
1490	120	Kabin Memuru
1493	44	Kaptan
1493	43	Birinci Subay
1493	70	Kabin Amiri
1493	113	Kabin Memuru
1493	115	Kabin Memuru
1493	116	Kabin Memuru
1493	120	Kabin Memuru
1475	66	Kaptan
1475	61	Birinci Subay
1475	74	Kabin Amiri
1481	66	Kaptan
1481	61	Birinci Subay
1481	74	Kabin Amiri
1489	66	Kaptan
1489	61	Birinci Subay
1489	74	Kabin Amiri
1494	66	Kaptan
1494	61	Birinci Subay
1494	74	Kabin Amiri
3397	30	Kaptan
3397	37	Birinci Subay
3397	78	Kabin Amiri
3397	121	Kabin Memuru
3397	122	Kabin Memuru
3397	123	Kabin Memuru
3397	124	Kabin Memuru
3398	30	Kaptan
3398	37	Birinci Subay
3398	78	Kabin Amiri
3398	121	Kabin Memuru
3398	122	Kabin Memuru
3398	123	Kabin Memuru
3398	124	Kabin Memuru
3400	58	Kaptan
3400	51	Birinci Subay
3400	465	Kabin Amiri
3400	125	Kabin Memuru
3400	129	Kabin Memuru
3400	131	Kabin Memuru
3401	58	Kaptan
3401	51	Birinci Subay
3401	465	Kabin Amiri
3401	125	Kabin Memuru
3401	129	Kabin Memuru
3401	131	Kabin Memuru
3399	58	Kaptan
3399	51	Birinci Subay
3399	465	Kabin Amiri
3399	125	Kabin Memuru
3399	129	Kabin Memuru
3399	131	Kabin Memuru
3402	58	Kaptan
3402	51	Birinci Subay
3402	465	Kabin Amiri
3402	125	Kabin Memuru
3402	129	Kabin Memuru
3402	131	Kabin Memuru
1478	60	Kaptan
1478	53	Birinci Subay
1478	73	Kabin Amiri
1478	132	Kabin Memuru
1478	481	Kabin Memuru
1478	482	Kabin Memuru
1485	60	Kaptan
1485	53	Birinci Subay
1485	73	Kabin Amiri
1485	132	Kabin Memuru
1485	481	Kabin Memuru
1485	482	Kabin Memuru
1492	447	Kaptan
1492	59	Birinci Subay
1492	68	Kabin Amiri
1492	118	Kabin Memuru
1492	119	Kabin Memuru
1492	130	Kabin Memuru
1500	447	Kaptan
1500	59	Birinci Subay
1500	68	Kabin Amiri
1500	118	Kabin Memuru
1500	119	Kabin Memuru
1500	130	Kabin Memuru
3403	62	Kaptan
3403	65	Birinci Subay
3403	466	Kabin Amiri
3404	62	Kaptan
3404	65	Birinci Subay
3404	466	Kabin Amiri
3389	36	Kaptan
3389	455	Birinci Subay
3389	467	Kabin Amiri
3389	483	Kabin Memuru
3389	484	Kabin Memuru
3389	485	Kabin Memuru
3392	36	Kaptan
3392	455	Birinci Subay
3392	467	Kabin Amiri
3392	483	Kabin Memuru
3392	484	Kabin Memuru
3392	485	Kabin Memuru
3390	3	Kaptan
3390	35	Birinci Subay
3390	71	Kabin Amiri
3390	486	Kabin Memuru
3390	487	Kabin Memuru
3390	488	Kabin Memuru
3391	3	Kaptan
3391	35	Birinci Subay
3391	71	Kabin Amiri
3391	486	Kabin Memuru
3391	487	Kabin Memuru
3391	488	Kabin Memuru
1501	32	Kaptan
1501	18	Birinci Subay
1501	468	Kabin Amiri
1501	98	Kabin Memuru
1501	489	Kabin Memuru
1501	490	Kabin Memuru
1506	32	Kaptan
1506	18	Birinci Subay
1506	468	Kabin Amiri
1506	98	Kabin Memuru
1506	489	Kabin Memuru
1506	490	Kabin Memuru
1513	32	Kaptan
1513	18	Birinci Subay
1513	468	Kabin Amiri
1513	98	Kabin Memuru
1513	489	Kabin Memuru
1513	490	Kabin Memuru
1517	32	Kaptan
1517	18	Birinci Subay
1517	468	Kabin Amiri
1517	98	Kabin Memuru
1517	489	Kabin Memuru
1517	490	Kabin Memuru
1525	442	Kaptan
1525	456	Birinci Subay
1525	469	Kabin Amiri
1525	491	Kabin Memuru
1525	492	Kabin Memuru
1525	493	Kabin Memuru
1528	442	Kaptan
1528	456	Birinci Subay
1528	469	Kabin Amiri
1528	491	Kabin Memuru
1528	492	Kabin Memuru
1528	493	Kabin Memuru
1502	443	Kaptan
1502	457	Birinci Subay
1502	470	Kabin Amiri
1502	494	Kabin Memuru
1502	495	Kabin Memuru
1502	496	Kabin Memuru
1507	443	Kaptan
1507	457	Birinci Subay
1507	470	Kabin Amiri
1507	494	Kabin Memuru
1507	495	Kabin Memuru
1507	496	Kabin Memuru
1512	443	Kaptan
1512	457	Birinci Subay
1512	470	Kabin Amiri
1512	494	Kabin Memuru
1512	495	Kabin Memuru
1512	496	Kabin Memuru
1514	443	Kaptan
1514	457	Birinci Subay
1514	470	Kabin Amiri
1514	494	Kabin Memuru
1514	495	Kabin Memuru
1514	496	Kabin Memuru
1521	444	Kaptan
1521	27	Birinci Subay
1521	471	Kabin Amiri
1521	497	Kabin Memuru
1521	498	Kabin Memuru
1521	499	Kabin Memuru
1526	444	Kaptan
1526	27	Birinci Subay
1526	471	Kabin Amiri
1526	497	Kabin Memuru
1526	498	Kabin Memuru
1526	499	Kabin Memuru
1503	448	Kaptan
1503	459	Birinci Subay
1503	472	Kabin Amiri
1503	500	Kabin Memuru
1503	501	Kabin Memuru
1503	502	Kabin Memuru
1509	448	Kaptan
1509	459	Birinci Subay
1509	472	Kabin Amiri
1509	500	Kabin Memuru
1509	501	Kabin Memuru
1509	502	Kabin Memuru
1516	448	Kaptan
1516	459	Birinci Subay
1516	472	Kabin Amiri
1516	500	Kabin Memuru
1516	501	Kabin Memuru
1516	502	Kabin Memuru
1518	448	Kaptan
1518	459	Birinci Subay
1518	472	Kabin Amiri
1518	500	Kabin Memuru
1518	501	Kabin Memuru
1518	502	Kabin Memuru
1527	46	Kaptan
1527	460	Birinci Subay
1527	473	Kabin Amiri
1527	503	Kabin Memuru
1527	504	Kabin Memuru
1527	505	Kabin Memuru
1529	46	Kaptan
1529	460	Birinci Subay
1529	473	Kabin Amiri
1529	503	Kabin Memuru
1529	504	Kabin Memuru
1529	505	Kabin Memuru
3410	14	Kaptan
3410	29	Birinci Subay
3410	474	Kabin Amiri
3410	506	Kabin Memuru
3410	507	Kabin Memuru
3410	508	Kabin Memuru
3411	14	Kaptan
3411	29	Birinci Subay
3411	474	Kabin Amiri
3411	506	Kabin Memuru
3411	507	Kabin Memuru
3411	508	Kabin Memuru
3409	3	Kaptan
3409	31	Birinci Subay
3409	475	Kabin Amiri
3409	509	Kabin Memuru
3409	104	Kabin Memuru
3409	105	Kabin Memuru
3412	3	Kaptan
3412	31	Birinci Subay
3412	475	Kabin Amiri
3412	509	Kabin Memuru
3412	104	Kabin Memuru
3412	105	Kabin Memuru
1504	30	Kaptan
1504	37	Birinci Subay
1504	476	Kabin Amiri
1504	106	Kabin Memuru
1504	108	Kabin Memuru
1504	120	Kabin Memuru
1504	121	Kabin Memuru
1510	30	Kaptan
1510	37	Birinci Subay
1510	476	Kabin Amiri
1510	106	Kabin Memuru
1510	108	Kabin Memuru
1510	120	Kabin Memuru
1510	121	Kabin Memuru
1520	30	Kaptan
1520	37	Birinci Subay
1520	476	Kabin Amiri
1520	106	Kabin Memuru
1520	108	Kabin Memuru
1520	120	Kabin Memuru
1520	121	Kabin Memuru
1523	30	Kaptan
1523	37	Birinci Subay
1523	476	Kabin Amiri
1523	106	Kabin Memuru
1523	108	Kabin Memuru
1523	120	Kabin Memuru
1523	121	Kabin Memuru
1505	449	Kaptan
1505	463	Birinci Subay
1505	477	Kabin Amiri
1511	449	Kaptan
1511	463	Birinci Subay
1511	477	Kabin Amiri
1519	449	Kaptan
1519	463	Birinci Subay
1519	477	Kabin Amiri
1524	449	Kaptan
1524	463	Birinci Subay
1524	477	Kabin Amiri
3413	36	Kaptan
3413	39	Birinci Subay
3413	478	Kabin Amiri
3413	122	Kabin Memuru
3413	123	Kabin Memuru
3413	126	Kabin Memuru
3413	127	Kabin Memuru
3414	36	Kaptan
3414	39	Birinci Subay
3414	478	Kabin Amiri
3414	122	Kabin Memuru
3414	123	Kabin Memuru
3414	126	Kabin Memuru
3414	127	Kabin Memuru
3416	445	Kaptan
3416	461	Birinci Subay
3416	479	Kabin Amiri
3416	128	Kabin Memuru
3416	129	Kabin Memuru
3416	159	Kabin Memuru
3417	445	Kaptan
3417	461	Birinci Subay
3417	479	Kabin Amiri
3417	128	Kabin Memuru
3417	129	Kabin Memuru
3417	159	Kabin Memuru
3415	445	Kaptan
3415	461	Birinci Subay
3415	479	Kabin Amiri
3415	128	Kabin Memuru
3415	129	Kabin Memuru
3415	159	Kabin Memuru
3418	445	Kaptan
3418	461	Birinci Subay
3418	479	Kabin Amiri
3418	128	Kabin Memuru
3418	129	Kabin Memuru
3418	159	Kabin Memuru
1508	446	Kaptan
1508	17	Birinci Subay
1508	72	Kabin Amiri
1508	480	Kabin Memuru
1508	481	Kabin Memuru
1508	482	Kabin Memuru
1515	446	Kaptan
1515	17	Birinci Subay
1515	72	Kabin Amiri
1515	480	Kabin Memuru
1515	481	Kabin Memuru
1515	482	Kabin Memuru
1522	447	Kaptan
1522	458	Birinci Subay
1522	76	Kabin Amiri
1522	483	Kabin Memuru
1522	484	Kabin Memuru
1522	485	Kabin Memuru
1530	447	Kaptan
1530	458	Birinci Subay
1530	76	Kabin Amiri
1530	483	Kabin Memuru
1530	484	Kabin Memuru
1530	485	Kabin Memuru
3405	38	Kaptan
3405	43	Birinci Subay
3405	77	Kabin Amiri
3405	20	Kabin Memuru
3405	22	Kabin Memuru
3405	23	Kabin Memuru
3408	38	Kaptan
3408	43	Birinci Subay
3408	77	Kabin Amiri
3408	20	Kabin Memuru
3408	22	Kabin Memuru
3408	23	Kabin Memuru
3406	28	Kaptan
3406	35	Birinci Subay
3406	79	Kabin Amiri
3406	486	Kabin Memuru
3406	487	Kabin Memuru
3406	488	Kabin Memuru
3407	28	Kaptan
3407	35	Birinci Subay
3407	79	Kabin Amiri
3407	486	Kabin Memuru
3407	487	Kabin Memuru
3407	488	Kabin Memuru
3419	450	Kaptan
3419	65	Birinci Subay
3419	81	Kabin Amiri
3420	450	Kaptan
3420	65	Birinci Subay
3420	81	Kabin Amiri
1531	34	Kaptan
1531	18	Birinci Subay
1531	464	Kabin Amiri
1531	98	Kabin Memuru
1531	489	Kabin Memuru
1531	490	Kabin Memuru
1536	34	Kaptan
1536	18	Birinci Subay
1536	464	Kabin Amiri
1536	98	Kabin Memuru
1536	489	Kabin Memuru
1536	490	Kabin Memuru
1543	34	Kaptan
1543	18	Birinci Subay
1543	464	Kabin Amiri
1543	98	Kabin Memuru
1543	489	Kabin Memuru
1543	490	Kabin Memuru
1547	34	Kaptan
1547	18	Birinci Subay
1547	464	Kabin Amiri
1547	98	Kabin Memuru
1547	489	Kabin Memuru
1547	490	Kabin Memuru
1555	440	Kaptan
1555	453	Birinci Subay
1555	465	Kabin Amiri
1555	491	Kabin Memuru
1555	492	Kabin Memuru
1555	493	Kabin Memuru
1558	440	Kaptan
1558	453	Birinci Subay
1558	465	Kabin Amiri
1558	491	Kabin Memuru
1558	492	Kabin Memuru
1558	493	Kabin Memuru
1532	441	Kaptan
1532	454	Birinci Subay
1532	466	Kabin Amiri
1532	494	Kabin Memuru
1532	495	Kabin Memuru
1532	496	Kabin Memuru
1537	441	Kaptan
1537	454	Birinci Subay
1537	466	Kabin Amiri
1537	494	Kabin Memuru
1537	495	Kabin Memuru
1537	496	Kabin Memuru
1542	441	Kaptan
1542	454	Birinci Subay
1542	466	Kabin Amiri
1542	494	Kabin Memuru
1542	495	Kabin Memuru
1542	496	Kabin Memuru
1544	441	Kaptan
1544	454	Birinci Subay
1544	466	Kabin Amiri
1544	494	Kabin Memuru
1544	495	Kabin Memuru
1544	496	Kabin Memuru
1551	442	Kaptan
1551	455	Birinci Subay
1551	467	Kabin Amiri
1551	497	Kabin Memuru
1551	498	Kabin Memuru
1551	499	Kabin Memuru
1556	442	Kaptan
1556	455	Birinci Subay
1556	467	Kabin Amiri
1556	497	Kabin Memuru
1556	498	Kabin Memuru
1556	499	Kabin Memuru
1533	448	Kaptan
1533	459	Birinci Subay
1533	468	Kabin Amiri
1533	500	Kabin Memuru
1533	501	Kabin Memuru
1533	502	Kabin Memuru
1539	448	Kaptan
1539	459	Birinci Subay
1539	468	Kabin Amiri
1539	500	Kabin Memuru
1539	501	Kabin Memuru
1539	502	Kabin Memuru
1546	448	Kaptan
1546	459	Birinci Subay
1546	468	Kabin Amiri
1546	500	Kabin Memuru
933	15	Kaptan
939	15	Kaptan
945	15	Kaptan
948	15	Kaptan
933	17	Birinci Subay
939	17	Birinci Subay
945	17	Birinci Subay
948	17	Birinci Subay
933	81	Kabin Amiri
939	81	Kabin Amiri
945	81	Kabin Amiri
948	81	Kabin Amiri
933	111	Kabin Memuru
939	111	Kabin Memuru
945	111	Kabin Memuru
948	111	Kabin Memuru
933	112	Kabin Memuru
939	112	Kabin Memuru
945	112	Kabin Memuru
948	112	Kabin Memuru
933	113	Kabin Memuru
939	113	Kabin Memuru
945	113	Kabin Memuru
948	113	Kabin Memuru
957	46	Kaptan
959	46	Kaptan
957	45	Birinci Subay
959	45	Birinci Subay
957	82	Kabin Amiri
959	82	Kabin Amiri
957	114	Kabin Memuru
959	114	Kabin Memuru
957	115	Kabin Memuru
959	115	Kabin Memuru
957	116	Kabin Memuru
959	116	Kabin Memuru
963	48	Kaptan
969	48	Kaptan
975	48	Kaptan
978	48	Kaptan
963	47	Birinci Subay
969	47	Birinci Subay
975	47	Birinci Subay
978	47	Birinci Subay
963	4	Kabin Amiri
969	4	Kabin Amiri
975	4	Kabin Amiri
978	4	Kabin Amiri
963	117	Kabin Memuru
969	117	Kabin Memuru
975	117	Kabin Memuru
978	117	Kabin Memuru
963	118	Kabin Memuru
969	118	Kabin Memuru
975	118	Kabin Memuru
978	118	Kabin Memuru
963	119	Kabin Memuru
969	119	Kabin Memuru
975	119	Kabin Memuru
978	119	Kabin Memuru
987	50	Kaptan
989	50	Kaptan
987	49	Birinci Subay
989	49	Birinci Subay
987	19	Kabin Amiri
989	19	Kabin Amiri
987	120	Kabin Memuru
989	120	Kabin Memuru
987	121	Kabin Memuru
989	121	Kabin Memuru
987	122	Kabin Memuru
989	122	Kabin Memuru
993	52	Kaptan
999	52	Kaptan
1005	52	Kaptan
1008	52	Kaptan
993	51	Birinci Subay
999	51	Birinci Subay
1005	51	Birinci Subay
1008	51	Birinci Subay
993	67	Kabin Amiri
999	67	Kabin Amiri
1005	67	Kabin Amiri
1008	67	Kabin Amiri
993	123	Kabin Memuru
999	123	Kabin Memuru
1005	123	Kabin Memuru
1008	123	Kabin Memuru
993	124	Kabin Memuru
999	124	Kabin Memuru
1005	124	Kabin Memuru
1008	124	Kabin Memuru
993	125	Kabin Memuru
999	125	Kabin Memuru
1005	125	Kabin Memuru
1008	125	Kabin Memuru
1017	54	Kaptan
1019	54	Kaptan
1017	55	Birinci Subay
1019	55	Birinci Subay
1017	68	Kabin Amiri
1019	68	Kabin Amiri
1017	126	Kabin Memuru
1019	126	Kabin Memuru
1017	127	Kabin Memuru
1019	127	Kabin Memuru
1017	128	Kabin Memuru
1019	128	Kabin Memuru
1023	56	Kaptan
1029	56	Kaptan
1035	56	Kaptan
1047	56	Kaptan
1023	53	Birinci Subay
1029	53	Birinci Subay
1035	53	Birinci Subay
1047	53	Birinci Subay
1023	69	Kabin Amiri
1029	69	Kabin Amiri
1035	69	Kabin Amiri
1047	69	Kabin Amiri
1023	129	Kabin Memuru
1029	129	Kabin Memuru
1035	129	Kabin Memuru
1047	129	Kabin Memuru
1023	130	Kabin Memuru
1029	130	Kabin Memuru
1035	130	Kabin Memuru
1047	130	Kabin Memuru
1023	131	Kabin Memuru
1029	131	Kabin Memuru
1035	131	Kabin Memuru
1047	131	Kabin Memuru
1049	58	Kaptan
1049	57	Birinci Subay
1049	70	Kabin Amiri
1049	132	Kabin Memuru
1049	133	Kabin Memuru
1049	134	Kabin Memuru
1053	60	Kaptan
1059	60	Kaptan
1066	60	Kaptan
1068	60	Kaptan
1053	59	Birinci Subay
1059	59	Birinci Subay
1066	59	Birinci Subay
1068	59	Birinci Subay
1053	72	Kabin Amiri
1059	72	Kabin Amiri
1066	72	Kabin Amiri
1068	72	Kabin Amiri
1053	135	Kabin Memuru
1059	135	Kabin Memuru
1066	135	Kabin Memuru
1068	135	Kabin Memuru
1053	136	Kabin Memuru
1059	136	Kabin Memuru
1066	136	Kabin Memuru
1068	136	Kabin Memuru
1053	20	Kabin Memuru
1059	20	Kabin Memuru
1066	20	Kabin Memuru
1068	20	Kabin Memuru
1077	15	Kaptan
1079	15	Kaptan
1077	17	Birinci Subay
1079	17	Birinci Subay
1077	75	Kabin Amiri
1079	75	Kabin Amiri
1077	21	Kabin Memuru
1079	21	Kabin Memuru
1077	22	Kabin Memuru
1079	22	Kabin Memuru
1077	23	Kabin Memuru
1079	23	Kabin Memuru
1083	46	Kaptan
1089	46	Kaptan
1096	46	Kaptan
1098	46	Kaptan
1083	45	Birinci Subay
1089	45	Birinci Subay
1096	45	Birinci Subay
1098	45	Birinci Subay
1083	73	Kabin Amiri
1089	73	Kabin Amiri
1096	73	Kabin Amiri
1098	73	Kabin Amiri
1083	83	Kabin Memuru
1089	83	Kabin Memuru
1096	83	Kabin Memuru
1098	83	Kabin Memuru
1083	84	Kabin Memuru
1089	84	Kabin Memuru
1096	84	Kabin Memuru
1098	84	Kabin Memuru
1083	85	Kabin Memuru
1089	85	Kabin Memuru
1096	85	Kabin Memuru
1098	85	Kabin Memuru
1107	48	Kaptan
1109	48	Kaptan
1107	47	Birinci Subay
1109	47	Birinci Subay
1107	74	Kabin Amiri
1109	74	Kabin Amiri
1107	86	Kabin Memuru
1109	86	Kabin Memuru
1107	87	Kabin Memuru
1109	87	Kabin Memuru
1107	88	Kabin Memuru
1109	88	Kabin Memuru
1113	50	Kaptan
1119	50	Kaptan
1125	50	Kaptan
1128	50	Kaptan
1113	49	Birinci Subay
1119	49	Birinci Subay
1125	49	Birinci Subay
1128	49	Birinci Subay
1113	76	Kabin Amiri
1119	76	Kabin Amiri
1125	76	Kabin Amiri
1128	76	Kabin Amiri
1113	89	Kabin Memuru
1119	89	Kabin Memuru
1125	89	Kabin Memuru
1128	89	Kabin Memuru
1113	90	Kabin Memuru
1119	90	Kabin Memuru
1125	90	Kabin Memuru
1128	90	Kabin Memuru
1113	91	Kabin Memuru
1119	91	Kabin Memuru
1125	91	Kabin Memuru
1128	91	Kabin Memuru
1137	52	Kaptan
1139	52	Kaptan
1137	51	Birinci Subay
1139	51	Birinci Subay
1137	79	Kabin Amiri
1139	79	Kabin Amiri
1137	92	Kabin Memuru
1139	92	Kabin Memuru
1137	93	Kabin Memuru
1139	93	Kabin Memuru
1137	94	Kabin Memuru
1139	94	Kabin Memuru
1143	54	Kaptan
1149	54	Kaptan
1155	54	Kaptan
1158	54	Kaptan
1143	53	Birinci Subay
1149	53	Birinci Subay
1155	53	Birinci Subay
1158	53	Birinci Subay
1143	77	Kabin Amiri
1149	77	Kabin Amiri
1155	77	Kabin Amiri
1158	77	Kabin Amiri
1143	24	Kabin Memuru
1149	24	Kabin Memuru
1155	24	Kabin Memuru
1158	24	Kabin Memuru
1143	95	Kabin Memuru
1149	95	Kabin Memuru
1155	95	Kabin Memuru
1158	95	Kabin Memuru
1143	96	Kabin Memuru
1149	96	Kabin Memuru
1155	96	Kabin Memuru
1158	96	Kabin Memuru
1167	56	Kaptan
1169	56	Kaptan
1167	55	Birinci Subay
1169	55	Birinci Subay
1167	78	Kabin Amiri
1169	78	Kabin Amiri
1167	97	Kabin Memuru
1169	97	Kabin Memuru
1167	98	Kabin Memuru
1169	98	Kabin Memuru
1167	99	Kabin Memuru
1169	99	Kabin Memuru
1173	58	Kaptan
1179	58	Kaptan
1186	58	Kaptan
1188	58	Kaptan
1173	57	Birinci Subay
1179	57	Birinci Subay
1186	57	Birinci Subay
1188	57	Birinci Subay
1173	81	Kabin Amiri
1179	81	Kabin Amiri
1186	81	Kabin Amiri
1188	81	Kabin Amiri
1173	100	Kabin Memuru
1179	100	Kabin Memuru
1186	100	Kabin Memuru
1188	100	Kabin Memuru
1173	101	Kabin Memuru
1179	101	Kabin Memuru
1186	101	Kabin Memuru
1188	101	Kabin Memuru
1173	102	Kabin Memuru
1179	102	Kabin Memuru
1186	102	Kabin Memuru
1188	102	Kabin Memuru
1197	60	Kaptan
1199	60	Kaptan
1197	59	Birinci Subay
1199	59	Birinci Subay
1197	19	Kabin Amiri
1199	19	Kabin Amiri
1197	103	Kabin Memuru
1199	103	Kabin Memuru
1197	104	Kabin Memuru
1199	104	Kabin Memuru
1197	105	Kabin Memuru
1199	105	Kabin Memuru
1203	15	Kaptan
1209	15	Kaptan
1216	15	Kaptan
1218	15	Kaptan
1203	17	Birinci Subay
1209	17	Birinci Subay
1216	17	Birinci Subay
1218	17	Birinci Subay
1203	71	Kabin Amiri
1209	71	Kabin Amiri
1216	71	Kabin Amiri
1218	71	Kabin Amiri
1203	106	Kabin Memuru
1209	106	Kabin Memuru
1216	106	Kabin Memuru
1218	106	Kabin Memuru
1203	107	Kabin Memuru
1209	107	Kabin Memuru
1216	107	Kabin Memuru
1218	107	Kabin Memuru
1203	108	Kabin Memuru
1209	108	Kabin Memuru
1216	108	Kabin Memuru
1218	108	Kabin Memuru
1227	46	Kaptan
1229	46	Kaptan
1227	45	Birinci Subay
1229	45	Birinci Subay
1227	82	Kabin Amiri
1229	82	Kabin Amiri
1227	109	Kabin Memuru
1229	109	Kabin Memuru
1227	110	Kabin Memuru
1229	110	Kabin Memuru
1227	111	Kabin Memuru
1229	111	Kabin Memuru
1233	48	Kaptan
1239	48	Kaptan
1246	48	Kaptan
1248	48	Kaptan
1233	47	Birinci Subay
1239	47	Birinci Subay
1246	47	Birinci Subay
1248	47	Birinci Subay
1233	4	Kabin Amiri
1239	4	Kabin Amiri
1246	4	Kabin Amiri
1248	4	Kabin Amiri
1233	112	Kabin Memuru
1239	112	Kabin Memuru
1246	112	Kabin Memuru
1248	112	Kabin Memuru
1233	113	Kabin Memuru
1239	113	Kabin Memuru
1246	113	Kabin Memuru
1248	113	Kabin Memuru
1233	114	Kabin Memuru
1239	114	Kabin Memuru
1246	114	Kabin Memuru
1248	114	Kabin Memuru
1257	50	Kaptan
1259	50	Kaptan
1257	49	Birinci Subay
1259	49	Birinci Subay
1257	67	Kabin Amiri
1259	67	Kabin Amiri
1257	115	Kabin Memuru
1259	115	Kabin Memuru
1257	116	Kabin Memuru
1259	116	Kabin Memuru
1257	117	Kabin Memuru
1259	117	Kabin Memuru
1263	52	Kaptan
1269	52	Kaptan
1276	52	Kaptan
1278	52	Kaptan
1263	51	Birinci Subay
1269	51	Birinci Subay
1276	51	Birinci Subay
1278	51	Birinci Subay
1263	68	Kabin Amiri
1269	68	Kabin Amiri
1276	68	Kabin Amiri
1278	68	Kabin Amiri
1263	118	Kabin Memuru
1269	118	Kabin Memuru
1276	118	Kabin Memuru
1278	118	Kabin Memuru
1263	119	Kabin Memuru
1269	119	Kabin Memuru
1276	119	Kabin Memuru
1278	119	Kabin Memuru
1263	120	Kabin Memuru
1269	120	Kabin Memuru
1276	120	Kabin Memuru
1278	120	Kabin Memuru
1287	54	Kaptan
1289	54	Kaptan
1287	53	Birinci Subay
1289	53	Birinci Subay
1287	69	Kabin Amiri
1289	69	Kabin Amiri
1287	121	Kabin Memuru
1289	121	Kabin Memuru
1287	122	Kabin Memuru
1289	122	Kabin Memuru
1287	123	Kabin Memuru
1289	123	Kabin Memuru
1546	501	Kabin Memuru
1546	502	Kabin Memuru
1548	448	Kaptan
1548	459	Birinci Subay
1548	468	Kabin Amiri
1548	500	Kabin Memuru
1548	501	Kabin Memuru
1548	502	Kabin Memuru
1557	48	Kaptan
1557	460	Birinci Subay
1557	469	Kabin Amiri
1557	503	Kabin Memuru
1557	504	Kabin Memuru
1557	505	Kabin Memuru
1559	48	Kaptan
1559	460	Birinci Subay
1559	469	Kabin Amiri
1559	503	Kabin Memuru
1559	504	Kabin Memuru
1559	505	Kabin Memuru
3426	443	Kaptan
3426	457	Birinci Subay
3426	470	Kabin Amiri
3426	506	Kabin Memuru
3426	507	Kabin Memuru
3426	508	Kabin Memuru
3427	443	Kaptan
3427	457	Birinci Subay
3427	470	Kabin Amiri
3427	506	Kabin Memuru
3427	507	Kabin Memuru
3427	508	Kabin Memuru
3425	444	Kaptan
3425	456	Birinci Subay
3425	471	Kabin Amiri
3425	509	Kabin Memuru
3425	87	Kabin Memuru
3425	88	Kabin Memuru
3428	444	Kaptan
3428	456	Birinci Subay
3428	471	Kabin Amiri
3428	509	Kabin Memuru
3428	87	Kabin Memuru
3428	88	Kabin Memuru
1534	14	Kaptan
1534	29	Birinci Subay
1534	472	Kabin Amiri
1534	92	Kabin Memuru
1534	96	Kabin Memuru
1534	101	Kabin Memuru
1534	109	Kabin Memuru
1540	14	Kaptan
1540	29	Birinci Subay
1540	472	Kabin Amiri
1540	92	Kabin Memuru
1540	96	Kabin Memuru
1540	101	Kabin Memuru
1540	109	Kabin Memuru
1549	14	Kaptan
1549	29	Birinci Subay
1549	472	Kabin Amiri
1549	92	Kabin Memuru
1549	96	Kabin Memuru
1549	101	Kabin Memuru
1549	109	Kabin Memuru
1553	14	Kaptan
1553	29	Birinci Subay
1553	472	Kabin Amiri
1553	92	Kabin Memuru
1553	96	Kabin Memuru
1553	101	Kabin Memuru
1553	109	Kabin Memuru
1535	451	Kaptan
1535	462	Birinci Subay
1535	474	Kabin Amiri
1541	451	Kaptan
1541	462	Birinci Subay
1541	474	Kabin Amiri
1550	451	Kaptan
1550	462	Birinci Subay
1550	474	Kabin Amiri
1554	451	Kaptan
1554	462	Birinci Subay
1554	474	Kabin Amiri
3429	30	Kaptan
3429	41	Birinci Subay
3429	476	Kabin Amiri
3429	110	Kabin Memuru
3429	111	Kabin Memuru
3429	112	Kabin Memuru
3429	115	Kabin Memuru
3430	30	Kaptan
3430	41	Birinci Subay
3430	476	Kabin Amiri
3430	110	Kabin Memuru
3430	111	Kabin Memuru
3430	112	Kabin Memuru
3430	115	Kabin Memuru
3432	445	Kaptan
3432	461	Birinci Subay
3432	478	Kabin Amiri
3432	116	Kabin Memuru
3432	133	Kabin Memuru
3432	134	Kabin Memuru
3433	445	Kaptan
3433	461	Birinci Subay
3433	478	Kabin Amiri
3433	116	Kabin Memuru
3433	133	Kabin Memuru
3433	134	Kabin Memuru
3431	445	Kaptan
3431	461	Birinci Subay
3431	478	Kabin Amiri
3431	116	Kabin Memuru
3431	133	Kabin Memuru
3431	134	Kabin Memuru
3434	445	Kaptan
3434	461	Birinci Subay
3434	478	Kabin Amiri
3434	116	Kabin Memuru
3434	133	Kabin Memuru
3434	134	Kabin Memuru
3435	452	Kaptan
3435	463	Birinci Subay
3435	477	Kabin Amiri
3436	452	Kaptan
3436	463	Birinci Subay
3436	477	Kabin Amiri
1538	446	Kaptan
1538	49	Birinci Subay
1538	75	Kabin Amiri
1538	159	Kabin Memuru
1538	480	Kabin Memuru
1538	481	Kabin Memuru
1545	446	Kaptan
1545	49	Birinci Subay
1545	75	Kabin Amiri
1545	159	Kabin Memuru
1545	480	Kabin Memuru
1545	481	Kabin Memuru
1552	447	Kaptan
1552	458	Birinci Subay
1552	473	Kabin Amiri
1552	482	Kabin Memuru
1552	483	Kabin Memuru
1552	484	Kabin Memuru
1560	447	Kaptan
1560	458	Birinci Subay
1560	473	Kabin Amiri
1560	482	Kabin Memuru
1560	483	Kabin Memuru
1560	484	Kabin Memuru
3421	32	Kaptan
3421	37	Birinci Subay
3421	80	Kabin Amiri
3421	20	Kabin Memuru
3421	22	Kabin Memuru
3421	23	Kabin Memuru
3424	32	Kaptan
3424	37	Birinci Subay
3424	80	Kabin Amiri
3424	20	Kabin Memuru
3424	22	Kabin Memuru
3424	23	Kabin Memuru
3422	28	Kaptan
3422	27	Birinci Subay
3422	475	Kabin Amiri
3422	485	Kabin Memuru
3422	486	Kabin Memuru
3422	487	Kabin Memuru
3423	28	Kaptan
3423	27	Birinci Subay
3423	475	Kabin Amiri
3423	485	Kabin Memuru
3423	486	Kabin Memuru
3423	487	Kabin Memuru
1561	40	Kaptan
1561	16	Birinci Subay
1561	464	Kabin Amiri
1561	107	Kabin Memuru
1561	488	Kabin Memuru
1561	489	Kabin Memuru
1566	40	Kaptan
1566	16	Birinci Subay
1566	464	Kabin Amiri
1566	107	Kabin Memuru
1566	488	Kabin Memuru
1566	489	Kabin Memuru
1573	40	Kaptan
1573	16	Birinci Subay
1573	464	Kabin Amiri
1573	107	Kabin Memuru
1573	488	Kabin Memuru
1573	489	Kabin Memuru
1577	40	Kaptan
1577	16	Birinci Subay
1577	464	Kabin Amiri
1577	107	Kabin Memuru
1577	488	Kabin Memuru
1577	489	Kabin Memuru
1585	42	Kaptan
1585	453	Birinci Subay
1585	465	Kabin Amiri
1585	490	Kabin Memuru
1585	491	Kabin Memuru
1585	492	Kabin Memuru
1588	42	Kaptan
1588	453	Birinci Subay
1588	465	Kabin Amiri
1588	490	Kabin Memuru
1588	491	Kabin Memuru
1588	492	Kabin Memuru
1562	44	Kaptan
1562	454	Birinci Subay
1562	466	Kabin Amiri
1562	494	Kabin Memuru
1562	495	Kabin Memuru
1562	496	Kabin Memuru
1567	44	Kaptan
1567	454	Birinci Subay
1567	466	Kabin Amiri
1567	494	Kabin Memuru
1567	495	Kabin Memuru
1567	496	Kabin Memuru
1572	44	Kaptan
1572	454	Birinci Subay
1572	466	Kabin Amiri
1572	494	Kabin Memuru
1572	495	Kabin Memuru
1572	496	Kabin Memuru
1574	44	Kaptan
1574	454	Birinci Subay
1574	466	Kabin Amiri
1574	494	Kabin Memuru
1574	495	Kabin Memuru
1574	496	Kabin Memuru
1582	440	Kaptan
1582	455	Birinci Subay
1582	467	Kabin Amiri
1582	493	Kabin Memuru
1582	497	Kabin Memuru
1582	498	Kabin Memuru
1586	440	Kaptan
1586	455	Birinci Subay
1586	467	Kabin Amiri
1586	493	Kabin Memuru
1586	497	Kabin Memuru
1586	498	Kabin Memuru
1563	46	Kaptan
1563	47	Birinci Subay
1563	468	Kabin Amiri
1563	500	Kabin Memuru
1563	501	Kabin Memuru
1563	502	Kabin Memuru
1569	46	Kaptan
1569	47	Birinci Subay
1569	468	Kabin Amiri
1569	500	Kabin Memuru
1569	501	Kabin Memuru
1569	502	Kabin Memuru
1576	46	Kaptan
1576	47	Birinci Subay
1576	468	Kabin Amiri
1576	500	Kabin Memuru
1576	501	Kabin Memuru
1576	502	Kabin Memuru
1578	46	Kaptan
1578	47	Birinci Subay
1578	468	Kabin Amiri
1578	500	Kabin Memuru
1578	501	Kabin Memuru
1578	502	Kabin Memuru
1587	48	Kaptan
1587	49	Birinci Subay
1587	469	Kabin Amiri
1587	499	Kabin Memuru
1587	503	Kabin Memuru
1587	504	Kabin Memuru
1589	48	Kaptan
1589	49	Birinci Subay
1589	469	Kabin Amiri
1589	499	Kabin Memuru
1589	503	Kabin Memuru
1589	504	Kabin Memuru
3442	441	Kaptan
3442	457	Birinci Subay
3442	470	Kabin Amiri
3442	506	Kabin Memuru
3442	507	Kabin Memuru
3442	508	Kabin Memuru
3443	441	Kaptan
3443	457	Birinci Subay
3443	470	Kabin Amiri
3443	506	Kabin Memuru
3443	507	Kabin Memuru
3443	508	Kabin Memuru
3441	442	Kaptan
3441	456	Birinci Subay
3441	471	Kabin Amiri
3441	505	Kabin Memuru
3441	509	Kabin Memuru
3441	83	Kabin Memuru
3444	442	Kaptan
3444	456	Birinci Subay
3444	471	Kabin Amiri
3444	505	Kabin Memuru
3444	509	Kabin Memuru
3444	83	Kabin Memuru
1564	443	Kaptan
1564	18	Birinci Subay
1564	472	Kabin Amiri
1564	84	Kabin Memuru
1564	85	Kabin Memuru
1564	90	Kabin Memuru
1564	91	Kabin Memuru
1570	443	Kaptan
1570	18	Birinci Subay
1570	472	Kabin Amiri
1570	84	Kabin Memuru
1570	85	Kabin Memuru
1570	90	Kabin Memuru
1570	91	Kabin Memuru
1579	443	Kaptan
1579	18	Birinci Subay
1579	472	Kabin Amiri
1579	84	Kabin Memuru
1579	85	Kabin Memuru
1579	90	Kabin Memuru
1579	91	Kabin Memuru
1583	443	Kaptan
1583	18	Birinci Subay
1583	472	Kabin Amiri
1583	84	Kabin Memuru
1583	85	Kabin Memuru
1583	90	Kabin Memuru
1583	91	Kabin Memuru
1565	64	Kaptan
1565	63	Birinci Subay
1565	476	Kabin Amiri
1571	64	Kaptan
1571	63	Birinci Subay
1571	476	Kabin Amiri
1580	64	Kaptan
1580	63	Birinci Subay
1580	476	Kabin Amiri
1584	64	Kaptan
1584	63	Birinci Subay
1584	476	Kabin Amiri
3445	3	Kaptan
3445	39	Birinci Subay
3445	4	Kabin Amiri
3445	92	Kabin Memuru
3445	93	Kabin Memuru
3445	98	Kabin Memuru
3445	124	Kabin Memuru
3446	3	Kaptan
3446	39	Birinci Subay
3446	4	Kabin Amiri
3446	92	Kabin Memuru
3446	93	Kabin Memuru
3446	98	Kabin Memuru
3446	124	Kabin Memuru
3448	50	Kaptan
3448	51	Birinci Subay
3448	74	Kabin Amiri
3448	125	Kabin Memuru
3448	130	Kabin Memuru
3448	131	Kabin Memuru
3449	50	Kaptan
3449	51	Birinci Subay
3449	74	Kabin Amiri
3449	125	Kabin Memuru
3449	130	Kabin Memuru
3449	131	Kabin Memuru
3447	50	Kaptan
3447	51	Birinci Subay
3447	74	Kabin Amiri
3447	125	Kabin Memuru
3447	130	Kabin Memuru
3447	131	Kabin Memuru
3450	50	Kaptan
3450	51	Birinci Subay
3450	74	Kabin Amiri
3450	125	Kabin Memuru
3450	130	Kabin Memuru
3450	131	Kabin Memuru
1568	52	Kaptan
1568	53	Birinci Subay
1568	474	Kabin Amiri
1568	132	Kabin Memuru
1568	135	Kabin Memuru
1568	136	Kabin Memuru
1575	52	Kaptan
1575	53	Birinci Subay
1575	474	Kabin Amiri
1575	132	Kabin Memuru
1575	135	Kabin Memuru
1575	136	Kabin Memuru
1581	56	Kaptan
1581	55	Birinci Subay
1581	473	Kabin Amiri
1581	88	Kabin Memuru
1581	159	Kabin Memuru
1581	480	Kabin Memuru
1590	56	Kaptan
1590	55	Birinci Subay
1590	473	Kabin Amiri
1590	88	Kabin Memuru
1590	159	Kabin Memuru
1590	480	Kabin Memuru
3451	449	Kaptan
3451	462	Birinci Subay
3451	75	Kabin Amiri
3452	449	Kaptan
3452	462	Birinci Subay
3452	75	Kabin Amiri
3437	34	Kaptan
3437	43	Birinci Subay
3437	80	Kabin Amiri
3437	481	Kabin Memuru
3437	20	Kabin Memuru
3437	24	Kabin Memuru
3440	34	Kaptan
3440	43	Birinci Subay
3440	80	Kabin Amiri
3440	481	Kabin Memuru
3440	20	Kabin Memuru
3440	24	Kabin Memuru
3438	444	Kaptan
3438	27	Birinci Subay
3438	475	Kabin Amiri
3438	482	Kabin Memuru
3438	483	Kabin Memuru
3438	484	Kabin Memuru
3439	444	Kaptan
3439	27	Birinci Subay
3439	475	Kabin Amiri
3439	482	Kabin Memuru
3439	483	Kabin Memuru
3439	484	Kabin Memuru
1591	36	Kaptan
1591	16	Birinci Subay
1591	477	Kabin Amiri
1591	107	Kabin Memuru
1591	87	Kabin Memuru
1591	89	Kabin Memuru
1596	36	Kaptan
1596	16	Birinci Subay
1596	477	Kabin Amiri
1596	107	Kabin Memuru
1596	87	Kabin Memuru
1596	89	Kabin Memuru
1603	36	Kaptan
1603	16	Birinci Subay
1603	477	Kabin Amiri
1603	107	Kabin Memuru
1603	87	Kabin Memuru
1603	89	Kabin Memuru
1607	36	Kaptan
1607	16	Birinci Subay
1607	477	Kabin Amiri
1607	107	Kabin Memuru
1607	87	Kabin Memuru
1607	89	Kabin Memuru
1615	38	Kaptan
1615	453	Birinci Subay
1615	478	Kabin Amiri
1615	90	Kabin Memuru
1615	92	Kabin Memuru
1615	93	Kabin Memuru
1618	38	Kaptan
1618	453	Birinci Subay
1618	478	Kabin Amiri
1618	90	Kabin Memuru
1618	92	Kabin Memuru
1618	93	Kabin Memuru
1592	40	Kaptan
1592	454	Birinci Subay
1592	479	Kabin Amiri
1592	94	Kabin Memuru
1592	95	Kabin Memuru
1592	96	Kabin Memuru
1597	40	Kaptan
1597	454	Birinci Subay
1597	479	Kabin Amiri
1597	94	Kabin Memuru
1597	95	Kabin Memuru
1597	96	Kabin Memuru
1602	40	Kaptan
1602	454	Birinci Subay
1602	479	Kabin Amiri
1602	94	Kabin Memuru
1602	95	Kabin Memuru
1602	96	Kabin Memuru
1604	40	Kaptan
1604	454	Birinci Subay
1604	479	Kabin Amiri
1604	94	Kabin Memuru
1604	95	Kabin Memuru
1604	96	Kabin Memuru
1611	42	Kaptan
1611	455	Birinci Subay
1611	4	Kabin Amiri
1611	97	Kabin Memuru
1611	99	Kabin Memuru
1611	100	Kabin Memuru
1616	42	Kaptan
1616	455	Birinci Subay
1616	4	Kabin Amiri
1616	97	Kabin Memuru
1616	99	Kabin Memuru
1616	100	Kabin Memuru
1593	50	Kaptan
1593	17	Birinci Subay
1593	19	Kabin Amiri
1593	101	Kabin Memuru
1593	102	Kabin Memuru
1593	103	Kabin Memuru
1599	50	Kaptan
1599	17	Birinci Subay
1599	19	Kabin Amiri
1599	101	Kabin Memuru
1599	102	Kabin Memuru
1599	103	Kabin Memuru
1605	50	Kaptan
1605	17	Birinci Subay
1605	19	Kabin Amiri
1605	101	Kabin Memuru
1605	102	Kabin Memuru
1605	103	Kabin Memuru
1608	50	Kaptan
1608	17	Birinci Subay
1608	19	Kabin Amiri
1608	101	Kabin Memuru
1608	102	Kabin Memuru
1608	103	Kabin Memuru
1617	52	Kaptan
1617	53	Birinci Subay
1617	67	Kabin Amiri
1617	104	Kabin Memuru
1617	105	Kabin Memuru
1617	106	Kabin Memuru
1619	52	Kaptan
1619	53	Birinci Subay
1619	67	Kabin Amiri
1619	104	Kabin Memuru
1619	105	Kabin Memuru
1619	106	Kabin Memuru
3458	441	Kaptan
3458	29	Birinci Subay
3458	68	Kabin Amiri
3458	108	Kabin Memuru
3458	109	Kabin Memuru
3458	110	Kabin Memuru
3459	441	Kaptan
3459	29	Birinci Subay
3459	68	Kabin Amiri
3459	108	Kabin Memuru
3459	109	Kabin Memuru
3459	110	Kabin Memuru
3457	440	Kaptan
3457	31	Birinci Subay
3457	69	Kabin Amiri
3457	113	Kabin Memuru
3457	114	Kabin Memuru
3457	115	Kabin Memuru
3460	440	Kaptan
3460	31	Birinci Subay
3460	69	Kabin Amiri
3460	113	Kabin Memuru
3460	114	Kabin Memuru
3460	115	Kabin Memuru
1594	14	Kaptan
1594	35	Birinci Subay
1594	70	Kabin Amiri
1594	116	Kabin Memuru
1594	117	Kabin Memuru
1594	118	Kabin Memuru
1594	119	Kabin Memuru
1600	14	Kaptan
1600	35	Birinci Subay
1600	70	Kabin Amiri
1600	116	Kabin Memuru
1600	117	Kabin Memuru
1600	118	Kabin Memuru
1600	119	Kabin Memuru
1609	14	Kaptan
1609	35	Birinci Subay
1609	70	Kabin Amiri
1609	116	Kabin Memuru
1609	117	Kabin Memuru
1609	118	Kabin Memuru
1609	119	Kabin Memuru
1613	14	Kaptan
1613	35	Birinci Subay
1613	70	Kabin Amiri
1613	116	Kabin Memuru
1613	117	Kabin Memuru
1613	118	Kabin Memuru
1613	119	Kabin Memuru
1595	450	Kaptan
1595	61	Birinci Subay
1595	71	Kabin Amiri
1601	450	Kaptan
1601	61	Birinci Subay
1601	71	Kabin Amiri
1610	450	Kaptan
1610	61	Birinci Subay
1610	71	Kabin Amiri
1614	450	Kaptan
1614	61	Birinci Subay
1614	71	Kabin Amiri
3461	30	Kaptan
3461	37	Birinci Subay
3461	73	Kabin Amiri
3461	120	Kabin Memuru
3461	121	Kabin Memuru
3461	122	Kabin Memuru
3461	123	Kabin Memuru
3462	30	Kaptan
3462	37	Birinci Subay
3462	73	Kabin Amiri
3462	120	Kabin Memuru
3462	121	Kabin Memuru
3462	122	Kabin Memuru
3462	123	Kabin Memuru
3464	54	Kaptan
3464	57	Birinci Subay
3464	75	Kabin Amiri
3464	124	Kabin Memuru
3464	125	Kabin Memuru
3464	126	Kabin Memuru
3465	54	Kaptan
3465	57	Birinci Subay
3465	75	Kabin Amiri
3465	124	Kabin Memuru
3465	125	Kabin Memuru
3465	126	Kabin Memuru
3463	54	Kaptan
3463	57	Birinci Subay
3463	75	Kabin Amiri
3463	124	Kabin Memuru
3463	125	Kabin Memuru
3463	126	Kabin Memuru
3466	54	Kaptan
3466	57	Birinci Subay
3466	75	Kabin Amiri
3466	124	Kabin Memuru
3466	125	Kabin Memuru
3466	126	Kabin Memuru
1598	58	Kaptan
1598	59	Birinci Subay
1598	76	Kabin Amiri
1598	127	Kabin Memuru
1598	128	Kabin Memuru
1598	129	Kabin Memuru
1606	58	Kaptan
1606	59	Birinci Subay
1606	76	Kabin Amiri
1606	127	Kabin Memuru
1606	128	Kabin Memuru
1606	129	Kabin Memuru
1612	60	Kaptan
1612	55	Birinci Subay
1612	77	Kabin Amiri
1612	130	Kabin Memuru
1612	131	Kabin Memuru
1612	133	Kabin Memuru
1620	60	Kaptan
1620	55	Birinci Subay
1620	77	Kabin Amiri
1620	130	Kabin Memuru
1620	131	Kabin Memuru
1620	133	Kabin Memuru
3453	34	Kaptan
3453	39	Birinci Subay
3453	78	Kabin Amiri
3453	134	Kabin Memuru
3453	135	Kabin Memuru
3453	136	Kabin Memuru
3456	34	Kaptan
3456	39	Birinci Subay
3456	78	Kabin Amiri
3456	134	Kabin Memuru
3456	135	Kabin Memuru
3456	136	Kabin Memuru
3454	442	Kaptan
3454	41	Birinci Subay
3454	79	Kabin Amiri
3454	485	Kabin Memuru
3454	486	Kabin Memuru
3454	487	Kabin Memuru
3455	442	Kaptan
3455	41	Birinci Subay
3455	79	Kabin Amiri
3455	485	Kabin Memuru
3455	486	Kabin Memuru
3455	487	Kabin Memuru
3467	451	Kaptan
3467	462	Birinci Subay
3467	80	Kabin Amiri
3468	451	Kaptan
3468	462	Birinci Subay
3468	80	Kabin Amiri
1621	40	Kaptan
1621	16	Birinci Subay
1621	82	Kabin Amiri
1621	107	Kabin Memuru
1621	22	Kabin Memuru
1621	23	Kabin Memuru
1626	40	Kaptan
1626	16	Birinci Subay
1626	82	Kabin Amiri
1626	107	Kabin Memuru
1626	22	Kabin Memuru
1626	23	Kabin Memuru
1633	40	Kaptan
1633	16	Birinci Subay
1633	82	Kabin Amiri
1633	107	Kabin Memuru
1633	22	Kabin Memuru
1633	23	Kabin Memuru
1637	40	Kaptan
1637	16	Birinci Subay
1637	82	Kabin Amiri
1637	107	Kabin Memuru
1637	22	Kabin Memuru
1637	23	Kabin Memuru
1645	38	Kaptan
1645	456	Birinci Subay
1645	4	Kabin Amiri
1645	24	Kabin Memuru
1645	83	Kabin Memuru
1645	84	Kabin Memuru
1648	38	Kaptan
1648	456	Birinci Subay
1648	4	Kabin Amiri
1648	24	Kabin Memuru
1648	83	Kabin Memuru
1648	84	Kabin Memuru
1622	44	Kaptan
1622	457	Birinci Subay
1622	19	Kabin Amiri
1622	85	Kabin Memuru
1622	89	Kabin Memuru
1622	91	Kabin Memuru
1627	44	Kaptan
1627	457	Birinci Subay
1627	19	Kabin Amiri
1627	85	Kabin Memuru
1627	89	Kabin Memuru
1627	91	Kabin Memuru
1632	44	Kaptan
1632	457	Birinci Subay
1632	19	Kabin Amiri
1632	85	Kabin Memuru
1632	89	Kabin Memuru
1632	91	Kabin Memuru
1634	44	Kaptan
1634	457	Birinci Subay
1634	19	Kabin Amiri
1634	85	Kabin Memuru
1634	89	Kabin Memuru
1634	91	Kabin Memuru
1641	42	Kaptan
1641	29	Birinci Subay
1641	67	Kabin Amiri
1641	93	Kabin Memuru
1641	94	Kabin Memuru
1641	95	Kabin Memuru
1646	42	Kaptan
1646	29	Birinci Subay
1646	67	Kabin Amiri
1646	93	Kabin Memuru
1646	94	Kabin Memuru
1646	95	Kabin Memuru
1623	46	Kaptan
1623	17	Birinci Subay
1623	68	Kabin Amiri
1623	96	Kabin Memuru
1623	101	Kabin Memuru
1623	102	Kabin Memuru
1629	46	Kaptan
1629	17	Birinci Subay
1629	68	Kabin Amiri
1629	96	Kabin Memuru
1629	101	Kabin Memuru
1629	102	Kabin Memuru
1636	46	Kaptan
1636	17	Birinci Subay
1636	68	Kabin Amiri
1636	96	Kabin Memuru
1636	101	Kabin Memuru
1636	102	Kabin Memuru
1638	46	Kaptan
1638	17	Birinci Subay
1638	68	Kabin Amiri
1638	96	Kabin Memuru
1638	101	Kabin Memuru
1638	102	Kabin Memuru
1647	54	Kaptan
1647	45	Birinci Subay
1647	69	Kabin Amiri
1647	97	Kabin Memuru
1647	99	Kabin Memuru
1647	100	Kabin Memuru
1649	54	Kaptan
1649	45	Birinci Subay
1649	69	Kabin Amiri
1649	97	Kabin Memuru
1649	99	Kabin Memuru
1649	100	Kabin Memuru
3474	443	Kaptan
3474	43	Birinci Subay
3474	72	Kabin Amiri
3474	103	Kabin Memuru
3474	108	Kabin Memuru
3474	109	Kabin Memuru
3475	443	Kaptan
3475	43	Birinci Subay
3475	72	Kabin Amiri
3475	103	Kabin Memuru
3475	108	Kabin Memuru
3475	109	Kabin Memuru
3473	444	Kaptan
3473	31	Birinci Subay
3473	70	Kabin Amiri
3473	104	Kabin Memuru
934	32	Kaptan
940	32	Kaptan
950	32	Kaptan
953	32	Kaptan
934	31	Birinci Subay
940	31	Birinci Subay
950	31	Birinci Subay
953	31	Birinci Subay
934	79	Kabin Amiri
940	79	Kabin Amiri
950	79	Kabin Amiri
953	79	Kabin Amiri
934	85	Kabin Memuru
940	85	Kabin Memuru
950	85	Kabin Memuru
953	85	Kabin Memuru
934	86	Kabin Memuru
940	86	Kabin Memuru
950	86	Kabin Memuru
953	86	Kabin Memuru
934	87	Kabin Memuru
940	87	Kabin Memuru
950	87	Kabin Memuru
953	87	Kabin Memuru
934	88	Kabin Memuru
940	88	Kabin Memuru
950	88	Kabin Memuru
953	88	Kabin Memuru
964	34	Kaptan
970	34	Kaptan
979	34	Kaptan
983	34	Kaptan
964	33	Birinci Subay
970	33	Birinci Subay
979	33	Birinci Subay
983	33	Birinci Subay
964	80	Kabin Amiri
970	80	Kabin Amiri
979	80	Kabin Amiri
983	80	Kabin Amiri
964	90	Kabin Memuru
970	90	Kabin Memuru
979	90	Kabin Memuru
983	90	Kabin Memuru
964	91	Kabin Memuru
970	91	Kabin Memuru
979	91	Kabin Memuru
983	91	Kabin Memuru
964	92	Kabin Memuru
970	92	Kabin Memuru
979	92	Kabin Memuru
983	92	Kabin Memuru
964	93	Kabin Memuru
970	93	Kabin Memuru
979	93	Kabin Memuru
983	93	Kabin Memuru
994	36	Kaptan
1000	36	Kaptan
1010	36	Kaptan
1013	36	Kaptan
994	35	Birinci Subay
1000	35	Birinci Subay
1010	35	Birinci Subay
1013	35	Birinci Subay
994	81	Kabin Amiri
1000	81	Kabin Amiri
1010	81	Kabin Amiri
1013	81	Kabin Amiri
994	89	Kabin Memuru
1000	89	Kabin Memuru
1010	89	Kabin Memuru
1013	89	Kabin Memuru
994	96	Kabin Memuru
1000	96	Kabin Memuru
1010	96	Kabin Memuru
1013	96	Kabin Memuru
994	97	Kabin Memuru
1000	97	Kabin Memuru
1010	97	Kabin Memuru
1013	97	Kabin Memuru
994	98	Kabin Memuru
1000	98	Kabin Memuru
1010	98	Kabin Memuru
1013	98	Kabin Memuru
1024	40	Kaptan
1030	40	Kaptan
1040	40	Kaptan
1043	40	Kaptan
1024	39	Birinci Subay
1030	39	Birinci Subay
1040	39	Birinci Subay
1043	39	Birinci Subay
1024	82	Kabin Amiri
1030	82	Kabin Amiri
1040	82	Kabin Amiri
1043	82	Kabin Amiri
1024	94	Kabin Memuru
1030	94	Kabin Memuru
1040	94	Kabin Memuru
1043	94	Kabin Memuru
1024	95	Kabin Memuru
1030	95	Kabin Memuru
1040	95	Kabin Memuru
1043	95	Kabin Memuru
1024	102	Kabin Memuru
1030	102	Kabin Memuru
1040	102	Kabin Memuru
1043	102	Kabin Memuru
1024	103	Kabin Memuru
1030	103	Kabin Memuru
1040	103	Kabin Memuru
1043	103	Kabin Memuru
1054	38	Kaptan
1060	38	Kaptan
1069	38	Kaptan
1073	38	Kaptan
1054	37	Birinci Subay
1060	37	Birinci Subay
1069	37	Birinci Subay
1073	37	Birinci Subay
1054	4	Kabin Amiri
1060	4	Kabin Amiri
1069	4	Kabin Amiri
1073	4	Kabin Amiri
1054	99	Kabin Memuru
1060	99	Kabin Memuru
1069	99	Kabin Memuru
1073	99	Kabin Memuru
1054	100	Kabin Memuru
1060	100	Kabin Memuru
1069	100	Kabin Memuru
1073	100	Kabin Memuru
1054	101	Kabin Memuru
1060	101	Kabin Memuru
1069	101	Kabin Memuru
1073	101	Kabin Memuru
1054	108	Kabin Memuru
1060	108	Kabin Memuru
1069	108	Kabin Memuru
1073	108	Kabin Memuru
1084	42	Kaptan
1090	42	Kaptan
1099	42	Kaptan
1103	42	Kaptan
1084	41	Birinci Subay
1090	41	Birinci Subay
1099	41	Birinci Subay
1103	41	Birinci Subay
1084	19	Kabin Amiri
1090	19	Kabin Amiri
1099	19	Kabin Amiri
1103	19	Kabin Amiri
1084	104	Kabin Memuru
1090	104	Kabin Memuru
1099	104	Kabin Memuru
1103	104	Kabin Memuru
1084	105	Kabin Memuru
1090	105	Kabin Memuru
1099	105	Kabin Memuru
1103	105	Kabin Memuru
1084	106	Kabin Memuru
1090	106	Kabin Memuru
1099	106	Kabin Memuru
1103	106	Kabin Memuru
1084	107	Kabin Memuru
1090	107	Kabin Memuru
1099	107	Kabin Memuru
1103	107	Kabin Memuru
1114	44	Kaptan
1120	44	Kaptan
1130	44	Kaptan
1133	44	Kaptan
1114	43	Birinci Subay
1120	43	Birinci Subay
1130	43	Birinci Subay
1133	43	Birinci Subay
1114	67	Kabin Amiri
1120	67	Kabin Amiri
1130	67	Kabin Amiri
1133	67	Kabin Amiri
1114	109	Kabin Memuru
1120	109	Kabin Memuru
1130	109	Kabin Memuru
1133	109	Kabin Memuru
1114	110	Kabin Memuru
1120	110	Kabin Memuru
1130	110	Kabin Memuru
1133	110	Kabin Memuru
1114	111	Kabin Memuru
1120	111	Kabin Memuru
1130	111	Kabin Memuru
1133	111	Kabin Memuru
1114	112	Kabin Memuru
1120	112	Kabin Memuru
1130	112	Kabin Memuru
1133	112	Kabin Memuru
1144	14	Kaptan
1150	14	Kaptan
1159	14	Kaptan
1163	14	Kaptan
1144	16	Birinci Subay
1150	16	Birinci Subay
1159	16	Birinci Subay
1163	16	Birinci Subay
1144	68	Kabin Amiri
1150	68	Kabin Amiri
1159	68	Kabin Amiri
1163	68	Kabin Amiri
1144	113	Kabin Memuru
1150	113	Kabin Memuru
1159	113	Kabin Memuru
1163	113	Kabin Memuru
1144	114	Kabin Memuru
1150	114	Kabin Memuru
1159	114	Kabin Memuru
1163	114	Kabin Memuru
1144	115	Kabin Memuru
1150	115	Kabin Memuru
1159	115	Kabin Memuru
1163	115	Kabin Memuru
1144	116	Kabin Memuru
1150	116	Kabin Memuru
1159	116	Kabin Memuru
1163	116	Kabin Memuru
1174	28	Kaptan
1180	28	Kaptan
1190	28	Kaptan
1193	28	Kaptan
1174	27	Birinci Subay
1180	27	Birinci Subay
1190	27	Birinci Subay
1193	27	Birinci Subay
1174	69	Kabin Amiri
1180	69	Kabin Amiri
1190	69	Kabin Amiri
1193	69	Kabin Amiri
1174	117	Kabin Memuru
1180	117	Kabin Memuru
1190	117	Kabin Memuru
1193	117	Kabin Memuru
1174	118	Kabin Memuru
1180	118	Kabin Memuru
1190	118	Kabin Memuru
1193	118	Kabin Memuru
1174	119	Kabin Memuru
1180	119	Kabin Memuru
1190	119	Kabin Memuru
1193	119	Kabin Memuru
1174	120	Kabin Memuru
1180	120	Kabin Memuru
1190	120	Kabin Memuru
1193	120	Kabin Memuru
1204	30	Kaptan
1210	30	Kaptan
1220	30	Kaptan
1223	30	Kaptan
1204	29	Birinci Subay
1210	29	Birinci Subay
1220	29	Birinci Subay
1223	29	Birinci Subay
1204	70	Kabin Amiri
1210	70	Kabin Amiri
1220	70	Kabin Amiri
1223	70	Kabin Amiri
1204	121	Kabin Memuru
1210	121	Kabin Memuru
1220	121	Kabin Memuru
1223	121	Kabin Memuru
1204	122	Kabin Memuru
1210	122	Kabin Memuru
1220	122	Kabin Memuru
1223	122	Kabin Memuru
1204	123	Kabin Memuru
1210	123	Kabin Memuru
1220	123	Kabin Memuru
1223	123	Kabin Memuru
1204	124	Kabin Memuru
1210	124	Kabin Memuru
1220	124	Kabin Memuru
1223	124	Kabin Memuru
1234	32	Kaptan
1240	32	Kaptan
1249	32	Kaptan
1253	32	Kaptan
1234	18	Birinci Subay
1240	18	Birinci Subay
1249	18	Birinci Subay
1253	18	Birinci Subay
1234	71	Kabin Amiri
1240	71	Kabin Amiri
1249	71	Kabin Amiri
1253	71	Kabin Amiri
1234	125	Kabin Memuru
1240	125	Kabin Memuru
1249	125	Kabin Memuru
1253	125	Kabin Memuru
1234	126	Kabin Memuru
1240	126	Kabin Memuru
1249	126	Kabin Memuru
1253	126	Kabin Memuru
1234	127	Kabin Memuru
1240	127	Kabin Memuru
1249	127	Kabin Memuru
1253	127	Kabin Memuru
1234	128	Kabin Memuru
1240	128	Kabin Memuru
1249	128	Kabin Memuru
1253	128	Kabin Memuru
1264	34	Kaptan
1270	34	Kaptan
1280	34	Kaptan
1283	34	Kaptan
1264	31	Birinci Subay
1270	31	Birinci Subay
1280	31	Birinci Subay
1283	31	Birinci Subay
1264	72	Kabin Amiri
1270	72	Kabin Amiri
1280	72	Kabin Amiri
1283	72	Kabin Amiri
1264	129	Kabin Memuru
1270	129	Kabin Memuru
1280	129	Kabin Memuru
1283	129	Kabin Memuru
1264	130	Kabin Memuru
1270	130	Kabin Memuru
1280	130	Kabin Memuru
1283	130	Kabin Memuru
1264	131	Kabin Memuru
1270	131	Kabin Memuru
1280	131	Kabin Memuru
1283	131	Kabin Memuru
1264	132	Kabin Memuru
1270	132	Kabin Memuru
1280	132	Kabin Memuru
1283	132	Kabin Memuru
3473	105	Kabin Memuru
3473	106	Kabin Memuru
3476	444	Kaptan
3476	31	Birinci Subay
3476	70	Kabin Amiri
3476	104	Kabin Memuru
3476	105	Kabin Memuru
3476	106	Kabin Memuru
1624	3	Kaptan
1624	35	Birinci Subay
1624	73	Kabin Amiri
1624	110	Kabin Memuru
1624	111	Kabin Memuru
1624	112	Kabin Memuru
1624	117	Kabin Memuru
1630	3	Kaptan
1630	35	Birinci Subay
1630	73	Kabin Amiri
1630	110	Kabin Memuru
1630	111	Kabin Memuru
1630	112	Kabin Memuru
1630	117	Kabin Memuru
1639	3	Kaptan
1639	35	Birinci Subay
1639	73	Kabin Amiri
1639	110	Kabin Memuru
1639	111	Kabin Memuru
1639	112	Kabin Memuru
1639	117	Kabin Memuru
1643	3	Kaptan
1643	35	Birinci Subay
1643	73	Kabin Amiri
1643	110	Kabin Memuru
1643	111	Kabin Memuru
1643	112	Kabin Memuru
1643	117	Kabin Memuru
1625	66	Kaptan
1625	63	Birinci Subay
1625	76	Kabin Amiri
1631	66	Kaptan
1631	63	Birinci Subay
1631	76	Kabin Amiri
1640	66	Kaptan
1640	63	Birinci Subay
1640	76	Kabin Amiri
1644	66	Kaptan
1644	63	Birinci Subay
1644	76	Kabin Amiri
3477	28	Kaptan
3477	454	Birinci Subay
3477	78	Kabin Amiri
3477	118	Kabin Memuru
3477	119	Kabin Memuru
3477	120	Kabin Memuru
3477	121	Kabin Memuru
3478	28	Kaptan
3478	454	Birinci Subay
3478	78	Kabin Amiri
3478	118	Kabin Memuru
3478	119	Kabin Memuru
3478	120	Kabin Memuru
3478	121	Kabin Memuru
3480	56	Kaptan
3480	57	Birinci Subay
3480	74	Kabin Amiri
3480	122	Kabin Memuru
3480	123	Kabin Memuru
3480	124	Kabin Memuru
3481	56	Kaptan
3481	57	Birinci Subay
3481	74	Kabin Amiri
3481	122	Kabin Memuru
3481	123	Kabin Memuru
3481	124	Kabin Memuru
3479	56	Kaptan
3479	57	Birinci Subay
3479	74	Kabin Amiri
3479	122	Kabin Memuru
3479	123	Kabin Memuru
3479	124	Kabin Memuru
3482	56	Kaptan
3482	57	Birinci Subay
3482	74	Kabin Amiri
3482	122	Kabin Memuru
3482	123	Kabin Memuru
3482	124	Kabin Memuru
3483	452	Kaptan
3483	61	Birinci Subay
3483	71	Kabin Amiri
3484	452	Kaptan
3484	61	Birinci Subay
3484	71	Kabin Amiri
1628	445	Kaptan
1628	59	Birinci Subay
1628	80	Kabin Amiri
1628	126	Kabin Memuru
1628	127	Kabin Memuru
1628	128	Kabin Memuru
1635	445	Kaptan
1635	59	Birinci Subay
1635	80	Kabin Amiri
1635	126	Kabin Memuru
1635	127	Kabin Memuru
1635	128	Kabin Memuru
1642	60	Kaptan
1642	55	Birinci Subay
1642	77	Kabin Amiri
1642	113	Kabin Memuru
1642	114	Kabin Memuru
1642	132	Kabin Memuru
1650	60	Kaptan
1650	55	Birinci Subay
1650	77	Kabin Amiri
1650	113	Kabin Memuru
1650	114	Kabin Memuru
1650	132	Kabin Memuru
3470	30	Kaptan
3470	41	Birinci Subay
3470	79	Kabin Amiri
3470	133	Kabin Memuru
3470	134	Kabin Memuru
3470	135	Kabin Memuru
3471	30	Kaptan
3471	41	Birinci Subay
3471	79	Kabin Amiri
3471	133	Kabin Memuru
3471	134	Kabin Memuru
3471	135	Kabin Memuru
1651	32	Kaptan
1651	16	Birinci Subay
1651	81	Kabin Amiri
1651	136	Kabin Memuru
1651	20	Kabin Memuru
1651	22	Kabin Memuru
1656	32	Kaptan
1656	16	Birinci Subay
1656	81	Kabin Amiri
1656	136	Kabin Memuru
1656	20	Kabin Memuru
1656	22	Kabin Memuru
1663	32	Kaptan
1663	16	Birinci Subay
1663	81	Kabin Amiri
1663	136	Kabin Memuru
1663	20	Kabin Memuru
1663	22	Kabin Memuru
1667	32	Kaptan
1667	16	Birinci Subay
1667	81	Kabin Amiri
1667	136	Kabin Memuru
1667	20	Kabin Memuru
1667	22	Kabin Memuru
1675	36	Kaptan
1675	453	Birinci Subay
1675	82	Kabin Amiri
1675	23	Kabin Memuru
1675	24	Kabin Memuru
1675	83	Kabin Memuru
1678	36	Kaptan
1678	453	Birinci Subay
1678	82	Kabin Amiri
1678	23	Kabin Memuru
1678	24	Kabin Memuru
1678	83	Kabin Memuru
1652	44	Kaptan
1652	18	Birinci Subay
1652	464	Kabin Amiri
1652	85	Kabin Memuru
1652	87	Kabin Memuru
1652	88	Kabin Memuru
1657	44	Kaptan
1657	18	Birinci Subay
1657	464	Kabin Amiri
1657	85	Kabin Memuru
1657	87	Kabin Memuru
1657	88	Kabin Memuru
1662	44	Kaptan
1662	18	Birinci Subay
1662	464	Kabin Amiri
1662	85	Kabin Memuru
1662	87	Kabin Memuru
1662	88	Kabin Memuru
1664	44	Kaptan
1664	18	Birinci Subay
1664	464	Kabin Amiri
1664	85	Kabin Memuru
1664	87	Kabin Memuru
1664	88	Kabin Memuru
1671	42	Kaptan
1671	27	Birinci Subay
1671	4	Kabin Amiri
1671	84	Kabin Memuru
1671	89	Kabin Memuru
1671	90	Kabin Memuru
1676	42	Kaptan
1676	27	Birinci Subay
1676	4	Kabin Amiri
1676	84	Kabin Memuru
1676	89	Kabin Memuru
1676	90	Kabin Memuru
1653	48	Kaptan
1653	47	Birinci Subay
1653	19	Kabin Amiri
1653	91	Kabin Memuru
1653	96	Kabin Memuru
1653	102	Kabin Memuru
1659	48	Kaptan
1659	47	Birinci Subay
1659	19	Kabin Amiri
1659	91	Kabin Memuru
1659	96	Kabin Memuru
1659	102	Kabin Memuru
1665	48	Kaptan
1665	47	Birinci Subay
1665	19	Kabin Amiri
1665	91	Kabin Memuru
1665	96	Kabin Memuru
1665	102	Kabin Memuru
1668	48	Kaptan
1668	47	Birinci Subay
1668	19	Kabin Amiri
1668	91	Kabin Memuru
1668	96	Kabin Memuru
1668	102	Kabin Memuru
1677	50	Kaptan
1677	45	Birinci Subay
1677	67	Kabin Amiri
1677	94	Kabin Memuru
1677	95	Kabin Memuru
1677	97	Kabin Memuru
1679	50	Kaptan
1679	45	Birinci Subay
1679	67	Kabin Amiri
1679	94	Kabin Memuru
1679	95	Kabin Memuru
1679	97	Kabin Memuru
3490	440	Kaptan
3490	37	Birinci Subay
3490	68	Kabin Amiri
3490	103	Kabin Memuru
3490	107	Kabin Memuru
3490	108	Kabin Memuru
3491	440	Kaptan
3491	37	Birinci Subay
3491	68	Kabin Amiri
3491	103	Kabin Memuru
3491	107	Kabin Memuru
3491	108	Kabin Memuru
3489	441	Kaptan
3489	35	Birinci Subay
3489	69	Kabin Amiri
3489	99	Kabin Memuru
3489	100	Kabin Memuru
3489	104	Kabin Memuru
3492	441	Kaptan
3492	35	Birinci Subay
3492	69	Kabin Amiri
3492	99	Kabin Memuru
3492	100	Kabin Memuru
3492	104	Kabin Memuru
1654	3	Kaptan
1654	43	Birinci Subay
1654	71	Kabin Amiri
1654	109	Kabin Memuru
1654	110	Kabin Memuru
1654	111	Kabin Memuru
1654	112	Kabin Memuru
1660	3	Kaptan
1660	43	Birinci Subay
1660	71	Kabin Amiri
1660	109	Kabin Memuru
1660	110	Kabin Memuru
1660	111	Kabin Memuru
1660	112	Kabin Memuru
1669	3	Kaptan
1669	43	Birinci Subay
1669	71	Kabin Amiri
1669	109	Kabin Memuru
1669	110	Kabin Memuru
1669	111	Kabin Memuru
1669	112	Kabin Memuru
1673	3	Kaptan
1673	43	Birinci Subay
1673	71	Kabin Amiri
1673	109	Kabin Memuru
1673	110	Kabin Memuru
1673	111	Kabin Memuru
1673	112	Kabin Memuru
1655	62	Kaptan
1655	65	Birinci Subay
1655	72	Kabin Amiri
1661	62	Kaptan
1661	65	Birinci Subay
1661	72	Kabin Amiri
1670	62	Kaptan
1670	65	Birinci Subay
1670	72	Kabin Amiri
1674	62	Kaptan
1674	65	Birinci Subay
1674	72	Kabin Amiri
3493	14	Kaptan
3493	454	Birinci Subay
3493	73	Kabin Amiri
3493	115	Kabin Memuru
3493	116	Kabin Memuru
3493	117	Kabin Memuru
3493	118	Kabin Memuru
3494	14	Kaptan
3494	454	Birinci Subay
3494	73	Kabin Amiri
3494	115	Kabin Memuru
3494	116	Kabin Memuru
3494	117	Kabin Memuru
3494	118	Kabin Memuru
3496	56	Kaptan
3496	49	Birinci Subay
3496	75	Kabin Amiri
3496	119	Kabin Memuru
3496	125	Kabin Memuru
3496	126	Kabin Memuru
3497	56	Kaptan
3497	49	Birinci Subay
3497	75	Kabin Amiri
3497	119	Kabin Memuru
3497	125	Kabin Memuru
3497	126	Kabin Memuru
3495	56	Kaptan
3495	49	Birinci Subay
3495	75	Kabin Amiri
3495	119	Kabin Memuru
3495	125	Kabin Memuru
3495	126	Kabin Memuru
3498	56	Kaptan
3498	49	Birinci Subay
3498	75	Kabin Amiri
3498	119	Kabin Memuru
3498	125	Kabin Memuru
3498	126	Kabin Memuru
1658	58	Kaptan
1658	51	Birinci Subay
1658	76	Kabin Amiri
1658	127	Kabin Memuru
1658	128	Kabin Memuru
1658	129	Kabin Memuru
1666	58	Kaptan
1666	51	Birinci Subay
1666	76	Kabin Amiri
1666	127	Kabin Memuru
1666	128	Kabin Memuru
1666	129	Kabin Memuru
1672	446	Kaptan
1672	57	Birinci Subay
1672	70	Kabin Amiri
1672	105	Kabin Memuru
1672	106	Kabin Memuru
1672	113	Kabin Memuru
1680	446	Kaptan
1680	57	Birinci Subay
1680	70	Kabin Amiri
1680	105	Kabin Memuru
1680	106	Kabin Memuru
1680	113	Kabin Memuru
3499	64	Kaptan
3499	63	Birinci Subay
3499	465	Kabin Amiri
3500	64	Kaptan
3500	63	Birinci Subay
3500	465	Kabin Amiri
3485	28	Kaptan
3485	455	Birinci Subay
3485	466	Kabin Amiri
3485	130	Kabin Memuru
3485	131	Kabin Memuru
3485	159	Kabin Memuru
3488	28	Kaptan
3488	455	Birinci Subay
3488	466	Kabin Amiri
3488	130	Kabin Memuru
3488	131	Kabin Memuru
3488	159	Kabin Memuru
3486	34	Kaptan
3486	41	Birinci Subay
3486	77	Kabin Amiri
3486	114	Kabin Memuru
3486	132	Kabin Memuru
3486	133	Kabin Memuru
3487	34	Kaptan
3487	41	Birinci Subay
3487	77	Kabin Amiri
3487	114	Kabin Memuru
3487	132	Kabin Memuru
3487	133	Kabin Memuru
1681	32	Kaptan
1681	16	Birinci Subay
1681	81	Kabin Amiri
1681	488	Kabin Memuru
1681	85	Kabin Memuru
1681	87	Kabin Memuru
1686	32	Kaptan
1686	16	Birinci Subay
1686	81	Kabin Amiri
1686	488	Kabin Memuru
1686	85	Kabin Memuru
1686	87	Kabin Memuru
1693	32	Kaptan
1693	16	Birinci Subay
1693	81	Kabin Amiri
1693	488	Kabin Memuru
1693	85	Kabin Memuru
1693	87	Kabin Memuru
1697	32	Kaptan
1697	16	Birinci Subay
1697	81	Kabin Amiri
1697	488	Kabin Memuru
1697	85	Kabin Memuru
1697	87	Kabin Memuru
1705	36	Kaptan
1705	18	Birinci Subay
1705	82	Kabin Amiri
1705	24	Kabin Memuru
1705	83	Kabin Memuru
1705	84	Kabin Memuru
1708	36	Kaptan
1708	18	Birinci Subay
1708	82	Kabin Amiri
1708	24	Kabin Memuru
1708	83	Kabin Memuru
1708	84	Kabin Memuru
1682	38	Kaptan
1682	29	Birinci Subay
1682	467	Kabin Amiri
1682	88	Kabin Memuru
1682	91	Kabin Memuru
1682	92	Kabin Memuru
1687	38	Kaptan
1687	29	Birinci Subay
1687	467	Kabin Amiri
1687	88	Kabin Memuru
1687	91	Kabin Memuru
1687	92	Kabin Memuru
1692	38	Kaptan
1692	29	Birinci Subay
1692	467	Kabin Amiri
1692	88	Kabin Memuru
1692	91	Kabin Memuru
1692	92	Kabin Memuru
1694	38	Kaptan
1694	29	Birinci Subay
1694	467	Kabin Amiri
1694	88	Kabin Memuru
1694	91	Kabin Memuru
1694	92	Kabin Memuru
1702	40	Kaptan
1702	27	Birinci Subay
1702	479	Kabin Amiri
1702	89	Kabin Memuru
1702	90	Kabin Memuru
1702	93	Kabin Memuru
1706	40	Kaptan
1706	27	Birinci Subay
1706	479	Kabin Amiri
1706	89	Kabin Memuru
1706	90	Kabin Memuru
1706	93	Kabin Memuru
1683	52	Kaptan
1683	47	Birinci Subay
1683	19	Kabin Amiri
1683	98	Kabin Memuru
1683	101	Kabin Memuru
1683	102	Kabin Memuru
1689	52	Kaptan
1689	47	Birinci Subay
1689	19	Kabin Amiri
1689	98	Kabin Memuru
1689	101	Kabin Memuru
1689	102	Kabin Memuru
1695	52	Kaptan
1695	47	Birinci Subay
1695	19	Kabin Amiri
1695	98	Kabin Memuru
1695	101	Kabin Memuru
1695	102	Kabin Memuru
1698	52	Kaptan
1698	47	Birinci Subay
1698	19	Kabin Amiri
1698	98	Kabin Memuru
1698	101	Kabin Memuru
1698	102	Kabin Memuru
1707	54	Kaptan
1707	45	Birinci Subay
1707	67	Kabin Amiri
1707	94	Kabin Memuru
1707	95	Kabin Memuru
1707	97	Kabin Memuru
1709	54	Kaptan
1709	45	Birinci Subay
1709	67	Kabin Amiri
1709	94	Kabin Memuru
1709	95	Kabin Memuru
1709	97	Kabin Memuru
3506	44	Kaptan
3506	455	Birinci Subay
3506	68	Kabin Amiri
3506	103	Kabin Memuru
3506	119	Kabin Memuru
3506	120	Kabin Memuru
3507	44	Kaptan
3507	455	Birinci Subay
3507	68	Kabin Amiri
3507	103	Kabin Memuru
3507	119	Kabin Memuru
3507	120	Kabin Memuru
3505	14	Kaptan
3505	35	Birinci Subay
3505	69	Kabin Amiri
3505	99	Kabin Memuru
3505	100	Kabin Memuru
3505	111	Kabin Memuru
3508	14	Kaptan
3508	35	Birinci Subay
3508	69	Kabin Amiri
3508	99	Kabin Memuru
3508	100	Kabin Memuru
3508	111	Kabin Memuru
1684	440	Kaptan
1684	43	Birinci Subay
1684	71	Kabin Amiri
1684	112	Kabin Memuru
1684	115	Kabin Memuru
1684	116	Kabin Memuru
1684	117	Kabin Memuru
1690	440	Kaptan
1690	43	Birinci Subay
1690	71	Kabin Amiri
1690	112	Kabin Memuru
1690	115	Kabin Memuru
1690	116	Kabin Memuru
1690	117	Kabin Memuru
1699	440	Kaptan
1699	43	Birinci Subay
1699	71	Kabin Amiri
1699	112	Kabin Memuru
1699	115	Kabin Memuru
1699	116	Kabin Memuru
1699	117	Kabin Memuru
1703	440	Kaptan
1703	43	Birinci Subay
1703	71	Kabin Amiri
1703	112	Kabin Memuru
1703	115	Kabin Memuru
1703	116	Kabin Memuru
1703	117	Kabin Memuru
1685	66	Kaptan
1685	61	Birinci Subay
1685	79	Kabin Amiri
1691	66	Kaptan
1691	61	Birinci Subay
1691	79	Kabin Amiri
1700	66	Kaptan
1700	61	Birinci Subay
1700	79	Kabin Amiri
1704	66	Kaptan
1704	61	Birinci Subay
1704	79	Kabin Amiri
3509	442	Kaptan
3509	456	Birinci Subay
3509	464	Kabin Amiri
3509	118	Kabin Memuru
3509	121	Kabin Memuru
3509	122	Kabin Memuru
3509	123	Kabin Memuru
3510	442	Kaptan
3510	456	Birinci Subay
3510	464	Kabin Amiri
3510	118	Kabin Memuru
3510	121	Kabin Memuru
3510	122	Kabin Memuru
3510	123	Kabin Memuru
3512	58	Kaptan
3512	51	Birinci Subay
3512	465	Kabin Amiri
3512	124	Kabin Memuru
3512	125	Kabin Memuru
3512	129	Kabin Memuru
3513	58	Kaptan
3513	51	Birinci Subay
3513	465	Kabin Amiri
3513	124	Kabin Memuru
3513	125	Kabin Memuru
3513	129	Kabin Memuru
3511	58	Kaptan
3511	51	Birinci Subay
3511	465	Kabin Amiri
3511	124	Kabin Memuru
3511	125	Kabin Memuru
3511	129	Kabin Memuru
3514	58	Kaptan
3514	51	Birinci Subay
3514	465	Kabin Amiri
3514	124	Kabin Memuru
3514	125	Kabin Memuru
3514	129	Kabin Memuru
1688	60	Kaptan
1688	53	Birinci Subay
1688	72	Kabin Amiri
1688	130	Kabin Memuru
1688	131	Kabin Memuru
1688	134	Kabin Memuru
1696	60	Kaptan
1696	53	Birinci Subay
1696	72	Kabin Amiri
1696	130	Kabin Memuru
1696	131	Kabin Memuru
1696	134	Kabin Memuru
1701	447	Kaptan
1701	59	Birinci Subay
1701	70	Kabin Amiri
1701	113	Kabin Memuru
1701	114	Kabin Memuru
1701	132	Kabin Memuru
1710	447	Kaptan
1710	59	Birinci Subay
1710	70	Kabin Amiri
1710	113	Kabin Memuru
1710	114	Kabin Memuru
1710	132	Kabin Memuru
3501	443	Kaptan
3501	457	Birinci Subay
3501	466	Kabin Amiri
3501	135	Kabin Memuru
3501	136	Kabin Memuru
3501	480	Kabin Memuru
3504	443	Kaptan
3504	457	Birinci Subay
3504	466	Kabin Amiri
3504	135	Kabin Memuru
3504	136	Kabin Memuru
3504	480	Kabin Memuru
3502	30	Kaptan
3502	41	Birinci Subay
3502	468	Kabin Amiri
3502	481	Kabin Memuru
3502	482	Kabin Memuru
3502	483	Kabin Memuru
3503	30	Kaptan
3503	41	Birinci Subay
3503	468	Kabin Amiri
935	62	Kaptan
941	62	Kaptan
949	62	Kaptan
954	62	Kaptan
935	61	Birinci Subay
941	61	Birinci Subay
949	61	Birinci Subay
954	61	Birinci Subay
935	78	Kabin Amiri
941	78	Kabin Amiri
949	78	Kabin Amiri
954	78	Kabin Amiri
965	64	Kaptan
971	64	Kaptan
980	64	Kaptan
984	64	Kaptan
965	63	Birinci Subay
971	63	Birinci Subay
980	63	Birinci Subay
984	63	Birinci Subay
965	79	Kabin Amiri
971	79	Kabin Amiri
980	79	Kabin Amiri
984	79	Kabin Amiri
995	66	Kaptan
1001	66	Kaptan
1009	66	Kaptan
1014	66	Kaptan
995	65	Birinci Subay
1001	65	Birinci Subay
1009	65	Birinci Subay
1014	65	Birinci Subay
995	80	Kabin Amiri
1001	80	Kabin Amiri
1009	80	Kabin Amiri
1014	80	Kabin Amiri
1025	64	Kaptan
1031	64	Kaptan
1039	64	Kaptan
1044	64	Kaptan
1025	61	Birinci Subay
1031	61	Birinci Subay
1039	61	Birinci Subay
1044	61	Birinci Subay
1025	81	Kabin Amiri
1031	81	Kabin Amiri
1039	81	Kabin Amiri
1044	81	Kabin Amiri
1055	66	Kaptan
1061	66	Kaptan
1070	66	Kaptan
1074	66	Kaptan
1055	63	Birinci Subay
1061	63	Birinci Subay
1070	63	Birinci Subay
1074	63	Birinci Subay
1055	82	Kabin Amiri
1061	82	Kabin Amiri
1070	82	Kabin Amiri
1074	82	Kabin Amiri
1085	64	Kaptan
1091	64	Kaptan
1100	64	Kaptan
1104	64	Kaptan
1085	65	Birinci Subay
1091	65	Birinci Subay
1100	65	Birinci Subay
1104	65	Birinci Subay
1085	4	Kabin Amiri
1091	4	Kabin Amiri
1100	4	Kabin Amiri
1104	4	Kabin Amiri
1115	62	Kaptan
1121	62	Kaptan
1129	62	Kaptan
1134	62	Kaptan
1115	61	Birinci Subay
1121	61	Birinci Subay
1129	61	Birinci Subay
1134	61	Birinci Subay
1115	19	Kabin Amiri
1121	19	Kabin Amiri
1129	19	Kabin Amiri
1134	19	Kabin Amiri
1145	62	Kaptan
1151	62	Kaptan
1160	62	Kaptan
1164	62	Kaptan
1145	63	Birinci Subay
1151	63	Birinci Subay
1160	63	Birinci Subay
1164	63	Birinci Subay
1145	67	Kabin Amiri
1151	67	Kabin Amiri
1160	67	Kabin Amiri
1164	67	Kabin Amiri
1175	66	Kaptan
1181	66	Kaptan
1189	66	Kaptan
1194	66	Kaptan
1175	65	Birinci Subay
1181	65	Birinci Subay
1189	65	Birinci Subay
1194	65	Birinci Subay
1175	68	Kabin Amiri
1181	68	Kabin Amiri
1189	68	Kabin Amiri
1194	68	Kabin Amiri
1205	62	Kaptan
1211	62	Kaptan
1219	62	Kaptan
1224	62	Kaptan
1205	61	Birinci Subay
1211	61	Birinci Subay
1219	61	Birinci Subay
1224	61	Birinci Subay
1205	69	Kabin Amiri
1211	69	Kabin Amiri
1219	69	Kabin Amiri
1224	69	Kabin Amiri
1235	64	Kaptan
1241	64	Kaptan
1250	64	Kaptan
1254	64	Kaptan
1235	63	Birinci Subay
1241	63	Birinci Subay
1250	63	Birinci Subay
1254	63	Birinci Subay
1235	70	Kabin Amiri
1241	70	Kabin Amiri
1250	70	Kabin Amiri
1254	70	Kabin Amiri
1265	66	Kaptan
1271	66	Kaptan
1279	66	Kaptan
1284	66	Kaptan
1265	65	Birinci Subay
1271	65	Birinci Subay
1279	65	Birinci Subay
1284	65	Birinci Subay
1265	73	Kabin Amiri
1271	73	Kabin Amiri
1279	73	Kabin Amiri
1284	73	Kabin Amiri
3503	481	Kabin Memuru
3503	482	Kabin Memuru
3503	483	Kabin Memuru
3515	62	Kaptan
3515	65	Birinci Subay
3515	469	Kabin Amiri
3516	62	Kaptan
3516	65	Birinci Subay
3516	469	Kabin Amiri
1711	38	Kaptan
1711	29	Birinci Subay
1711	81	Kabin Amiri
1711	484	Kabin Memuru
1711	485	Kabin Memuru
1711	486	Kabin Memuru
1716	38	Kaptan
1716	29	Birinci Subay
1716	81	Kabin Amiri
1716	484	Kabin Memuru
1716	485	Kabin Memuru
1716	486	Kabin Memuru
1723	38	Kaptan
1723	29	Birinci Subay
1723	81	Kabin Amiri
1723	484	Kabin Memuru
1723	485	Kabin Memuru
1723	486	Kabin Memuru
1727	38	Kaptan
1727	29	Birinci Subay
1727	81	Kabin Amiri
1727	484	Kabin Memuru
1727	485	Kabin Memuru
1727	486	Kabin Memuru
1735	28	Kaptan
1735	18	Birinci Subay
1735	470	Kabin Amiri
1735	487	Kabin Memuru
1735	488	Kabin Memuru
1735	489	Kabin Memuru
1738	28	Kaptan
1738	18	Birinci Subay
1738	470	Kabin Amiri
1738	487	Kabin Memuru
1738	488	Kabin Memuru
1738	489	Kabin Memuru
1712	444	Kaptan
1712	453	Birinci Subay
1712	471	Kabin Amiri
1712	490	Kabin Memuru
1712	491	Kabin Memuru
1712	492	Kabin Memuru
1717	444	Kaptan
1717	453	Birinci Subay
1717	471	Kabin Amiri
1717	490	Kabin Memuru
1717	491	Kabin Memuru
1717	492	Kabin Memuru
1722	444	Kaptan
1722	453	Birinci Subay
1722	471	Kabin Amiri
1722	490	Kabin Memuru
1722	491	Kabin Memuru
1722	492	Kabin Memuru
1724	444	Kaptan
1724	453	Birinci Subay
1724	471	Kabin Amiri
1724	490	Kabin Memuru
1724	491	Kabin Memuru
1724	492	Kabin Memuru
1732	36	Kaptan
1732	35	Birinci Subay
1732	472	Kabin Amiri
1732	493	Kabin Memuru
1732	494	Kabin Memuru
1732	495	Kabin Memuru
1736	36	Kaptan
1736	35	Birinci Subay
1736	472	Kabin Amiri
1736	493	Kabin Memuru
1736	494	Kabin Memuru
1736	495	Kabin Memuru
1713	448	Kaptan
1713	458	Birinci Subay
1713	473	Kabin Amiri
1713	496	Kabin Memuru
1713	497	Kabin Memuru
1713	498	Kabin Memuru
1719	448	Kaptan
1719	458	Birinci Subay
1719	473	Kabin Amiri
1719	496	Kabin Memuru
1719	497	Kabin Memuru
1719	498	Kabin Memuru
1725	448	Kaptan
1725	458	Birinci Subay
1725	473	Kabin Amiri
1725	496	Kabin Memuru
1725	497	Kabin Memuru
1725	498	Kabin Memuru
1728	448	Kaptan
1728	458	Birinci Subay
1728	473	Kabin Amiri
1728	496	Kabin Memuru
1728	497	Kabin Memuru
1728	498	Kabin Memuru
1737	46	Kaptan
1737	459	Birinci Subay
1737	474	Kabin Amiri
1737	499	Kabin Memuru
1737	500	Kabin Memuru
1737	501	Kabin Memuru
1739	46	Kaptan
1739	459	Birinci Subay
1739	474	Kabin Amiri
1739	499	Kabin Memuru
1739	500	Kabin Memuru
1739	501	Kabin Memuru
3522	34	Kaptan
3522	457	Birinci Subay
3522	475	Kabin Amiri
3522	502	Kabin Memuru
3522	503	Kabin Memuru
3522	504	Kabin Memuru
3523	34	Kaptan
3523	457	Birinci Subay
3523	475	Kabin Amiri
3523	502	Kabin Memuru
3523	503	Kabin Memuru
3523	504	Kabin Memuru
3521	40	Kaptan
3521	456	Birinci Subay
3521	476	Kabin Amiri
3521	505	Kabin Memuru
3521	506	Kabin Memuru
3521	507	Kabin Memuru
3524	40	Kaptan
3524	456	Birinci Subay
3524	476	Kabin Amiri
3524	505	Kabin Memuru
3524	506	Kabin Memuru
3524	507	Kabin Memuru
1714	42	Kaptan
1714	455	Birinci Subay
1714	477	Kabin Amiri
1714	508	Kabin Memuru
1714	509	Kabin Memuru
1714	20	Kabin Memuru
1714	23	Kabin Memuru
1720	42	Kaptan
1720	455	Birinci Subay
1720	477	Kabin Amiri
1720	508	Kabin Memuru
1720	509	Kabin Memuru
1720	20	Kabin Memuru
1720	23	Kabin Memuru
1730	42	Kaptan
1730	455	Birinci Subay
1730	477	Kabin Amiri
1730	508	Kabin Memuru
1730	509	Kabin Memuru
1730	20	Kabin Memuru
1730	23	Kabin Memuru
1733	42	Kaptan
1733	455	Birinci Subay
1733	477	Kabin Amiri
1733	508	Kabin Memuru
1733	509	Kabin Memuru
1733	20	Kabin Memuru
1733	23	Kabin Memuru
1715	449	Kaptan
1715	463	Birinci Subay
1715	478	Kabin Amiri
1721	449	Kaptan
1721	463	Birinci Subay
1721	478	Kabin Amiri
1729	449	Kaptan
1729	463	Birinci Subay
1729	478	Kabin Amiri
1734	449	Kaptan
1734	463	Birinci Subay
1734	478	Kabin Amiri
3525	44	Kaptan
3525	454	Birinci Subay
3525	72	Kabin Amiri
3525	98	Kabin Memuru
3525	104	Kabin Memuru
3525	105	Kabin Memuru
3525	106	Kabin Memuru
3526	44	Kaptan
3526	454	Birinci Subay
3526	72	Kabin Amiri
3526	98	Kabin Memuru
3526	104	Kabin Memuru
3526	105	Kabin Memuru
3526	106	Kabin Memuru
3528	445	Kaptan
3528	460	Birinci Subay
3528	76	Kabin Amiri
3528	108	Kabin Memuru
3528	120	Kabin Memuru
3528	121	Kabin Memuru
3529	445	Kaptan
3529	460	Birinci Subay
3529	76	Kabin Amiri
3529	108	Kabin Memuru
3529	120	Kabin Memuru
3529	121	Kabin Memuru
3527	445	Kaptan
3527	460	Birinci Subay
3527	76	Kabin Amiri
3527	108	Kabin Memuru
3527	120	Kabin Memuru
3527	121	Kabin Memuru
3530	445	Kaptan
3530	460	Birinci Subay
3530	76	Kabin Amiri
3530	108	Kabin Memuru
3530	120	Kabin Memuru
3530	121	Kabin Memuru
3531	450	Kaptan
3531	65	Birinci Subay
3531	77	Kabin Amiri
3532	450	Kaptan
3532	65	Birinci Subay
3532	77	Kabin Amiri
1718	446	Kaptan
1718	461	Birinci Subay
1718	79	Kabin Amiri
1718	122	Kabin Memuru
1718	123	Kabin Memuru
1718	126	Kabin Memuru
1726	446	Kaptan
1726	461	Birinci Subay
1726	79	Kabin Amiri
1726	122	Kabin Memuru
1726	123	Kabin Memuru
1726	126	Kabin Memuru
1731	447	Kaptan
1731	45	Birinci Subay
1731	479	Kabin Amiri
1731	127	Kabin Memuru
1731	128	Kabin Memuru
1731	129	Kabin Memuru
1740	447	Kaptan
1740	45	Birinci Subay
1740	479	Kabin Amiri
1740	127	Kabin Memuru
1740	128	Kabin Memuru
1740	129	Kabin Memuru
3517	441	Kaptan
3517	16	Birinci Subay
3517	467	Kabin Amiri
3517	159	Kabin Memuru
3517	480	Kabin Memuru
3517	85	Kabin Memuru
3520	441	Kaptan
3520	16	Birinci Subay
3520	467	Kabin Amiri
3520	159	Kabin Memuru
3520	480	Kabin Memuru
3520	85	Kabin Memuru
3518	14	Kaptan
3518	41	Birinci Subay
3518	82	Kabin Amiri
3518	481	Kabin Memuru
3518	482	Kabin Memuru
3518	483	Kabin Memuru
3519	14	Kaptan
3519	41	Birinci Subay
931	38	Kaptan
936	38	Kaptan
943	38	Kaptan
947	38	Kaptan
931	35	Birinci Subay
936	35	Birinci Subay
943	35	Birinci Subay
947	35	Birinci Subay
931	77	Kabin Amiri
936	77	Kabin Amiri
943	77	Kabin Amiri
947	77	Kabin Amiri
931	107	Kabin Memuru
936	107	Kabin Memuru
943	107	Kabin Memuru
947	107	Kabin Memuru
931	108	Kabin Memuru
936	108	Kabin Memuru
943	108	Kabin Memuru
947	108	Kabin Memuru
931	109	Kabin Memuru
936	109	Kabin Memuru
943	109	Kabin Memuru
947	109	Kabin Memuru
955	40	Kaptan
958	40	Kaptan
955	37	Birinci Subay
958	37	Birinci Subay
955	80	Kabin Amiri
958	80	Kabin Amiri
955	110	Kabin Memuru
958	110	Kabin Memuru
955	117	Kabin Memuru
958	117	Kabin Memuru
955	118	Kabin Memuru
958	118	Kabin Memuru
961	42	Kaptan
966	42	Kaptan
973	42	Kaptan
977	42	Kaptan
961	39	Birinci Subay
966	39	Birinci Subay
973	39	Birinci Subay
977	39	Birinci Subay
961	78	Kabin Amiri
966	78	Kabin Amiri
973	78	Kabin Amiri
977	78	Kabin Amiri
961	111	Kabin Memuru
966	111	Kabin Memuru
973	111	Kabin Memuru
977	111	Kabin Memuru
961	112	Kabin Memuru
966	112	Kabin Memuru
973	112	Kabin Memuru
977	112	Kabin Memuru
961	113	Kabin Memuru
966	113	Kabin Memuru
973	113	Kabin Memuru
977	113	Kabin Memuru
985	44	Kaptan
988	44	Kaptan
985	41	Birinci Subay
988	41	Birinci Subay
985	81	Kabin Amiri
988	81	Kabin Amiri
985	114	Kabin Memuru
988	114	Kabin Memuru
985	115	Kabin Memuru
988	115	Kabin Memuru
985	116	Kabin Memuru
988	116	Kabin Memuru
991	3	Kaptan
996	3	Kaptan
1003	3	Kaptan
1007	3	Kaptan
991	43	Birinci Subay
996	43	Birinci Subay
1003	43	Birinci Subay
1007	43	Birinci Subay
991	79	Kabin Amiri
996	79	Kabin Amiri
1003	79	Kabin Amiri
1007	79	Kabin Amiri
991	119	Kabin Memuru
996	119	Kabin Memuru
1003	119	Kabin Memuru
1007	119	Kabin Memuru
991	120	Kabin Memuru
996	120	Kabin Memuru
1003	120	Kabin Memuru
1007	120	Kabin Memuru
991	121	Kabin Memuru
996	121	Kabin Memuru
1003	121	Kabin Memuru
1007	121	Kabin Memuru
1015	14	Kaptan
1018	14	Kaptan
1015	16	Birinci Subay
1018	16	Birinci Subay
1015	82	Kabin Amiri
1018	82	Kabin Amiri
1015	122	Kabin Memuru
1018	122	Kabin Memuru
1015	129	Kabin Memuru
1018	129	Kabin Memuru
1015	130	Kabin Memuru
1018	130	Kabin Memuru
1021	28	Kaptan
1026	28	Kaptan
1033	28	Kaptan
1037	28	Kaptan
1021	27	Birinci Subay
1026	27	Birinci Subay
1033	27	Birinci Subay
1037	27	Birinci Subay
1021	4	Kabin Amiri
1026	4	Kabin Amiri
1033	4	Kabin Amiri
1037	4	Kabin Amiri
1021	123	Kabin Memuru
1026	123	Kabin Memuru
1033	123	Kabin Memuru
1037	123	Kabin Memuru
1021	124	Kabin Memuru
1026	124	Kabin Memuru
1033	124	Kabin Memuru
1037	124	Kabin Memuru
1021	125	Kabin Memuru
1026	125	Kabin Memuru
1033	125	Kabin Memuru
1037	125	Kabin Memuru
1045	30	Kaptan
1048	30	Kaptan
1045	29	Birinci Subay
1048	29	Birinci Subay
1045	19	Kabin Amiri
1048	19	Kabin Amiri
1045	126	Kabin Memuru
1048	126	Kabin Memuru
1045	127	Kabin Memuru
1048	127	Kabin Memuru
1045	128	Kabin Memuru
1048	128	Kabin Memuru
1051	32	Kaptan
1056	32	Kaptan
1063	32	Kaptan
1067	32	Kaptan
1051	31	Birinci Subay
1056	31	Birinci Subay
1063	31	Birinci Subay
1067	31	Birinci Subay
1051	67	Kabin Amiri
1056	67	Kabin Amiri
1063	67	Kabin Amiri
1067	67	Kabin Amiri
1051	131	Kabin Memuru
1056	131	Kabin Memuru
1063	131	Kabin Memuru
1067	131	Kabin Memuru
1051	132	Kabin Memuru
1056	132	Kabin Memuru
1063	132	Kabin Memuru
1067	132	Kabin Memuru
1051	133	Kabin Memuru
1056	133	Kabin Memuru
1063	133	Kabin Memuru
1067	133	Kabin Memuru
1075	34	Kaptan
1078	34	Kaptan
1075	33	Birinci Subay
1078	33	Birinci Subay
1075	68	Kabin Amiri
1078	68	Kabin Amiri
1075	134	Kabin Memuru
1078	134	Kabin Memuru
1075	83	Kabin Memuru
1078	83	Kabin Memuru
1075	84	Kabin Memuru
1078	84	Kabin Memuru
1081	36	Kaptan
1086	36	Kaptan
1093	36	Kaptan
1097	36	Kaptan
1081	35	Birinci Subay
1086	35	Birinci Subay
1093	35	Birinci Subay
1097	35	Birinci Subay
1081	69	Kabin Amiri
1086	69	Kabin Amiri
1093	69	Kabin Amiri
1097	69	Kabin Amiri
1081	135	Kabin Memuru
1086	135	Kabin Memuru
1093	135	Kabin Memuru
1097	135	Kabin Memuru
1081	136	Kabin Memuru
1086	136	Kabin Memuru
1093	136	Kabin Memuru
1097	136	Kabin Memuru
1081	20	Kabin Memuru
1086	20	Kabin Memuru
1093	20	Kabin Memuru
1097	20	Kabin Memuru
1105	38	Kaptan
1108	38	Kaptan
1105	37	Birinci Subay
1108	37	Birinci Subay
1105	70	Kabin Amiri
1108	70	Kabin Amiri
1105	21	Kabin Memuru
1108	21	Kabin Memuru
1105	22	Kabin Memuru
1108	22	Kabin Memuru
1105	23	Kabin Memuru
1108	23	Kabin Memuru
1111	40	Kaptan
1116	40	Kaptan
1123	40	Kaptan
1127	40	Kaptan
1111	39	Birinci Subay
1116	39	Birinci Subay
1123	39	Birinci Subay
1127	39	Birinci Subay
1111	72	Kabin Amiri
1116	72	Kabin Amiri
1123	72	Kabin Amiri
1127	72	Kabin Amiri
1111	85	Kabin Memuru
1116	85	Kabin Memuru
1123	85	Kabin Memuru
1127	85	Kabin Memuru
1111	86	Kabin Memuru
1116	86	Kabin Memuru
1123	86	Kabin Memuru
1127	86	Kabin Memuru
1111	87	Kabin Memuru
1116	87	Kabin Memuru
1123	87	Kabin Memuru
1127	87	Kabin Memuru
1135	42	Kaptan
1138	42	Kaptan
1135	41	Birinci Subay
1138	41	Birinci Subay
1135	73	Kabin Amiri
1138	73	Kabin Amiri
1135	88	Kabin Memuru
1138	88	Kabin Memuru
1135	95	Kabin Memuru
1138	95	Kabin Memuru
1135	96	Kabin Memuru
1138	96	Kabin Memuru
1141	44	Kaptan
1146	44	Kaptan
1153	44	Kaptan
1157	44	Kaptan
1141	43	Birinci Subay
1146	43	Birinci Subay
1153	43	Birinci Subay
1157	43	Birinci Subay
1141	74	Kabin Amiri
1146	74	Kabin Amiri
1153	74	Kabin Amiri
1157	74	Kabin Amiri
1141	89	Kabin Memuru
1146	89	Kabin Memuru
1153	89	Kabin Memuru
1157	89	Kabin Memuru
1141	90	Kabin Memuru
1146	90	Kabin Memuru
1153	90	Kabin Memuru
1157	90	Kabin Memuru
1141	91	Kabin Memuru
1146	91	Kabin Memuru
1153	91	Kabin Memuru
1157	91	Kabin Memuru
1165	3	Kaptan
1168	3	Kaptan
1165	27	Birinci Subay
1168	27	Birinci Subay
1165	75	Kabin Amiri
1168	75	Kabin Amiri
1165	92	Kabin Memuru
1168	92	Kabin Memuru
1165	93	Kabin Memuru
1168	93	Kabin Memuru
1165	94	Kabin Memuru
1168	94	Kabin Memuru
1171	14	Kaptan
1176	14	Kaptan
1183	14	Kaptan
1187	14	Kaptan
1171	16	Birinci Subay
1176	16	Birinci Subay
1183	16	Birinci Subay
1187	16	Birinci Subay
1171	76	Kabin Amiri
1176	76	Kabin Amiri
1183	76	Kabin Amiri
1187	76	Kabin Amiri
1171	24	Kabin Memuru
1176	24	Kabin Memuru
1183	24	Kabin Memuru
1187	24	Kabin Memuru
1171	97	Kabin Memuru
1176	97	Kabin Memuru
1183	97	Kabin Memuru
1187	97	Kabin Memuru
1171	98	Kabin Memuru
1176	98	Kabin Memuru
1183	98	Kabin Memuru
1187	98	Kabin Memuru
1195	30	Kaptan
1198	30	Kaptan
1195	29	Birinci Subay
1198	29	Birinci Subay
1195	77	Kabin Amiri
1198	77	Kabin Amiri
1195	99	Kabin Memuru
1198	99	Kabin Memuru
1195	106	Kabin Memuru
1198	106	Kabin Memuru
1195	107	Kabin Memuru
1198	107	Kabin Memuru
1201	28	Kaptan
1206	28	Kaptan
1213	28	Kaptan
1217	28	Kaptan
1201	31	Birinci Subay
1206	31	Birinci Subay
1213	31	Birinci Subay
1217	31	Birinci Subay
1201	78	Kabin Amiri
1206	78	Kabin Amiri
1213	78	Kabin Amiri
1217	78	Kabin Amiri
1201	100	Kabin Memuru
1206	100	Kabin Memuru
1213	100	Kabin Memuru
1217	100	Kabin Memuru
1201	101	Kabin Memuru
1206	101	Kabin Memuru
1213	101	Kabin Memuru
1217	101	Kabin Memuru
1201	102	Kabin Memuru
1206	102	Kabin Memuru
1213	102	Kabin Memuru
1217	102	Kabin Memuru
1225	32	Kaptan
1228	32	Kaptan
1225	33	Birinci Subay
1228	33	Birinci Subay
1225	79	Kabin Amiri
1228	79	Kabin Amiri
1225	103	Kabin Memuru
1228	103	Kabin Memuru
1225	104	Kabin Memuru
1228	104	Kabin Memuru
1225	105	Kabin Memuru
1228	105	Kabin Memuru
1231	34	Kaptan
1236	34	Kaptan
1243	34	Kaptan
1247	34	Kaptan
1231	35	Birinci Subay
1236	35	Birinci Subay
1243	35	Birinci Subay
1247	35	Birinci Subay
1231	81	Kabin Amiri
1236	81	Kabin Amiri
1243	81	Kabin Amiri
1247	81	Kabin Amiri
1231	108	Kabin Memuru
1236	108	Kabin Memuru
1243	108	Kabin Memuru
1247	108	Kabin Memuru
1231	109	Kabin Memuru
1236	109	Kabin Memuru
1243	109	Kabin Memuru
1247	109	Kabin Memuru
1231	110	Kabin Memuru
1236	110	Kabin Memuru
1243	110	Kabin Memuru
1247	110	Kabin Memuru
1255	36	Kaptan
1258	36	Kaptan
1255	37	Birinci Subay
1258	37	Birinci Subay
1255	82	Kabin Amiri
1258	82	Kabin Amiri
1255	111	Kabin Memuru
1258	111	Kabin Memuru
1255	118	Kabin Memuru
1258	118	Kabin Memuru
1255	119	Kabin Memuru
1258	119	Kabin Memuru
1261	38	Kaptan
1266	38	Kaptan
1273	38	Kaptan
1277	38	Kaptan
1261	39	Birinci Subay
1266	39	Birinci Subay
1273	39	Birinci Subay
1277	39	Birinci Subay
1261	4	Kabin Amiri
1266	4	Kabin Amiri
1273	4	Kabin Amiri
1277	4	Kabin Amiri
1261	112	Kabin Memuru
1266	112	Kabin Memuru
1273	112	Kabin Memuru
1277	112	Kabin Memuru
1261	113	Kabin Memuru
1266	113	Kabin Memuru
1273	113	Kabin Memuru
1277	113	Kabin Memuru
1261	114	Kabin Memuru
1266	114	Kabin Memuru
1273	114	Kabin Memuru
1277	114	Kabin Memuru
1285	40	Kaptan
1288	40	Kaptan
1285	41	Birinci Subay
1288	41	Birinci Subay
1285	19	Kabin Amiri
1288	19	Kabin Amiri
1285	115	Kabin Memuru
1288	115	Kabin Memuru
1285	116	Kabin Memuru
1288	116	Kabin Memuru
1285	117	Kabin Memuru
1288	117	Kabin Memuru
3519	82	Kabin Amiri
3519	481	Kabin Memuru
3519	482	Kabin Memuru
3519	483	Kabin Memuru
1741	442	Kaptan
1741	453	Birinci Subay
1741	468	Kabin Amiri
1741	484	Kabin Memuru
1741	485	Kabin Memuru
1741	486	Kabin Memuru
1746	442	Kaptan
1746	453	Birinci Subay
1746	468	Kabin Amiri
1746	484	Kabin Memuru
1746	485	Kabin Memuru
1746	486	Kabin Memuru
1753	442	Kaptan
1753	453	Birinci Subay
1753	468	Kabin Amiri
1753	484	Kabin Memuru
1753	485	Kabin Memuru
1753	486	Kabin Memuru
1757	442	Kaptan
1757	453	Birinci Subay
1757	468	Kabin Amiri
1757	484	Kabin Memuru
1757	485	Kabin Memuru
1757	486	Kabin Memuru
1765	443	Kaptan
1765	18	Birinci Subay
1765	469	Kabin Amiri
1765	487	Kabin Memuru
1765	489	Kabin Memuru
1765	490	Kabin Memuru
1768	443	Kaptan
1768	18	Birinci Subay
1768	469	Kabin Amiri
1768	487	Kabin Memuru
1768	489	Kabin Memuru
1768	490	Kabin Memuru
1742	444	Kaptan
1742	457	Birinci Subay
1742	471	Kabin Amiri
1742	491	Kabin Memuru
1742	492	Kabin Memuru
1742	496	Kabin Memuru
1747	444	Kaptan
1747	457	Birinci Subay
1747	471	Kabin Amiri
1747	491	Kabin Memuru
1747	492	Kabin Memuru
1747	496	Kabin Memuru
1752	444	Kaptan
1752	457	Birinci Subay
1752	471	Kabin Amiri
1752	491	Kabin Memuru
1752	492	Kabin Memuru
1752	496	Kabin Memuru
1754	444	Kaptan
1754	457	Birinci Subay
1754	471	Kabin Amiri
1754	491	Kabin Memuru
1754	492	Kabin Memuru
1754	496	Kabin Memuru
1761	34	Kaptan
1761	456	Birinci Subay
1761	470	Kabin Amiri
1761	493	Kabin Memuru
1761	494	Kabin Memuru
1761	495	Kabin Memuru
1766	34	Kaptan
1766	456	Birinci Subay
1766	470	Kabin Amiri
1766	493	Kabin Memuru
1766	494	Kabin Memuru
1766	495	Kabin Memuru
1743	448	Kaptan
1743	458	Birinci Subay
1743	473	Kabin Amiri
1743	497	Kabin Memuru
1743	498	Kabin Memuru
1743	502	Kabin Memuru
1749	448	Kaptan
1749	458	Birinci Subay
1749	473	Kabin Amiri
1749	497	Kabin Memuru
1749	498	Kabin Memuru
1749	502	Kabin Memuru
1756	448	Kaptan
1756	458	Birinci Subay
1756	473	Kabin Amiri
1756	497	Kabin Memuru
1756	498	Kabin Memuru
1756	502	Kabin Memuru
1758	448	Kaptan
1758	458	Birinci Subay
1758	473	Kabin Amiri
1758	497	Kabin Memuru
1758	498	Kabin Memuru
1758	502	Kabin Memuru
1767	48	Kaptan
1767	459	Birinci Subay
1767	472	Kabin Amiri
1767	499	Kabin Memuru
1767	500	Kabin Memuru
1767	501	Kabin Memuru
1769	48	Kaptan
1769	459	Birinci Subay
1769	472	Kabin Amiri
1769	499	Kabin Memuru
1769	500	Kabin Memuru
1769	501	Kabin Memuru
3537	36	Kaptan
3537	41	Birinci Subay
3537	474	Kabin Amiri
3537	503	Kabin Memuru
3537	504	Kabin Memuru
3537	505	Kabin Memuru
3540	36	Kaptan
3540	41	Birinci Subay
3540	474	Kabin Amiri
3540	503	Kabin Memuru
3540	504	Kabin Memuru
3540	505	Kabin Memuru
1744	38	Kaptan
1744	455	Birinci Subay
1744	475	Kabin Amiri
1744	508	Kabin Memuru
1744	509	Kabin Memuru
1744	20	Kabin Memuru
1744	87	Kabin Memuru
1750	38	Kaptan
1750	455	Birinci Subay
1750	475	Kabin Amiri
1750	508	Kabin Memuru
1750	509	Kabin Memuru
1750	20	Kabin Memuru
1750	87	Kabin Memuru
1760	38	Kaptan
1760	455	Birinci Subay
1760	475	Kabin Amiri
1760	508	Kabin Memuru
1760	509	Kabin Memuru
1760	20	Kabin Memuru
1760	87	Kabin Memuru
1763	38	Kaptan
1763	455	Birinci Subay
1763	475	Kabin Amiri
1763	508	Kabin Memuru
1763	509	Kabin Memuru
1763	20	Kabin Memuru
1763	87	Kabin Memuru
1745	451	Kaptan
1745	462	Birinci Subay
1745	477	Kabin Amiri
1751	451	Kaptan
1751	462	Birinci Subay
1751	477	Kabin Amiri
1759	451	Kaptan
1759	462	Birinci Subay
1759	477	Kabin Amiri
1764	451	Kaptan
1764	462	Birinci Subay
1764	477	Kabin Amiri
3544	445	Kaptan
3544	460	Birinci Subay
3544	75	Kabin Amiri
3544	92	Kabin Memuru
3544	96	Kabin Memuru
3544	98	Kabin Memuru
3545	445	Kaptan
3545	460	Birinci Subay
3545	75	Kabin Amiri
3545	92	Kabin Memuru
3545	96	Kabin Memuru
3545	98	Kabin Memuru
3543	445	Kaptan
3543	460	Birinci Subay
3543	75	Kabin Amiri
3543	92	Kabin Memuru
3543	96	Kabin Memuru
3543	98	Kabin Memuru
3546	445	Kaptan
3546	460	Birinci Subay
3546	75	Kabin Amiri
3546	92	Kabin Memuru
3546	96	Kabin Memuru
3546	98	Kabin Memuru
1748	446	Kaptan
1748	461	Birinci Subay
1748	478	Kabin Amiri
1748	101	Kabin Memuru
1748	109	Kabin Memuru
1748	110	Kabin Memuru
1755	446	Kaptan
1755	461	Birinci Subay
1755	478	Kabin Amiri
1755	101	Kabin Memuru
1755	109	Kabin Memuru
1755	110	Kabin Memuru
1762	447	Kaptan
1762	49	Birinci Subay
1762	476	Kabin Amiri
1762	506	Kabin Memuru
1762	507	Kabin Memuru
1762	111	Kabin Memuru
1770	447	Kaptan
1770	49	Birinci Subay
1770	476	Kabin Amiri
1770	506	Kabin Memuru
1770	507	Kabin Memuru
1770	111	Kabin Memuru
3547	452	Kaptan
3547	463	Birinci Subay
3547	80	Kabin Amiri
3548	452	Kaptan
3548	463	Birinci Subay
3548	80	Kabin Amiri
3534	440	Kaptan
3534	454	Birinci Subay
3534	464	Kabin Amiri
3534	88	Kabin Memuru
3534	112	Kabin Memuru
3534	115	Kabin Memuru
3535	440	Kaptan
3535	454	Birinci Subay
3535	464	Kabin Amiri
3535	88	Kabin Memuru
3535	112	Kabin Memuru
3535	115	Kabin Memuru
1771	3	Kaptan
1771	27	Birinci Subay
1771	78	Kabin Amiri
1771	22	Kabin Memuru
1771	159	Kabin Memuru
1771	480	Kabin Memuru
1776	3	Kaptan
1776	27	Birinci Subay
1776	78	Kabin Amiri
1776	22	Kabin Memuru
1776	159	Kabin Memuru
1776	480	Kabin Memuru
1783	3	Kaptan
1783	27	Birinci Subay
1783	78	Kabin Amiri
1783	22	Kabin Memuru
1783	159	Kabin Memuru
1783	480	Kabin Memuru
1787	3	Kaptan
1787	27	Birinci Subay
1787	78	Kabin Amiri
1787	22	Kabin Memuru
1787	159	Kabin Memuru
1787	480	Kabin Memuru
1795	32	Kaptan
1795	31	Birinci Subay
1795	74	Kabin Amiri
1795	481	Kabin Memuru
1795	482	Kabin Memuru
1795	483	Kabin Memuru
1798	32	Kaptan
1798	31	Birinci Subay
1798	74	Kabin Amiri
1798	481	Kabin Memuru
1798	482	Kabin Memuru
1798	483	Kabin Memuru
1772	28	Kaptan
1772	37	Birinci Subay
1772	465	Kabin Amiri
1772	484	Kabin Memuru
1772	488	Kabin Memuru
1772	491	Kabin Memuru
1777	28	Kaptan
1777	37	Birinci Subay
1777	465	Kabin Amiri
1777	484	Kabin Memuru
1777	488	Kabin Memuru
1777	491	Kabin Memuru
1782	28	Kaptan
1782	37	Birinci Subay
1782	465	Kabin Amiri
1782	484	Kabin Memuru
1782	488	Kabin Memuru
1782	491	Kabin Memuru
1784	28	Kaptan
1784	37	Birinci Subay
1784	465	Kabin Amiri
1784	484	Kabin Memuru
1784	488	Kabin Memuru
1784	491	Kabin Memuru
1791	30	Kaptan
1791	18	Birinci Subay
1791	466	Kabin Amiri
1791	489	Kabin Memuru
1791	490	Kabin Memuru
1791	492	Kabin Memuru
1796	30	Kaptan
1796	18	Birinci Subay
1796	466	Kabin Amiri
1796	489	Kabin Memuru
1796	490	Kabin Memuru
1796	492	Kabin Memuru
1773	46	Kaptan
1773	47	Birinci Subay
1773	467	Kabin Amiri
1773	496	Kabin Memuru
1773	497	Kabin Memuru
1773	498	Kabin Memuru
1779	46	Kaptan
1779	47	Birinci Subay
1779	467	Kabin Amiri
1779	496	Kabin Memuru
1779	497	Kabin Memuru
1779	498	Kabin Memuru
1785	46	Kaptan
1785	47	Birinci Subay
1785	467	Kabin Amiri
1785	496	Kabin Memuru
1785	497	Kabin Memuru
1785	498	Kabin Memuru
1788	46	Kaptan
1788	47	Birinci Subay
1788	467	Kabin Amiri
1788	496	Kabin Memuru
1788	497	Kabin Memuru
1788	498	Kabin Memuru
1797	48	Kaptan
1797	49	Birinci Subay
1797	468	Kabin Amiri
1797	493	Kabin Memuru
1797	494	Kabin Memuru
1797	495	Kabin Memuru
1799	48	Kaptan
1799	49	Birinci Subay
1799	468	Kabin Amiri
1799	493	Kabin Memuru
1799	494	Kabin Memuru
1799	495	Kabin Memuru
3554	441	Kaptan
3554	29	Birinci Subay
3554	471	Kabin Amiri
3554	502	Kabin Memuru
3554	24	Kabin Memuru
3554	83	Kabin Memuru
3555	441	Kaptan
3555	29	Birinci Subay
3555	471	Kabin Amiri
3555	502	Kabin Memuru
3555	24	Kabin Memuru
3555	83	Kabin Memuru
3553	442	Kaptan
3553	453	Birinci Subay
3553	469	Kabin Amiri
3553	499	Kabin Memuru
3553	500	Kabin Memuru
3553	501	Kabin Memuru
3556	442	Kaptan
3556	453	Birinci Subay
3556	469	Kabin Amiri
3556	499	Kabin Memuru
3556	500	Kabin Memuru
3556	501	Kabin Memuru
1774	444	Kaptan
1774	457	Birinci Subay
1774	473	Kabin Amiri
1774	508	Kabin Memuru
1774	509	Kabin Memuru
1774	20	Kabin Memuru
1774	84	Kabin Memuru
1780	444	Kaptan
1780	457	Birinci Subay
1780	473	Kabin Amiri
1780	508	Kabin Memuru
1780	509	Kabin Memuru
1780	20	Kabin Memuru
1780	84	Kabin Memuru
1790	444	Kaptan
1790	457	Birinci Subay
1790	473	Kabin Amiri
1790	508	Kabin Memuru
1790	509	Kabin Memuru
1790	20	Kabin Memuru
1790	84	Kabin Memuru
1793	444	Kaptan
1793	457	Birinci Subay
1793	473	Kabin Amiri
1793	508	Kabin Memuru
1793	509	Kabin Memuru
1793	20	Kabin Memuru
1793	84	Kabin Memuru
1775	64	Kaptan
1775	63	Birinci Subay
1775	475	Kabin Amiri
1781	64	Kaptan
1781	63	Birinci Subay
1781	475	Kabin Amiri
1789	64	Kaptan
1789	63	Birinci Subay
1789	475	Kabin Amiri
1794	64	Kaptan
1794	63	Birinci Subay
1794	475	Kabin Amiri
3557	40	Kaptan
3557	455	Birinci Subay
3557	73	Kabin Amiri
3557	90	Kabin Memuru
3557	93	Kabin Memuru
3557	98	Kabin Memuru
3557	107	Kabin Memuru
3558	40	Kaptan
3558	455	Birinci Subay
3558	73	Kabin Amiri
3558	90	Kabin Memuru
3558	93	Kabin Memuru
3558	98	Kabin Memuru
3558	107	Kabin Memuru
3560	50	Kaptan
3560	51	Birinci Subay
3560	4	Kabin Amiri
3560	91	Kabin Memuru
3560	116	Kabin Memuru
3560	124	Kabin Memuru
3561	50	Kaptan
3561	51	Birinci Subay
3561	4	Kabin Amiri
3561	91	Kabin Memuru
3561	116	Kabin Memuru
3561	124	Kabin Memuru
3559	50	Kaptan
3559	51	Birinci Subay
3559	4	Kabin Amiri
3559	91	Kabin Memuru
3559	116	Kabin Memuru
3559	124	Kabin Memuru
3562	50	Kaptan
3562	51	Birinci Subay
3562	4	Kabin Amiri
3562	91	Kabin Memuru
3562	116	Kabin Memuru
3562	124	Kabin Memuru
1778	52	Kaptan
1778	53	Birinci Subay
1778	75	Kabin Amiri
1778	125	Kabin Memuru
1778	130	Kabin Memuru
1778	131	Kabin Memuru
1786	52	Kaptan
1786	53	Birinci Subay
1786	75	Kabin Amiri
1786	125	Kabin Memuru
1786	130	Kabin Memuru
1786	131	Kabin Memuru
1792	56	Kaptan
1792	55	Birinci Subay
1792	470	Kabin Amiri
1792	503	Kabin Memuru
1792	504	Kabin Memuru
1792	505	Kabin Memuru
1800	56	Kaptan
1800	55	Birinci Subay
1800	470	Kabin Amiri
1800	503	Kabin Memuru
1800	504	Kabin Memuru
1800	505	Kabin Memuru
3549	42	Kaptan
3549	16	Birinci Subay
3549	80	Kabin Amiri
3549	132	Kabin Memuru
3549	133	Kabin Memuru
3549	134	Kabin Memuru
3552	42	Kaptan
3552	16	Birinci Subay
3552	80	Kabin Amiri
3552	132	Kabin Memuru
3552	133	Kabin Memuru
3552	134	Kabin Memuru
3550	443	Kaptan
3550	456	Birinci Subay
3550	472	Kabin Amiri
3550	506	Kabin Memuru
3550	507	Kabin Memuru
3550	88	Kabin Memuru
3551	443	Kaptan
3551	456	Birinci Subay
3551	472	Kabin Amiri
3551	506	Kabin Memuru
3551	507	Kabin Memuru
3551	88	Kabin Memuru
3563	449	Kaptan
3563	462	Birinci Subay
3563	81	Kabin Amiri
3564	449	Kaptan
3564	462	Birinci Subay
3564	81	Kabin Amiri
1801	3	Kaptan
1801	39	Birinci Subay
1801	78	Kabin Amiri
1801	92	Kabin Memuru
1801	135	Kabin Memuru
1801	136	Kabin Memuru
1806	3	Kaptan
1806	39	Birinci Subay
1806	78	Kabin Amiri
1806	92	Kabin Memuru
1806	135	Kabin Memuru
1806	136	Kabin Memuru
1813	3	Kaptan
1813	39	Birinci Subay
1813	78	Kabin Amiri
1813	92	Kabin Memuru
1813	135	Kabin Memuru
1813	136	Kabin Memuru
1817	3	Kaptan
1817	39	Birinci Subay
1817	78	Kabin Amiri
1817	92	Kabin Memuru
1817	135	Kabin Memuru
1817	136	Kabin Memuru
1825	14	Kaptan
1825	31	Birinci Subay
1825	74	Kabin Amiri
1825	485	Kabin Memuru
1825	486	Kabin Memuru
1825	487	Kabin Memuru
1828	14	Kaptan
1828	31	Birinci Subay
1828	74	Kabin Amiri
1828	485	Kabin Memuru
1828	486	Kabin Memuru
1828	487	Kabin Memuru
1802	34	Kaptan
1802	27	Birinci Subay
1802	474	Kabin Amiri
1802	22	Kabin Memuru
1802	23	Kabin Memuru
1802	87	Kabin Memuru
1807	34	Kaptan
1807	27	Birinci Subay
1807	474	Kabin Amiri
1807	22	Kabin Memuru
1807	23	Kabin Memuru
1807	87	Kabin Memuru
1812	34	Kaptan
1812	27	Birinci Subay
1812	474	Kabin Amiri
1812	22	Kabin Memuru
1812	23	Kabin Memuru
1812	87	Kabin Memuru
1814	34	Kaptan
1814	27	Birinci Subay
1814	474	Kabin Amiri
1814	22	Kabin Memuru
1814	23	Kabin Memuru
1814	87	Kabin Memuru
1821	30	Kaptan
1821	29	Birinci Subay
1821	476	Kabin Amiri
1821	89	Kabin Memuru
1821	90	Kabin Memuru
1821	93	Kabin Memuru
1826	30	Kaptan
1826	29	Birinci Subay
1826	476	Kabin Amiri
1826	89	Kabin Memuru
1826	90	Kabin Memuru
1826	93	Kabin Memuru
1803	50	Kaptan
1803	53	Birinci Subay
1803	477	Kabin Amiri
1803	94	Kabin Memuru
1803	95	Kabin Memuru
1803	96	Kabin Memuru
1809	50	Kaptan
1809	53	Birinci Subay
1809	477	Kabin Amiri
1809	94	Kabin Memuru
1809	95	Kabin Memuru
1809	96	Kabin Memuru
1816	50	Kaptan
1816	53	Birinci Subay
1816	477	Kabin Amiri
1816	94	Kabin Memuru
1816	95	Kabin Memuru
1816	96	Kabin Memuru
1818	50	Kaptan
1818	53	Birinci Subay
1818	477	Kabin Amiri
1818	94	Kabin Memuru
1818	95	Kabin Memuru
1818	96	Kabin Memuru
1827	52	Kaptan
1827	55	Birinci Subay
1827	478	Kabin Amiri
1827	97	Kabin Memuru
1827	99	Kabin Memuru
1827	100	Kabin Memuru
1829	52	Kaptan
1829	55	Birinci Subay
1829	478	Kabin Amiri
1829	97	Kabin Memuru
1829	99	Kabin Memuru
1829	100	Kabin Memuru
3570	440	Kaptan
3570	35	Birinci Subay
3570	479	Kabin Amiri
3570	101	Kabin Memuru
3570	102	Kabin Memuru
3570	103	Kabin Memuru
3571	440	Kaptan
3571	35	Birinci Subay
3571	479	Kabin Amiri
3571	101	Kabin Memuru
3571	102	Kabin Memuru
3571	103	Kabin Memuru
3569	32	Kaptan
3569	453	Birinci Subay
3569	19	Kabin Amiri
3569	104	Kabin Memuru
3569	105	Kabin Memuru
3569	106	Kabin Memuru
3572	32	Kaptan
3572	453	Birinci Subay
3572	19	Kabin Amiri
3572	104	Kabin Memuru
3572	105	Kabin Memuru
3572	106	Kabin Memuru
1804	441	Kaptan
1804	454	Birinci Subay
1804	4	Kabin Amiri
1804	107	Kabin Memuru
1804	108	Kabin Memuru
1804	109	Kabin Memuru
1804	110	Kabin Memuru
1810	441	Kaptan
1810	454	Birinci Subay
1810	4	Kabin Amiri
1810	107	Kabin Memuru
1810	108	Kabin Memuru
1810	109	Kabin Memuru
1810	110	Kabin Memuru
1819	441	Kaptan
1819	454	Birinci Subay
1819	4	Kabin Amiri
1819	107	Kabin Memuru
1819	108	Kabin Memuru
1819	109	Kabin Memuru
1819	110	Kabin Memuru
1823	441	Kaptan
1823	454	Birinci Subay
1823	4	Kabin Amiri
1823	107	Kabin Memuru
1823	108	Kabin Memuru
1823	109	Kabin Memuru
1823	110	Kabin Memuru
1805	450	Kaptan
1805	61	Birinci Subay
1805	67	Kabin Amiri
1811	450	Kaptan
1811	61	Birinci Subay
1811	67	Kabin Amiri
1820	450	Kaptan
1820	61	Birinci Subay
1820	67	Kabin Amiri
1824	450	Kaptan
1824	61	Birinci Subay
1824	67	Kabin Amiri
3573	28	Kaptan
3573	457	Birinci Subay
3573	68	Kabin Amiri
3573	113	Kabin Memuru
3573	114	Kabin Memuru
3573	115	Kabin Memuru
3573	116	Kabin Memuru
3574	28	Kaptan
3574	457	Birinci Subay
3574	68	Kabin Amiri
3574	113	Kabin Memuru
3574	114	Kabin Memuru
3574	115	Kabin Memuru
3574	116	Kabin Memuru
3576	54	Kaptan
3576	57	Birinci Subay
3576	69	Kabin Amiri
3576	117	Kabin Memuru
3576	118	Kabin Memuru
3576	119	Kabin Memuru
3577	54	Kaptan
3577	57	Birinci Subay
3577	69	Kabin Amiri
3577	117	Kabin Memuru
3577	118	Kabin Memuru
3577	119	Kabin Memuru
3575	54	Kaptan
3575	57	Birinci Subay
3575	69	Kabin Amiri
3575	117	Kabin Memuru
3575	118	Kabin Memuru
3575	119	Kabin Memuru
3578	54	Kaptan
3578	57	Birinci Subay
3578	69	Kabin Amiri
3578	117	Kabin Memuru
3578	118	Kabin Memuru
3578	119	Kabin Memuru
3579	451	Kaptan
3579	462	Birinci Subay
3579	70	Kabin Amiri
3580	451	Kaptan
3580	462	Birinci Subay
3580	70	Kabin Amiri
1808	58	Kaptan
1808	59	Birinci Subay
1808	71	Kabin Amiri
1808	120	Kabin Memuru
1808	121	Kabin Memuru
1808	122	Kabin Memuru
1815	58	Kaptan
1815	59	Birinci Subay
1815	71	Kabin Amiri
1815	120	Kabin Memuru
1815	121	Kabin Memuru
1815	122	Kabin Memuru
1822	60	Kaptan
1822	458	Birinci Subay
1822	75	Kabin Amiri
1822	123	Kabin Memuru
1822	124	Kabin Memuru
1822	125	Kabin Memuru
1830	60	Kaptan
1830	458	Birinci Subay
1830	75	Kabin Amiri
1830	123	Kabin Memuru
1830	124	Kabin Memuru
1830	125	Kabin Memuru
3565	36	Kaptan
3565	16	Birinci Subay
3565	76	Kabin Amiri
3565	126	Kabin Memuru
3565	127	Kabin Memuru
3565	128	Kabin Memuru
3568	36	Kaptan
3568	16	Birinci Subay
3568	76	Kabin Amiri
3568	126	Kabin Memuru
3568	127	Kabin Memuru
3568	128	Kabin Memuru
3566	442	Kaptan
3566	18	Birinci Subay
3566	77	Kabin Amiri
3566	129	Kabin Memuru
3566	130	Kabin Memuru
3566	131	Kabin Memuru
3567	442	Kaptan
3567	18	Birinci Subay
3567	77	Kabin Amiri
3567	129	Kabin Memuru
3567	130	Kabin Memuru
3567	131	Kabin Memuru
1831	3	Kaptan
1831	37	Birinci Subay
1831	73	Kabin Amiri
1831	133	Kabin Memuru
1831	134	Kabin Memuru
1831	135	Kabin Memuru
1836	3	Kaptan
1836	37	Birinci Subay
1836	73	Kabin Amiri
1836	133	Kabin Memuru
1836	134	Kabin Memuru
1836	135	Kabin Memuru
1843	3	Kaptan
1843	37	Birinci Subay
1843	73	Kabin Amiri
1843	133	Kabin Memuru
1843	134	Kabin Memuru
1843	135	Kabin Memuru
1847	3	Kaptan
1847	37	Birinci Subay
1847	73	Kabin Amiri
1847	133	Kabin Memuru
1847	134	Kabin Memuru
1847	135	Kabin Memuru
1855	30	Kaptan
1855	31	Birinci Subay
1855	74	Kabin Amiri
1855	22	Kabin Memuru
1855	24	Kabin Memuru
1855	83	Kabin Memuru
1858	30	Kaptan
1858	31	Birinci Subay
1858	74	Kabin Amiri
1858	22	Kabin Memuru
1858	24	Kabin Memuru
1858	83	Kabin Memuru
1832	38	Kaptan
1832	43	Birinci Subay
1832	79	Kabin Amiri
1832	84	Kabin Memuru
1832	85	Kabin Memuru
1832	91	Kabin Memuru
1837	38	Kaptan
1837	43	Birinci Subay
1837	79	Kabin Amiri
1837	84	Kabin Memuru
1837	85	Kabin Memuru
1837	91	Kabin Memuru
1842	38	Kaptan
1842	43	Birinci Subay
1842	79	Kabin Amiri
1842	84	Kabin Memuru
1842	85	Kabin Memuru
1842	91	Kabin Memuru
1844	38	Kaptan
1844	43	Birinci Subay
1844	79	Kabin Amiri
1844	84	Kabin Memuru
1844	85	Kabin Memuru
1844	91	Kabin Memuru
1851	42	Kaptan
1851	27	Birinci Subay
1851	78	Kabin Amiri
1851	89	Kabin Memuru
1851	92	Kabin Memuru
1851	93	Kabin Memuru
1856	42	Kaptan
1856	27	Birinci Subay
1856	78	Kabin Amiri
1856	89	Kabin Memuru
1856	92	Kabin Memuru
938	56	Kaptan
946	56	Kaptan
951	56	Kaptan
960	56	Kaptan
938	57	Birinci Subay
946	57	Birinci Subay
951	57	Birinci Subay
960	57	Birinci Subay
938	75	Kabin Amiri
946	75	Kabin Amiri
951	75	Kabin Amiri
960	75	Kabin Amiri
938	84	Kabin Memuru
946	84	Kabin Memuru
951	84	Kabin Memuru
960	84	Kabin Memuru
938	89	Kabin Memuru
946	89	Kabin Memuru
951	89	Kabin Memuru
960	89	Kabin Memuru
938	90	Kabin Memuru
946	90	Kabin Memuru
951	90	Kabin Memuru
960	90	Kabin Memuru
968	58	Kaptan
976	58	Kaptan
981	58	Kaptan
990	58	Kaptan
968	59	Birinci Subay
976	59	Birinci Subay
981	59	Birinci Subay
990	59	Birinci Subay
968	76	Kabin Amiri
976	76	Kabin Amiri
981	76	Kabin Amiri
990	76	Kabin Amiri
968	21	Kabin Memuru
976	21	Kabin Memuru
981	21	Kabin Memuru
990	21	Kabin Memuru
968	22	Kabin Memuru
976	22	Kabin Memuru
981	22	Kabin Memuru
990	22	Kabin Memuru
968	23	Kabin Memuru
976	23	Kabin Memuru
981	23	Kabin Memuru
990	23	Kabin Memuru
998	60	Kaptan
1006	60	Kaptan
1011	60	Kaptan
1020	60	Kaptan
998	45	Birinci Subay
1006	45	Birinci Subay
1011	45	Birinci Subay
1020	45	Birinci Subay
998	77	Kabin Amiri
1006	77	Kabin Amiri
1011	77	Kabin Amiri
1020	77	Kabin Amiri
998	24	Kabin Memuru
1006	24	Kabin Memuru
1011	24	Kabin Memuru
1020	24	Kabin Memuru
998	83	Kabin Memuru
1006	83	Kabin Memuru
1011	83	Kabin Memuru
1020	83	Kabin Memuru
998	87	Kabin Memuru
1006	87	Kabin Memuru
1011	87	Kabin Memuru
1020	87	Kabin Memuru
1028	15	Kaptan
1036	15	Kaptan
1042	15	Kaptan
1050	15	Kaptan
1028	47	Birinci Subay
1036	47	Birinci Subay
1042	47	Birinci Subay
1050	47	Birinci Subay
1028	78	Kabin Amiri
1036	78	Kabin Amiri
1042	78	Kabin Amiri
1050	78	Kabin Amiri
1028	88	Kabin Memuru
1036	88	Kabin Memuru
1042	88	Kabin Memuru
1050	88	Kabin Memuru
1028	91	Kabin Memuru
1036	91	Kabin Memuru
1042	91	Kabin Memuru
1050	91	Kabin Memuru
1028	92	Kabin Memuru
1036	92	Kabin Memuru
1042	92	Kabin Memuru
1050	92	Kabin Memuru
1058	46	Kaptan
1065	46	Kaptan
1072	46	Kaptan
1080	46	Kaptan
1058	49	Birinci Subay
1065	49	Birinci Subay
1072	49	Birinci Subay
1080	49	Birinci Subay
1058	79	Kabin Amiri
1065	79	Kabin Amiri
1072	79	Kabin Amiri
1080	79	Kabin Amiri
1058	93	Kabin Memuru
1065	93	Kabin Memuru
1072	93	Kabin Memuru
1080	93	Kabin Memuru
1058	94	Kabin Memuru
1065	94	Kabin Memuru
1072	94	Kabin Memuru
1080	94	Kabin Memuru
1058	95	Kabin Memuru
1065	95	Kabin Memuru
1072	95	Kabin Memuru
1080	95	Kabin Memuru
1088	50	Kaptan
1095	50	Kaptan
1102	50	Kaptan
1110	50	Kaptan
1088	51	Birinci Subay
1095	51	Birinci Subay
1102	51	Birinci Subay
1110	51	Birinci Subay
1088	80	Kabin Amiri
1095	80	Kabin Amiri
1102	80	Kabin Amiri
1110	80	Kabin Amiri
1088	96	Kabin Memuru
1095	96	Kabin Memuru
1102	96	Kabin Memuru
1110	96	Kabin Memuru
1088	97	Kabin Memuru
1095	97	Kabin Memuru
1102	97	Kabin Memuru
1110	97	Kabin Memuru
1088	98	Kabin Memuru
1095	98	Kabin Memuru
1102	98	Kabin Memuru
1110	98	Kabin Memuru
1118	48	Kaptan
1126	48	Kaptan
1132	48	Kaptan
1140	48	Kaptan
1118	53	Birinci Subay
1126	53	Birinci Subay
1132	53	Birinci Subay
1140	53	Birinci Subay
1118	81	Kabin Amiri
1126	81	Kabin Amiri
1132	81	Kabin Amiri
1140	81	Kabin Amiri
1118	99	Kabin Memuru
1126	99	Kabin Memuru
1132	99	Kabin Memuru
1140	99	Kabin Memuru
1118	100	Kabin Memuru
1126	100	Kabin Memuru
1132	100	Kabin Memuru
1140	100	Kabin Memuru
1118	101	Kabin Memuru
1126	101	Kabin Memuru
1132	101	Kabin Memuru
1140	101	Kabin Memuru
1148	52	Kaptan
1156	52	Kaptan
1162	52	Kaptan
1170	52	Kaptan
1148	57	Birinci Subay
1156	57	Birinci Subay
1162	57	Birinci Subay
1170	57	Birinci Subay
1148	82	Kabin Amiri
1156	82	Kabin Amiri
1162	82	Kabin Amiri
1170	82	Kabin Amiri
1148	102	Kabin Memuru
1156	102	Kabin Memuru
1162	102	Kabin Memuru
1170	102	Kabin Memuru
1148	103	Kabin Memuru
1156	103	Kabin Memuru
1162	103	Kabin Memuru
1170	103	Kabin Memuru
1148	104	Kabin Memuru
1156	104	Kabin Memuru
1162	104	Kabin Memuru
1170	104	Kabin Memuru
1178	54	Kaptan
1185	54	Kaptan
1191	54	Kaptan
1200	54	Kaptan
1178	55	Birinci Subay
1185	55	Birinci Subay
1191	55	Birinci Subay
1200	55	Birinci Subay
1178	67	Kabin Amiri
1185	67	Kabin Amiri
1191	67	Kabin Amiri
1200	67	Kabin Amiri
1178	108	Kabin Memuru
1185	108	Kabin Memuru
1191	108	Kabin Memuru
1200	108	Kabin Memuru
1178	109	Kabin Memuru
1185	109	Kabin Memuru
1191	109	Kabin Memuru
1200	109	Kabin Memuru
1178	110	Kabin Memuru
1185	110	Kabin Memuru
1191	110	Kabin Memuru
1200	110	Kabin Memuru
1208	56	Kaptan
1215	56	Kaptan
1221	56	Kaptan
1230	56	Kaptan
1208	59	Birinci Subay
1215	59	Birinci Subay
1221	59	Birinci Subay
1230	59	Birinci Subay
1208	4	Kabin Amiri
1215	4	Kabin Amiri
1221	4	Kabin Amiri
1230	4	Kabin Amiri
1208	112	Kabin Memuru
1215	112	Kabin Memuru
1221	112	Kabin Memuru
1230	112	Kabin Memuru
1208	113	Kabin Memuru
1215	113	Kabin Memuru
1221	113	Kabin Memuru
1230	113	Kabin Memuru
1208	114	Kabin Memuru
1215	114	Kabin Memuru
1221	114	Kabin Memuru
1230	114	Kabin Memuru
1238	58	Kaptan
1245	58	Kaptan
1252	58	Kaptan
1260	58	Kaptan
1238	45	Birinci Subay
1245	45	Birinci Subay
1252	45	Birinci Subay
1260	45	Birinci Subay
1238	19	Kabin Amiri
1245	19	Kabin Amiri
1252	19	Kabin Amiri
1260	19	Kabin Amiri
1238	105	Kabin Memuru
1245	105	Kabin Memuru
1252	105	Kabin Memuru
1260	105	Kabin Memuru
1238	106	Kabin Memuru
1245	106	Kabin Memuru
1252	106	Kabin Memuru
1260	106	Kabin Memuru
1238	107	Kabin Memuru
1245	107	Kabin Memuru
1252	107	Kabin Memuru
1260	107	Kabin Memuru
1268	60	Kaptan
1275	60	Kaptan
1281	60	Kaptan
1290	60	Kaptan
1268	47	Birinci Subay
1275	47	Birinci Subay
1281	47	Birinci Subay
1290	47	Birinci Subay
1268	74	Kabin Amiri
1275	74	Kabin Amiri
1281	74	Kabin Amiri
1290	74	Kabin Amiri
1268	111	Kabin Memuru
1275	111	Kabin Memuru
1281	111	Kabin Memuru
1290	111	Kabin Memuru
1268	124	Kabin Memuru
1275	124	Kabin Memuru
1281	124	Kabin Memuru
1290	124	Kabin Memuru
1268	125	Kabin Memuru
1275	125	Kabin Memuru
1281	125	Kabin Memuru
1290	125	Kabin Memuru
1856	93	Kabin Memuru
1833	46	Kaptan
1833	57	Birinci Subay
1833	80	Kabin Amiri
1833	94	Kabin Memuru
1833	95	Kabin Memuru
1833	96	Kabin Memuru
1839	46	Kaptan
1839	57	Birinci Subay
1839	80	Kabin Amiri
1839	94	Kabin Memuru
1839	95	Kabin Memuru
1839	96	Kabin Memuru
1846	46	Kaptan
1846	57	Birinci Subay
1846	80	Kabin Amiri
1846	94	Kabin Memuru
1846	95	Kabin Memuru
1846	96	Kabin Memuru
1848	46	Kaptan
1848	57	Birinci Subay
1848	80	Kabin Amiri
1848	94	Kabin Memuru
1848	95	Kabin Memuru
1848	96	Kabin Memuru
1857	54	Kaptan
1857	55	Birinci Subay
1857	19	Kabin Amiri
1857	97	Kabin Memuru
1857	99	Kabin Memuru
1857	100	Kabin Memuru
1859	54	Kaptan
1859	55	Birinci Subay
1859	19	Kabin Amiri
1859	97	Kabin Memuru
1859	99	Kabin Memuru
1859	100	Kabin Memuru
3586	44	Kaptan
3586	35	Birinci Subay
3586	69	Kabin Amiri
3586	101	Kabin Memuru
3586	102	Kabin Memuru
3586	103	Kabin Memuru
3587	44	Kaptan
3587	35	Birinci Subay
3587	69	Kabin Amiri
3587	101	Kabin Memuru
3587	102	Kabin Memuru
3587	103	Kabin Memuru
3585	443	Kaptan
3585	29	Birinci Subay
3585	67	Kabin Amiri
3585	104	Kabin Memuru
3585	105	Kabin Memuru
3585	106	Kabin Memuru
3588	443	Kaptan
3588	29	Birinci Subay
3588	67	Kabin Amiri
3588	104	Kabin Memuru
3588	105	Kabin Memuru
3588	106	Kabin Memuru
1834	444	Kaptan
1834	41	Birinci Subay
1834	68	Kabin Amiri
1834	107	Kabin Memuru
1834	108	Kabin Memuru
1834	109	Kabin Memuru
1834	110	Kabin Memuru
1840	444	Kaptan
1840	41	Birinci Subay
1840	68	Kabin Amiri
1840	107	Kabin Memuru
1840	108	Kabin Memuru
1840	109	Kabin Memuru
1840	110	Kabin Memuru
1850	444	Kaptan
1850	41	Birinci Subay
1850	68	Kabin Amiri
1850	107	Kabin Memuru
1850	108	Kabin Memuru
1850	109	Kabin Memuru
1850	110	Kabin Memuru
1853	444	Kaptan
1853	41	Birinci Subay
1853	68	Kabin Amiri
1853	107	Kabin Memuru
1853	108	Kabin Memuru
1853	109	Kabin Memuru
1853	110	Kabin Memuru
1835	66	Kaptan
1835	63	Birinci Subay
1835	70	Kabin Amiri
1841	66	Kaptan
1841	63	Birinci Subay
1841	70	Kabin Amiri
1849	66	Kaptan
1849	63	Birinci Subay
1849	70	Kabin Amiri
1854	66	Kaptan
1854	63	Birinci Subay
1854	70	Kabin Amiri
3589	28	Kaptan
3589	454	Birinci Subay
3589	71	Kabin Amiri
3589	111	Kabin Memuru
3589	112	Kabin Memuru
3589	114	Kabin Memuru
3589	117	Kabin Memuru
3590	28	Kaptan
3590	454	Birinci Subay
3590	71	Kabin Amiri
3590	111	Kabin Memuru
3590	112	Kabin Memuru
3590	114	Kabin Memuru
3590	117	Kabin Memuru
3592	56	Kaptan
3592	59	Birinci Subay
3592	72	Kabin Amiri
3592	118	Kabin Memuru
3592	119	Kabin Memuru
3592	120	Kabin Memuru
3593	56	Kaptan
3593	59	Birinci Subay
3593	72	Kabin Amiri
3593	118	Kabin Memuru
3593	119	Kabin Memuru
3593	120	Kabin Memuru
3591	56	Kaptan
3591	59	Birinci Subay
3591	72	Kabin Amiri
3591	118	Kabin Memuru
3591	119	Kabin Memuru
3591	120	Kabin Memuru
3594	56	Kaptan
3594	59	Birinci Subay
3594	72	Kabin Amiri
3594	118	Kabin Memuru
3594	119	Kabin Memuru
3594	120	Kabin Memuru
1838	445	Kaptan
1838	459	Birinci Subay
1838	76	Kabin Amiri
1838	121	Kabin Memuru
1838	126	Kabin Memuru
1838	127	Kabin Memuru
1845	445	Kaptan
1845	459	Birinci Subay
1845	76	Kabin Amiri
1845	121	Kabin Memuru
1845	126	Kabin Memuru
1845	127	Kabin Memuru
1852	60	Kaptan
1852	460	Birinci Subay
1852	77	Kabin Amiri
1852	123	Kabin Memuru
1852	124	Kabin Memuru
1852	128	Kabin Memuru
1860	60	Kaptan
1860	460	Birinci Subay
1860	77	Kabin Amiri
1860	123	Kabin Memuru
1860	124	Kabin Memuru
1860	128	Kabin Memuru
3595	452	Kaptan
3595	61	Birinci Subay
3595	82	Kabin Amiri
3596	452	Kaptan
3596	61	Birinci Subay
3596	82	Kabin Amiri
3581	34	Kaptan
3581	456	Birinci Subay
3581	464	Kabin Amiri
3581	132	Kabin Memuru
3581	136	Kabin Memuru
3581	159	Kabin Memuru
3584	34	Kaptan
3584	456	Birinci Subay
3584	464	Kabin Amiri
3584	132	Kabin Memuru
3584	136	Kabin Memuru
3584	159	Kabin Memuru
3582	14	Kaptan
3582	16	Birinci Subay
3582	465	Kabin Amiri
3582	480	Kabin Memuru
3582	481	Kabin Memuru
3582	482	Kabin Memuru
3583	14	Kaptan
3583	16	Birinci Subay
3583	465	Kabin Amiri
3583	480	Kabin Memuru
3583	481	Kabin Memuru
3583	482	Kabin Memuru
1861	3	Kaptan
1861	39	Birinci Subay
1861	4	Kabin Amiri
1861	113	Kabin Memuru
1861	133	Kabin Memuru
1861	20	Kabin Memuru
1866	3	Kaptan
1866	39	Birinci Subay
1866	4	Kabin Amiri
1866	113	Kabin Memuru
1866	133	Kabin Memuru
1866	20	Kabin Memuru
1873	3	Kaptan
1873	39	Birinci Subay
1873	4	Kabin Amiri
1873	113	Kabin Memuru
1873	133	Kabin Memuru
1873	20	Kabin Memuru
1877	3	Kaptan
1877	39	Birinci Subay
1877	4	Kabin Amiri
1877	113	Kabin Memuru
1877	133	Kabin Memuru
1877	20	Kabin Memuru
1885	32	Kaptan
1885	37	Birinci Subay
1885	73	Kabin Amiri
1885	22	Kabin Memuru
1885	24	Kabin Memuru
1885	83	Kabin Memuru
1888	32	Kaptan
1888	37	Birinci Subay
1888	73	Kabin Amiri
1888	22	Kabin Memuru
1888	24	Kabin Memuru
1888	83	Kabin Memuru
1862	40	Kaptan
1862	35	Birinci Subay
1862	466	Kabin Amiri
1862	84	Kabin Memuru
1862	85	Kabin Memuru
1862	87	Kabin Memuru
1867	40	Kaptan
1867	35	Birinci Subay
1867	466	Kabin Amiri
1867	84	Kabin Memuru
1867	85	Kabin Memuru
1867	87	Kabin Memuru
1872	40	Kaptan
1872	35	Birinci Subay
1872	466	Kabin Amiri
1872	84	Kabin Memuru
1872	85	Kabin Memuru
1872	87	Kabin Memuru
1874	40	Kaptan
1874	35	Birinci Subay
1874	466	Kabin Amiri
1874	84	Kabin Memuru
1874	85	Kabin Memuru
1874	87	Kabin Memuru
1882	42	Kaptan
1882	31	Birinci Subay
1882	19	Kabin Amiri
1882	88	Kabin Memuru
1882	89	Kabin Memuru
1882	90	Kabin Memuru
1886	42	Kaptan
1886	31	Birinci Subay
1886	19	Kabin Amiri
1886	88	Kabin Memuru
1886	89	Kabin Memuru
1886	90	Kabin Memuru
1863	48	Kaptan
1863	45	Birinci Subay
1863	69	Kabin Amiri
1863	91	Kabin Memuru
1863	94	Kabin Memuru
1863	95	Kabin Memuru
1869	48	Kaptan
1869	45	Birinci Subay
1869	69	Kabin Amiri
1869	91	Kabin Memuru
1869	94	Kabin Memuru
1869	95	Kabin Memuru
1875	48	Kaptan
1875	45	Birinci Subay
1875	69	Kabin Amiri
1875	91	Kabin Memuru
1875	94	Kabin Memuru
1875	95	Kabin Memuru
1878	48	Kaptan
1878	45	Birinci Subay
1878	69	Kabin Amiri
1878	91	Kabin Memuru
1878	94	Kabin Memuru
1878	95	Kabin Memuru
1887	50	Kaptan
1887	47	Birinci Subay
1887	67	Kabin Amiri
1887	96	Kabin Memuru
1887	97	Kabin Memuru
1887	99	Kabin Memuru
1889	50	Kaptan
1889	47	Birinci Subay
1889	67	Kabin Amiri
1889	96	Kabin Memuru
1889	97	Kabin Memuru
1889	99	Kabin Memuru
3602	44	Kaptan
3602	453	Birinci Subay
3602	72	Kabin Amiri
3602	102	Kabin Memuru
3602	103	Kabin Memuru
3602	115	Kabin Memuru
3603	44	Kaptan
3603	453	Birinci Subay
3603	72	Kabin Amiri
3603	102	Kabin Memuru
3603	103	Kabin Memuru
3603	115	Kabin Memuru
3601	440	Kaptan
3601	27	Birinci Subay
3601	68	Kabin Amiri
3601	100	Kabin Memuru
3601	104	Kabin Memuru
3601	105	Kabin Memuru
3604	440	Kaptan
3604	27	Birinci Subay
3604	68	Kabin Amiri
3604	100	Kabin Memuru
3604	104	Kabin Memuru
3604	105	Kabin Memuru
1864	441	Kaptan
1864	41	Birinci Subay
1864	71	Kabin Amiri
1864	107	Kabin Memuru
1864	108	Kabin Memuru
1864	109	Kabin Memuru
1864	110	Kabin Memuru
1870	441	Kaptan
1870	41	Birinci Subay
1870	71	Kabin Amiri
1870	107	Kabin Memuru
1870	108	Kabin Memuru
1870	109	Kabin Memuru
1870	110	Kabin Memuru
1880	441	Kaptan
1880	41	Birinci Subay
1880	71	Kabin Amiri
1880	107	Kabin Memuru
1880	108	Kabin Memuru
1880	109	Kabin Memuru
1880	110	Kabin Memuru
1883	441	Kaptan
1883	41	Birinci Subay
1883	71	Kabin Amiri
1883	107	Kabin Memuru
1883	108	Kabin Memuru
1883	109	Kabin Memuru
1883	110	Kabin Memuru
1865	62	Kaptan
1865	65	Birinci Subay
1865	75	Kabin Amiri
1871	62	Kaptan
1871	65	Birinci Subay
1871	75	Kabin Amiri
1879	62	Kaptan
1879	65	Birinci Subay
1879	75	Kabin Amiri
1884	62	Kaptan
1884	65	Birinci Subay
1884	75	Kabin Amiri
3605	28	Kaptan
3605	454	Birinci Subay
3605	76	Kabin Amiri
3605	111	Kabin Memuru
3605	112	Kabin Memuru
3605	114	Kabin Memuru
3605	116	Kabin Memuru
3606	28	Kaptan
3606	454	Birinci Subay
3606	76	Kabin Amiri
3606	111	Kabin Memuru
3606	112	Kabin Memuru
3606	114	Kabin Memuru
3606	116	Kabin Memuru
3608	56	Kaptan
3608	49	Birinci Subay
3608	79	Kabin Amiri
3608	117	Kabin Memuru
3608	118	Kabin Memuru
3608	119	Kabin Memuru
3609	56	Kaptan
3609	49	Birinci Subay
3609	79	Kabin Amiri
3609	117	Kabin Memuru
3609	118	Kabin Memuru
3609	119	Kabin Memuru
3607	56	Kaptan
3607	49	Birinci Subay
3607	79	Kabin Amiri
3607	117	Kabin Memuru
3607	118	Kabin Memuru
3607	119	Kabin Memuru
3610	56	Kaptan
3610	49	Birinci Subay
3610	79	Kabin Amiri
3610	117	Kabin Memuru
3610	118	Kabin Memuru
3610	119	Kabin Memuru
1868	58	Kaptan
1868	51	Birinci Subay
1868	70	Kabin Amiri
1868	122	Kabin Memuru
1868	125	Kabin Memuru
1868	126	Kabin Memuru
1876	58	Kaptan
1876	51	Birinci Subay
1876	70	Kabin Amiri
1876	122	Kabin Memuru
1876	125	Kabin Memuru
1876	126	Kabin Memuru
1881	446	Kaptan
1881	57	Birinci Subay
1881	74	Kabin Amiri
1881	106	Kabin Memuru
1881	127	Kabin Memuru
1881	128	Kabin Memuru
1890	446	Kaptan
1890	57	Birinci Subay
1890	74	Kabin Amiri
1890	106	Kabin Memuru
1890	127	Kabin Memuru
1890	128	Kabin Memuru
3597	34	Kaptan
3597	455	Birinci Subay
3597	80	Kabin Amiri
3597	129	Kabin Memuru
3597	130	Kabin Memuru
3597	131	Kabin Memuru
3600	34	Kaptan
3600	455	Birinci Subay
3600	80	Kabin Amiri
3600	129	Kabin Memuru
3600	130	Kabin Memuru
3600	131	Kabin Memuru
3598	14	Kaptan
3598	18	Birinci Subay
3598	77	Kabin Amiri
3598	132	Kabin Memuru
3598	134	Kabin Memuru
3598	135	Kabin Memuru
3599	14	Kaptan
3599	18	Birinci Subay
3599	77	Kabin Amiri
3599	132	Kabin Memuru
3599	134	Kabin Memuru
3599	135	Kabin Memuru
3611	64	Kaptan
3611	63	Birinci Subay
3611	81	Kabin Amiri
3612	64	Kaptan
3612	63	Birinci Subay
3612	81	Kabin Amiri
1891	30	Kaptan
1891	43	Birinci Subay
1891	82	Kabin Amiri
1891	136	Kabin Memuru
1891	483	Kabin Memuru
1891	488	Kabin Memuru
1896	30	Kaptan
1896	43	Birinci Subay
1896	82	Kabin Amiri
1896	136	Kabin Memuru
1896	483	Kabin Memuru
1896	488	Kabin Memuru
1903	30	Kaptan
1903	43	Birinci Subay
1903	82	Kabin Amiri
1903	136	Kabin Memuru
1903	483	Kabin Memuru
1903	488	Kabin Memuru
1907	30	Kaptan
1907	43	Birinci Subay
1907	82	Kabin Amiri
1907	136	Kabin Memuru
1907	483	Kabin Memuru
1907	488	Kabin Memuru
1915	32	Kaptan
1915	39	Birinci Subay
1915	464	Kabin Amiri
1915	113	Kabin Memuru
1915	24	Kabin Memuru
1915	83	Kabin Memuru
1918	32	Kaptan
1918	39	Birinci Subay
1918	464	Kabin Amiri
1918	113	Kabin Memuru
1918	24	Kabin Memuru
1918	83	Kabin Memuru
1892	36	Kaptan
1892	29	Birinci Subay
1892	465	Kabin Amiri
1892	84	Kabin Memuru
1892	85	Kabin Memuru
1892	87	Kabin Memuru
1897	36	Kaptan
1897	29	Birinci Subay
1897	465	Kabin Amiri
1897	84	Kabin Memuru
1897	85	Kabin Memuru
1897	87	Kabin Memuru
1902	36	Kaptan
1902	29	Birinci Subay
1902	465	Kabin Amiri
1902	84	Kabin Memuru
1902	85	Kabin Memuru
1902	87	Kabin Memuru
1904	36	Kaptan
1904	29	Birinci Subay
1904	465	Kabin Amiri
1904	84	Kabin Memuru
1904	85	Kabin Memuru
1904	87	Kabin Memuru
1912	38	Kaptan
1912	37	Birinci Subay
1912	466	Kabin Amiri
1912	88	Kabin Memuru
1912	89	Kabin Memuru
1912	90	Kabin Memuru
1916	38	Kaptan
1916	37	Birinci Subay
1916	466	Kabin Amiri
1916	88	Kabin Memuru
1916	89	Kabin Memuru
1916	90	Kabin Memuru
1893	52	Kaptan
1893	45	Birinci Subay
1893	467	Kabin Amiri
1893	91	Kabin Memuru
1893	92	Kabin Memuru
1893	93	Kabin Memuru
1899	52	Kaptan
1899	45	Birinci Subay
1899	467	Kabin Amiri
1899	91	Kabin Memuru
1899	92	Kabin Memuru
1899	93	Kabin Memuru
1906	52	Kaptan
1906	45	Birinci Subay
1906	467	Kabin Amiri
1906	91	Kabin Memuru
1906	92	Kabin Memuru
1906	93	Kabin Memuru
1908	52	Kaptan
1908	45	Birinci Subay
1908	467	Kabin Amiri
1908	91	Kabin Memuru
1908	92	Kabin Memuru
1908	93	Kabin Memuru
3101	28	Kaptan
3104	28	Kaptan
3102	28	Kaptan
3103	28	Kaptan
3101	27	Birinci Subay
3104	27	Birinci Subay
3102	27	Birinci Subay
3103	27	Birinci Subay
3101	73	Kabin Amiri
3104	73	Kabin Amiri
3102	73	Kabin Amiri
3103	73	Kabin Amiri
3101	127	Kabin Memuru
3104	127	Kabin Memuru
3102	127	Kabin Memuru
3103	127	Kabin Memuru
3101	128	Kabin Memuru
3104	128	Kabin Memuru
3102	128	Kabin Memuru
3103	128	Kabin Memuru
3101	129	Kabin Memuru
3104	129	Kabin Memuru
3102	129	Kabin Memuru
3103	129	Kabin Memuru
3117	3	Kaptan
3120	3	Kaptan
3118	3	Kaptan
3119	3	Kaptan
3117	16	Birinci Subay
3120	16	Birinci Subay
3118	16	Birinci Subay
3119	16	Birinci Subay
3117	74	Kabin Amiri
3120	74	Kabin Amiri
3118	74	Kabin Amiri
3119	74	Kabin Amiri
3117	130	Kabin Memuru
3120	130	Kabin Memuru
3118	130	Kabin Memuru
3119	130	Kabin Memuru
3117	131	Kabin Memuru
3120	131	Kabin Memuru
3118	131	Kabin Memuru
3119	131	Kabin Memuru
3117	132	Kabin Memuru
3120	132	Kabin Memuru
3118	132	Kabin Memuru
3119	132	Kabin Memuru
3133	30	Kaptan
3136	30	Kaptan
3134	30	Kaptan
3135	30	Kaptan
3133	29	Birinci Subay
3136	29	Birinci Subay
3134	29	Birinci Subay
3135	29	Birinci Subay
3133	75	Kabin Amiri
3136	75	Kabin Amiri
3134	75	Kabin Amiri
3135	75	Kabin Amiri
3133	133	Kabin Memuru
3136	133	Kabin Memuru
3134	133	Kabin Memuru
3135	133	Kabin Memuru
3133	134	Kabin Memuru
3136	134	Kabin Memuru
3134	134	Kabin Memuru
3135	134	Kabin Memuru
3133	135	Kabin Memuru
3136	135	Kabin Memuru
3134	135	Kabin Memuru
3135	135	Kabin Memuru
3149	14	Kaptan
3152	14	Kaptan
3150	14	Kaptan
3151	14	Kaptan
3149	31	Birinci Subay
3152	31	Birinci Subay
3150	31	Birinci Subay
3151	31	Birinci Subay
3149	76	Kabin Amiri
3152	76	Kabin Amiri
3150	76	Kabin Amiri
3151	76	Kabin Amiri
3149	136	Kabin Memuru
3152	136	Kabin Memuru
3150	136	Kabin Memuru
3151	136	Kabin Memuru
3149	20	Kabin Memuru
3152	20	Kabin Memuru
3150	20	Kabin Memuru
3151	20	Kabin Memuru
3149	21	Kabin Memuru
3152	21	Kabin Memuru
3150	21	Kabin Memuru
3151	21	Kabin Memuru
3165	36	Kaptan
3168	36	Kaptan
3166	36	Kaptan
3167	36	Kaptan
3165	35	Birinci Subay
3168	35	Birinci Subay
3166	35	Birinci Subay
3167	35	Birinci Subay
3165	77	Kabin Amiri
3168	77	Kabin Amiri
3166	77	Kabin Amiri
3167	77	Kabin Amiri
3165	85	Kabin Memuru
3168	85	Kabin Memuru
3166	85	Kabin Memuru
3167	85	Kabin Memuru
3165	86	Kabin Memuru
3168	86	Kabin Memuru
3166	86	Kabin Memuru
3167	86	Kabin Memuru
3165	87	Kabin Memuru
3168	87	Kabin Memuru
3166	87	Kabin Memuru
3167	87	Kabin Memuru
3181	32	Kaptan
3184	32	Kaptan
3182	32	Kaptan
3183	32	Kaptan
3181	33	Birinci Subay
3184	33	Birinci Subay
3182	33	Birinci Subay
3183	33	Birinci Subay
3181	78	Kabin Amiri
3184	78	Kabin Amiri
3182	78	Kabin Amiri
3183	78	Kabin Amiri
3181	89	Kabin Memuru
3184	89	Kabin Memuru
3182	89	Kabin Memuru
3183	89	Kabin Memuru
3181	90	Kabin Memuru
3184	90	Kabin Memuru
3182	90	Kabin Memuru
3183	90	Kabin Memuru
3181	91	Kabin Memuru
3184	91	Kabin Memuru
3182	91	Kabin Memuru
3183	91	Kabin Memuru
3197	34	Kaptan
3200	34	Kaptan
3198	34	Kaptan
3199	34	Kaptan
3197	37	Birinci Subay
3200	37	Birinci Subay
3198	37	Birinci Subay
3199	37	Birinci Subay
3197	80	Kabin Amiri
3200	80	Kabin Amiri
3198	80	Kabin Amiri
3199	80	Kabin Amiri
3197	22	Kabin Memuru
3200	22	Kabin Memuru
3198	22	Kabin Memuru
3199	22	Kabin Memuru
3197	23	Kabin Memuru
3200	23	Kabin Memuru
3198	23	Kabin Memuru
3199	23	Kabin Memuru
3197	83	Kabin Memuru
3200	83	Kabin Memuru
3198	83	Kabin Memuru
3199	83	Kabin Memuru
3213	38	Kaptan
3216	38	Kaptan
3214	38	Kaptan
3215	38	Kaptan
3213	39	Birinci Subay
3216	39	Birinci Subay
3214	39	Birinci Subay
3215	39	Birinci Subay
3213	4	Kabin Amiri
3216	4	Kabin Amiri
3214	4	Kabin Amiri
3215	4	Kabin Amiri
3213	84	Kabin Memuru
3216	84	Kabin Memuru
3214	84	Kabin Memuru
3215	84	Kabin Memuru
3213	88	Kabin Memuru
3216	88	Kabin Memuru
3214	88	Kabin Memuru
3215	88	Kabin Memuru
3213	100	Kabin Memuru
3216	100	Kabin Memuru
3214	100	Kabin Memuru
3215	100	Kabin Memuru
3229	40	Kaptan
3232	40	Kaptan
3230	40	Kaptan
3231	40	Kaptan
3229	41	Birinci Subay
3232	41	Birinci Subay
3230	41	Birinci Subay
3231	41	Birinci Subay
3229	70	Kabin Amiri
3232	70	Kabin Amiri
3230	70	Kabin Amiri
3231	70	Kabin Amiri
3229	92	Kabin Memuru
3232	92	Kabin Memuru
3230	92	Kabin Memuru
3231	92	Kabin Memuru
3229	93	Kabin Memuru
3232	93	Kabin Memuru
3230	93	Kabin Memuru
3231	93	Kabin Memuru
3229	94	Kabin Memuru
3232	94	Kabin Memuru
3230	94	Kabin Memuru
3231	94	Kabin Memuru
3245	42	Kaptan
3248	42	Kaptan
3246	42	Kaptan
3247	42	Kaptan
3245	43	Birinci Subay
3248	43	Birinci Subay
3246	43	Birinci Subay
3247	43	Birinci Subay
3245	81	Kabin Amiri
3248	81	Kabin Amiri
3246	81	Kabin Amiri
3247	81	Kabin Amiri
3245	24	Kabin Memuru
3248	24	Kabin Memuru
3246	24	Kabin Memuru
3247	24	Kabin Memuru
3245	95	Kabin Memuru
3248	95	Kabin Memuru
3246	95	Kabin Memuru
3247	95	Kabin Memuru
3245	96	Kabin Memuru
3248	96	Kabin Memuru
3246	96	Kabin Memuru
3247	96	Kabin Memuru
3261	3	Kaptan
3264	3	Kaptan
3262	3	Kaptan
3263	3	Kaptan
3261	16	Birinci Subay
3264	16	Birinci Subay
3262	16	Birinci Subay
3263	16	Birinci Subay
3261	72	Kabin Amiri
3264	72	Kabin Amiri
3262	72	Kabin Amiri
3263	72	Kabin Amiri
3261	97	Kabin Memuru
3264	97	Kabin Memuru
3262	97	Kabin Memuru
3263	97	Kabin Memuru
3261	98	Kabin Memuru
3264	98	Kabin Memuru
3262	98	Kabin Memuru
3263	98	Kabin Memuru
3261	99	Kabin Memuru
3264	99	Kabin Memuru
3262	99	Kabin Memuru
3263	99	Kabin Memuru
3277	44	Kaptan
3280	44	Kaptan
3278	44	Kaptan
3279	44	Kaptan
3277	27	Birinci Subay
3280	27	Birinci Subay
3278	27	Birinci Subay
3279	27	Birinci Subay
3277	82	Kabin Amiri
3280	82	Kabin Amiri
3278	82	Kabin Amiri
3279	82	Kabin Amiri
3277	101	Kabin Memuru
3280	101	Kabin Memuru
3278	101	Kabin Memuru
3279	101	Kabin Memuru
3277	102	Kabin Memuru
3280	102	Kabin Memuru
3278	102	Kabin Memuru
3279	102	Kabin Memuru
3277	103	Kabin Memuru
3280	103	Kabin Memuru
3278	103	Kabin Memuru
3279	103	Kabin Memuru
1917	54	Kaptan
1917	47	Birinci Subay
1917	468	Kabin Amiri
1917	94	Kabin Memuru
1917	95	Kabin Memuru
1917	97	Kabin Memuru
1919	54	Kaptan
1919	47	Birinci Subay
1919	468	Kabin Amiri
1919	94	Kabin Memuru
1919	95	Kabin Memuru
1919	97	Kabin Memuru
3618	40	Kaptan
3618	35	Birinci Subay
3618	469	Kabin Amiri
3618	98	Kabin Memuru
3618	101	Kabin Memuru
3618	102	Kabin Memuru
3619	40	Kaptan
3619	35	Birinci Subay
3619	469	Kabin Amiri
3619	98	Kabin Memuru
3619	101	Kabin Memuru
3619	102	Kabin Memuru
3617	44	Kaptan
3617	27	Birinci Subay
3617	479	Kabin Amiri
3617	99	Kabin Memuru
3617	100	Kabin Memuru
3617	103	Kabin Memuru
3620	44	Kaptan
3620	27	Birinci Subay
3620	479	Kabin Amiri
3620	99	Kabin Memuru
3620	100	Kabin Memuru
3620	103	Kabin Memuru
1894	442	Kaptan
1894	41	Birinci Subay
1894	4	Kabin Amiri
1894	115	Kabin Memuru
1894	116	Kabin Memuru
1894	117	Kabin Memuru
1894	118	Kabin Memuru
1900	442	Kaptan
1900	41	Birinci Subay
1900	4	Kabin Amiri
1900	115	Kabin Memuru
1900	116	Kabin Memuru
1900	117	Kabin Memuru
1900	118	Kabin Memuru
1909	442	Kaptan
1909	41	Birinci Subay
1909	4	Kabin Amiri
1909	115	Kabin Memuru
1909	116	Kabin Memuru
1909	117	Kabin Memuru
1909	118	Kabin Memuru
1913	442	Kaptan
1913	41	Birinci Subay
1913	4	Kabin Amiri
1913	115	Kabin Memuru
1913	116	Kabin Memuru
1913	117	Kabin Memuru
1913	118	Kabin Memuru
1895	66	Kaptan
1895	61	Birinci Subay
1895	69	Kabin Amiri
1901	66	Kaptan
1901	61	Birinci Subay
1901	69	Kabin Amiri
1910	66	Kaptan
1910	61	Birinci Subay
1910	69	Kabin Amiri
1914	66	Kaptan
1914	61	Birinci Subay
1914	69	Kabin Amiri
3621	443	Kaptan
3621	455	Birinci Subay
3621	70	Kabin Amiri
3621	119	Kabin Memuru
3621	120	Kabin Memuru
3621	123	Kabin Memuru
3621	124	Kabin Memuru
3622	443	Kaptan
3622	455	Birinci Subay
3622	70	Kabin Amiri
3622	119	Kabin Memuru
3622	120	Kabin Memuru
3622	123	Kabin Memuru
3622	124	Kabin Memuru
3624	58	Kaptan
3624	51	Birinci Subay
3624	71	Kabin Amiri
3624	121	Kabin Memuru
3624	122	Kabin Memuru
3624	125	Kabin Memuru
3625	58	Kaptan
3625	51	Birinci Subay
3625	71	Kabin Amiri
3625	121	Kabin Memuru
3625	122	Kabin Memuru
3625	125	Kabin Memuru
3623	58	Kaptan
3623	51	Birinci Subay
3623	71	Kabin Amiri
3623	121	Kabin Memuru
3623	122	Kabin Memuru
3623	125	Kabin Memuru
3626	58	Kaptan
3626	51	Birinci Subay
3626	71	Kabin Amiri
3626	121	Kabin Memuru
3626	122	Kabin Memuru
3626	125	Kabin Memuru
3627	62	Kaptan
3627	65	Birinci Subay
3627	72	Kabin Amiri
3628	62	Kaptan
3628	65	Birinci Subay
3628	72	Kabin Amiri
1898	60	Kaptan
1898	53	Birinci Subay
1898	78	Kabin Amiri
1898	129	Kabin Memuru
1898	130	Kabin Memuru
1898	131	Kabin Memuru
1905	60	Kaptan
1905	53	Birinci Subay
1905	78	Kabin Amiri
1905	129	Kabin Memuru
1905	130	Kabin Memuru
1905	131	Kabin Memuru
1911	447	Kaptan
1911	59	Birinci Subay
1911	19	Kabin Amiri
1911	132	Kabin Memuru
1911	133	Kabin Memuru
1911	134	Kabin Memuru
1920	447	Kaptan
1920	59	Birinci Subay
1920	19	Kabin Amiri
1920	132	Kabin Memuru
1920	133	Kabin Memuru
1920	134	Kabin Memuru
3613	3	Kaptan
3613	456	Birinci Subay
3613	79	Kabin Amiri
3613	159	Kabin Memuru
3613	480	Kabin Memuru
3613	481	Kabin Memuru
3616	3	Kaptan
3616	456	Birinci Subay
3616	79	Kabin Amiri
3616	159	Kabin Memuru
3616	480	Kabin Memuru
3616	481	Kabin Memuru
3614	440	Kaptan
3614	31	Birinci Subay
3614	67	Kabin Amiri
3614	112	Kabin Memuru
3614	114	Kabin Memuru
3614	135	Kabin Memuru
3615	440	Kaptan
3615	31	Birinci Subay
3615	67	Kabin Amiri
3615	112	Kabin Memuru
3615	114	Kabin Memuru
3615	135	Kabin Memuru
1921	14	Kaptan
1921	43	Birinci Subay
1921	81	Kabin Amiri
1921	482	Kabin Memuru
1921	483	Kabin Memuru
1921	484	Kabin Memuru
1926	14	Kaptan
1926	43	Birinci Subay
1926	81	Kabin Amiri
1926	482	Kabin Memuru
1926	483	Kabin Memuru
1926	484	Kabin Memuru
1933	14	Kaptan
1933	43	Birinci Subay
1933	81	Kabin Amiri
1933	482	Kabin Memuru
1933	483	Kabin Memuru
1933	484	Kabin Memuru
1937	14	Kaptan
1937	43	Birinci Subay
1937	81	Kabin Amiri
1937	482	Kabin Memuru
1937	483	Kabin Memuru
1937	484	Kabin Memuru
1945	36	Kaptan
1945	16	Birinci Subay
1945	82	Kabin Amiri
1945	485	Kabin Memuru
1945	486	Kabin Memuru
1945	487	Kabin Memuru
1948	36	Kaptan
1948	16	Birinci Subay
1948	82	Kabin Amiri
1948	485	Kabin Memuru
1948	486	Kabin Memuru
1948	487	Kabin Memuru
1922	40	Kaptan
1922	457	Birinci Subay
1922	467	Kabin Amiri
1922	488	Kabin Memuru
1922	489	Kabin Memuru
1922	490	Kabin Memuru
1927	40	Kaptan
1927	457	Birinci Subay
1927	467	Kabin Amiri
1927	488	Kabin Memuru
1927	489	Kabin Memuru
1927	490	Kabin Memuru
1932	40	Kaptan
1932	457	Birinci Subay
1932	467	Kabin Amiri
1932	488	Kabin Memuru
1932	489	Kabin Memuru
1932	490	Kabin Memuru
1934	40	Kaptan
1934	457	Birinci Subay
1934	467	Kabin Amiri
1934	488	Kabin Memuru
1934	489	Kabin Memuru
1934	490	Kabin Memuru
1941	38	Kaptan
1941	39	Birinci Subay
1941	470	Kabin Amiri
1941	491	Kabin Memuru
1941	492	Kabin Memuru
1941	493	Kabin Memuru
1946	38	Kaptan
1946	39	Birinci Subay
1946	470	Kabin Amiri
1946	491	Kabin Memuru
1946	492	Kabin Memuru
1946	493	Kabin Memuru
1923	448	Kaptan
1923	461	Birinci Subay
1923	471	Kabin Amiri
1923	494	Kabin Memuru
1923	495	Kabin Memuru
1923	496	Kabin Memuru
1929	448	Kaptan
1929	461	Birinci Subay
1929	471	Kabin Amiri
1929	494	Kabin Memuru
1929	495	Kabin Memuru
1929	496	Kabin Memuru
1936	448	Kaptan
1936	461	Birinci Subay
1936	471	Kabin Amiri
1936	494	Kabin Memuru
1936	495	Kabin Memuru
1936	496	Kabin Memuru
1938	448	Kaptan
1938	461	Birinci Subay
1938	471	Kabin Amiri
1938	494	Kabin Memuru
1938	495	Kabin Memuru
1938	496	Kabin Memuru
1947	46	Kaptan
1947	45	Birinci Subay
1947	472	Kabin Amiri
1947	497	Kabin Memuru
1947	498	Kabin Memuru
1947	499	Kabin Memuru
1949	46	Kaptan
1949	45	Birinci Subay
1949	472	Kabin Amiri
1949	497	Kabin Memuru
1949	498	Kabin Memuru
1949	499	Kabin Memuru
3634	42	Kaptan
3634	18	Birinci Subay
3634	473	Kabin Amiri
3634	500	Kabin Memuru
3634	501	Kabin Memuru
3634	502	Kabin Memuru
3635	42	Kaptan
3635	18	Birinci Subay
3635	473	Kabin Amiri
3635	500	Kabin Memuru
3635	501	Kabin Memuru
3635	502	Kabin Memuru
3633	44	Kaptan
3633	29	Birinci Subay
3633	474	Kabin Amiri
3633	503	Kabin Memuru
3633	504	Kabin Memuru
3633	505	Kabin Memuru
3636	44	Kaptan
3636	29	Birinci Subay
3636	474	Kabin Amiri
3636	503	Kabin Memuru
3636	504	Kabin Memuru
3636	505	Kabin Memuru
1924	441	Kaptan
1924	35	Birinci Subay
1924	475	Kabin Amiri
1924	506	Kabin Memuru
1924	507	Kabin Memuru
1924	508	Kabin Memuru
1924	509	Kabin Memuru
1930	441	Kaptan
1930	35	Birinci Subay
1930	475	Kabin Amiri
1930	506	Kabin Memuru
1930	507	Kabin Memuru
1930	508	Kabin Memuru
1930	509	Kabin Memuru
1940	441	Kaptan
1940	35	Birinci Subay
1940	475	Kabin Amiri
1940	506	Kabin Memuru
1940	507	Kabin Memuru
1940	508	Kabin Memuru
1940	509	Kabin Memuru
1943	441	Kaptan
1943	35	Birinci Subay
1943	475	Kabin Amiri
1943	506	Kabin Memuru
1943	507	Kabin Memuru
1943	508	Kabin Memuru
1943	509	Kabin Memuru
1925	449	Kaptan
1925	463	Birinci Subay
1925	476	Kabin Amiri
1931	449	Kaptan
1931	463	Birinci Subay
1931	476	Kabin Amiri
1939	449	Kaptan
1939	463	Birinci Subay
1939	476	Kabin Amiri
1944	449	Kaptan
1944	463	Birinci Subay
1944	476	Kabin Amiri
3637	444	Kaptan
3637	453	Birinci Subay
3637	477	Kabin Amiri
3637	20	Kabin Memuru
3637	85	Kabin Memuru
3637	98	Kabin Memuru
3637	104	Kabin Memuru
3638	444	Kaptan
3638	453	Birinci Subay
3638	477	Kabin Amiri
3638	20	Kabin Memuru
3638	85	Kabin Memuru
3638	98	Kabin Memuru
3638	104	Kabin Memuru
3640	445	Kaptan
3640	458	Birinci Subay
3640	478	Kabin Amiri
3640	105	Kabin Memuru
3640	106	Kabin Memuru
3640	108	Kabin Memuru
3641	445	Kaptan
3641	458	Birinci Subay
3641	478	Kabin Amiri
3641	105	Kabin Memuru
3641	106	Kabin Memuru
3641	108	Kabin Memuru
3639	445	Kaptan
3639	458	Birinci Subay
3639	478	Kabin Amiri
3639	105	Kabin Memuru
3639	106	Kabin Memuru
3639	108	Kabin Memuru
3642	445	Kaptan
3642	458	Birinci Subay
3642	478	Kabin Amiri
3642	105	Kabin Memuru
3642	106	Kabin Memuru
3642	108	Kabin Memuru
3629	30	Kaptan
3629	41	Birinci Subay
3629	68	Kabin Amiri
3629	120	Kabin Memuru
3629	121	Kabin Memuru
3629	122	Kabin Memuru
3632	30	Kaptan
3632	41	Birinci Subay
3632	68	Kabin Amiri
3632	120	Kabin Memuru
3632	121	Kabin Memuru
3632	122	Kabin Memuru
3630	32	Kaptan
3630	37	Birinci Subay
3630	479	Kabin Amiri
3630	111	Kabin Memuru
3630	113	Kabin Memuru
3630	123	Kabin Memuru
3631	32	Kaptan
3631	37	Birinci Subay
3631	479	Kabin Amiri
3631	111	Kabin Memuru
3631	113	Kabin Memuru
3631	123	Kabin Memuru
1928	446	Kaptan
1928	459	Birinci Subay
1928	72	Kabin Amiri
1928	126	Kabin Memuru
1928	127	Kabin Memuru
1928	128	Kabin Memuru
1935	446	Kaptan
1935	459	Birinci Subay
1935	72	Kabin Amiri
1935	126	Kabin Memuru
1935	127	Kabin Memuru
1935	128	Kabin Memuru
1942	447	Kaptan
1942	460	Birinci Subay
1942	73	Kabin Amiri
1942	129	Kabin Memuru
1942	136	Kabin Memuru
1942	159	Kabin Memuru
1950	447	Kaptan
1950	460	Birinci Subay
1950	73	Kabin Amiri
1950	129	Kabin Memuru
1950	136	Kabin Memuru
1950	159	Kabin Memuru
3643	450	Kaptan
3643	65	Birinci Subay
3643	76	Kabin Amiri
3644	450	Kaptan
3644	65	Birinci Subay
3644	76	Kabin Amiri
1951	34	Kaptan
1951	43	Birinci Subay
1951	464	Kabin Amiri
1951	484	Kabin Memuru
1951	489	Kabin Memuru
1951	490	Kabin Memuru
1956	34	Kaptan
1956	43	Birinci Subay
1956	464	Kabin Amiri
1956	484	Kabin Memuru
1956	489	Kabin Memuru
1956	490	Kabin Memuru
1963	34	Kaptan
1963	43	Birinci Subay
1963	464	Kabin Amiri
1963	484	Kabin Memuru
1963	489	Kabin Memuru
1963	490	Kabin Memuru
1967	34	Kaptan
1967	43	Birinci Subay
1967	464	Kabin Amiri
1967	484	Kabin Memuru
1967	489	Kabin Memuru
1967	490	Kabin Memuru
1975	36	Kaptan
1975	454	Birinci Subay
1975	468	Kabin Amiri
1975	485	Kabin Memuru
1975	486	Kabin Memuru
1975	487	Kabin Memuru
1978	36	Kaptan
1978	454	Birinci Subay
1978	468	Kabin Amiri
1978	485	Kabin Memuru
1978	486	Kabin Memuru
1978	487	Kabin Memuru
1952	440	Kaptan
1952	455	Birinci Subay
1952	469	Kabin Amiri
1952	494	Kabin Memuru
1952	495	Kabin Memuru
1952	496	Kabin Memuru
1957	440	Kaptan
1957	455	Birinci Subay
1957	469	Kabin Amiri
1957	494	Kabin Memuru
1957	495	Kabin Memuru
1957	496	Kabin Memuru
1962	440	Kaptan
1962	455	Birinci Subay
1962	469	Kabin Amiri
1962	494	Kabin Memuru
1962	495	Kabin Memuru
1962	496	Kabin Memuru
1964	440	Kaptan
1964	455	Birinci Subay
1964	469	Kabin Amiri
1964	494	Kabin Memuru
1964	495	Kabin Memuru
1964	496	Kabin Memuru
1971	38	Kaptan
1971	456	Birinci Subay
1971	470	Kabin Amiri
1971	491	Kabin Memuru
1971	492	Kabin Memuru
1971	493	Kabin Memuru
1976	38	Kaptan
1976	456	Birinci Subay
1976	470	Kabin Amiri
1976	491	Kabin Memuru
1976	492	Kabin Memuru
1976	493	Kabin Memuru
1953	448	Kaptan
1953	461	Birinci Subay
1953	471	Kabin Amiri
1953	500	Kabin Memuru
1953	501	Kabin Memuru
1953	502	Kabin Memuru
1959	448	Kaptan
1959	461	Birinci Subay
1959	471	Kabin Amiri
1959	500	Kabin Memuru
1959	501	Kabin Memuru
1959	502	Kabin Memuru
1966	448	Kaptan
1966	461	Birinci Subay
1966	471	Kabin Amiri
1966	500	Kabin Memuru
1966	501	Kabin Memuru
1966	502	Kabin Memuru
1968	448	Kaptan
1968	461	Birinci Subay
1968	471	Kabin Amiri
1968	500	Kabin Memuru
1968	501	Kabin Memuru
1968	502	Kabin Memuru
1977	48	Kaptan
1977	49	Birinci Subay
1977	472	Kabin Amiri
1977	497	Kabin Memuru
1977	498	Kabin Memuru
1977	499	Kabin Memuru
1979	48	Kaptan
1979	49	Birinci Subay
1979	472	Kabin Amiri
1979	497	Kabin Memuru
1979	498	Kabin Memuru
1979	499	Kabin Memuru
3650	442	Kaptan
3650	457	Birinci Subay
3650	473	Kabin Amiri
3650	87	Kabin Memuru
3650	88	Kabin Memuru
3650	92	Kabin Memuru
3651	442	Kaptan
3651	457	Birinci Subay
3651	473	Kabin Amiri
3651	87	Kabin Memuru
3651	88	Kabin Memuru
3651	92	Kabin Memuru
3649	443	Kaptan
3106	30	Kaptan
3107	30	Kaptan
3105	30	Kaptan
3108	30	Kaptan
3106	29	Birinci Subay
3107	29	Birinci Subay
3105	29	Birinci Subay
3108	29	Birinci Subay
3106	72	Kabin Amiri
3107	72	Kabin Amiri
3105	72	Kabin Amiri
3108	72	Kabin Amiri
3106	119	Kabin Memuru
3107	119	Kabin Memuru
3105	119	Kabin Memuru
3108	119	Kabin Memuru
3106	120	Kabin Memuru
3107	120	Kabin Memuru
3105	120	Kabin Memuru
3108	120	Kabin Memuru
3106	121	Kabin Memuru
3107	121	Kabin Memuru
3105	121	Kabin Memuru
3108	121	Kabin Memuru
3122	32	Kaptan
3123	32	Kaptan
3121	32	Kaptan
3124	32	Kaptan
3122	18	Birinci Subay
3123	18	Birinci Subay
3121	18	Birinci Subay
3124	18	Birinci Subay
3122	75	Kabin Amiri
3123	75	Kabin Amiri
3121	75	Kabin Amiri
3124	75	Kabin Amiri
3122	123	Kabin Memuru
3123	123	Kabin Memuru
3121	123	Kabin Memuru
3124	123	Kabin Memuru
3122	124	Kabin Memuru
3123	124	Kabin Memuru
3121	124	Kabin Memuru
3124	124	Kabin Memuru
3122	125	Kabin Memuru
3123	125	Kabin Memuru
3121	125	Kabin Memuru
3124	125	Kabin Memuru
3138	28	Kaptan
3139	28	Kaptan
3137	28	Kaptan
3140	28	Kaptan
3138	27	Birinci Subay
3139	27	Birinci Subay
3137	27	Birinci Subay
3140	27	Birinci Subay
3138	74	Kabin Amiri
3139	74	Kabin Amiri
3137	74	Kabin Amiri
3140	74	Kabin Amiri
3138	114	Kabin Memuru
3139	114	Kabin Memuru
3137	114	Kabin Memuru
3140	114	Kabin Memuru
3138	115	Kabin Memuru
3139	115	Kabin Memuru
3137	115	Kabin Memuru
3140	115	Kabin Memuru
3138	116	Kabin Memuru
3649	16	Birinci Subay
3139	116	Kabin Memuru
3137	116	Kabin Memuru
3140	116	Kabin Memuru
3154	34	Kaptan
3155	34	Kaptan
3153	34	Kaptan
3156	34	Kaptan
3154	33	Birinci Subay
3155	33	Birinci Subay
3153	33	Birinci Subay
3156	33	Birinci Subay
3154	77	Kabin Amiri
3155	77	Kabin Amiri
3153	77	Kabin Amiri
3156	77	Kabin Amiri
3154	117	Kabin Memuru
3155	117	Kabin Memuru
3153	117	Kabin Memuru
3156	117	Kabin Memuru
3154	118	Kabin Memuru
3155	118	Kabin Memuru
3153	118	Kabin Memuru
3156	118	Kabin Memuru
3154	122	Kabin Memuru
3155	122	Kabin Memuru
3153	122	Kabin Memuru
3156	122	Kabin Memuru
3170	44	Kaptan
3171	44	Kaptan
3169	44	Kaptan
3172	44	Kaptan
3170	43	Birinci Subay
3171	43	Birinci Subay
3169	43	Birinci Subay
3172	43	Birinci Subay
3170	76	Kabin Amiri
3171	76	Kabin Amiri
3169	76	Kabin Amiri
3172	76	Kabin Amiri
3170	126	Kabin Memuru
3171	126	Kabin Memuru
3169	126	Kabin Memuru
3172	126	Kabin Memuru
3170	127	Kabin Memuru
3171	127	Kabin Memuru
3169	127	Kabin Memuru
3172	127	Kabin Memuru
3170	128	Kabin Memuru
3171	128	Kabin Memuru
3169	128	Kabin Memuru
3172	128	Kabin Memuru
3186	40	Kaptan
3187	40	Kaptan
3185	40	Kaptan
3188	40	Kaptan
3186	39	Birinci Subay
3187	39	Birinci Subay
3185	39	Birinci Subay
3188	39	Birinci Subay
3186	79	Kabin Amiri
3187	79	Kabin Amiri
3185	79	Kabin Amiri
3188	79	Kabin Amiri
3186	129	Kabin Memuru
3187	129	Kabin Memuru
3185	129	Kabin Memuru
3188	129	Kabin Memuru
3186	130	Kabin Memuru
3187	130	Kabin Memuru
3185	130	Kabin Memuru
3188	130	Kabin Memuru
3186	131	Kabin Memuru
3187	131	Kabin Memuru
3185	131	Kabin Memuru
3188	131	Kabin Memuru
3202	36	Kaptan
3203	36	Kaptan
3201	36	Kaptan
3204	36	Kaptan
3202	35	Birinci Subay
3203	35	Birinci Subay
3201	35	Birinci Subay
3204	35	Birinci Subay
3202	82	Kabin Amiri
3203	82	Kabin Amiri
3201	82	Kabin Amiri
3204	82	Kabin Amiri
3202	132	Kabin Memuru
3203	132	Kabin Memuru
3201	132	Kabin Memuru
3204	132	Kabin Memuru
3202	133	Kabin Memuru
3203	133	Kabin Memuru
3201	133	Kabin Memuru
3204	133	Kabin Memuru
3202	134	Kabin Memuru
3203	134	Kabin Memuru
3201	134	Kabin Memuru
3204	134	Kabin Memuru
3218	42	Kaptan
3219	42	Kaptan
3217	42	Kaptan
3220	42	Kaptan
3218	37	Birinci Subay
3219	37	Birinci Subay
3217	37	Birinci Subay
3220	37	Birinci Subay
3218	19	Kabin Amiri
3219	19	Kabin Amiri
3217	19	Kabin Amiri
3220	19	Kabin Amiri
3218	135	Kabin Memuru
3219	135	Kabin Memuru
3217	135	Kabin Memuru
3220	135	Kabin Memuru
3218	136	Kabin Memuru
3219	136	Kabin Memuru
3217	136	Kabin Memuru
3220	136	Kabin Memuru
3218	20	Kabin Memuru
3219	20	Kabin Memuru
3217	20	Kabin Memuru
3220	20	Kabin Memuru
3234	38	Kaptan
3235	38	Kaptan
3233	38	Kaptan
3236	38	Kaptan
3234	31	Birinci Subay
3235	31	Birinci Subay
3233	31	Birinci Subay
3236	31	Birinci Subay
3234	78	Kabin Amiri
3235	78	Kabin Amiri
3233	78	Kabin Amiri
3236	78	Kabin Amiri
3234	21	Kabin Memuru
3235	21	Kabin Memuru
3233	21	Kabin Memuru
3236	21	Kabin Memuru
3234	22	Kabin Memuru
3235	22	Kabin Memuru
3233	22	Kabin Memuru
3236	22	Kabin Memuru
3234	23	Kabin Memuru
3235	23	Kabin Memuru
3233	23	Kabin Memuru
3236	23	Kabin Memuru
3250	3	Kaptan
3251	3	Kaptan
3249	3	Kaptan
3252	3	Kaptan
3250	41	Birinci Subay
3251	41	Birinci Subay
3249	41	Birinci Subay
3252	41	Birinci Subay
3250	68	Kabin Amiri
3251	68	Kabin Amiri
3249	68	Kabin Amiri
3252	68	Kabin Amiri
3250	83	Kabin Memuru
3251	83	Kabin Memuru
3249	83	Kabin Memuru
3252	83	Kabin Memuru
3250	84	Kabin Memuru
3251	84	Kabin Memuru
3249	84	Kabin Memuru
3252	84	Kabin Memuru
3250	85	Kabin Memuru
3251	85	Kabin Memuru
3249	85	Kabin Memuru
3252	85	Kabin Memuru
3266	14	Kaptan
3267	14	Kaptan
3265	14	Kaptan
3268	14	Kaptan
3266	27	Birinci Subay
3267	27	Birinci Subay
3265	27	Birinci Subay
3268	27	Birinci Subay
3266	73	Kabin Amiri
3267	73	Kabin Amiri
3265	73	Kabin Amiri
3268	73	Kabin Amiri
3266	86	Kabin Memuru
3267	86	Kabin Memuru
3265	86	Kabin Memuru
3268	86	Kabin Memuru
3266	87	Kabin Memuru
3267	87	Kabin Memuru
3265	87	Kabin Memuru
3268	87	Kabin Memuru
3266	88	Kabin Memuru
3267	88	Kabin Memuru
3265	88	Kabin Memuru
3268	88	Kabin Memuru
3282	28	Kaptan
3283	28	Kaptan
3281	28	Kaptan
3284	28	Kaptan
3282	29	Birinci Subay
3283	29	Birinci Subay
3281	29	Birinci Subay
3284	29	Birinci Subay
3282	81	Kabin Amiri
3283	81	Kabin Amiri
3281	81	Kabin Amiri
3284	81	Kabin Amiri
3282	24	Kabin Memuru
3283	24	Kabin Memuru
3281	24	Kabin Memuru
3284	24	Kabin Memuru
3282	92	Kabin Memuru
3283	92	Kabin Memuru
3281	92	Kabin Memuru
3284	92	Kabin Memuru
3282	93	Kabin Memuru
3283	93	Kabin Memuru
3281	93	Kabin Memuru
3284	93	Kabin Memuru
3649	474	Kabin Amiri
3649	503	Kabin Memuru
3649	504	Kabin Memuru
3649	505	Kabin Memuru
3652	443	Kaptan
3652	16	Birinci Subay
3652	474	Kabin Amiri
3652	503	Kabin Memuru
3652	504	Kabin Memuru
3652	505	Kabin Memuru
1954	444	Kaptan
1954	18	Birinci Subay
1954	475	Kabin Amiri
1954	506	Kabin Memuru
1954	507	Kabin Memuru
1954	508	Kabin Memuru
1954	509	Kabin Memuru
1960	444	Kaptan
1960	18	Birinci Subay
1960	475	Kabin Amiri
1960	506	Kabin Memuru
1960	507	Kabin Memuru
1960	508	Kabin Memuru
1960	509	Kabin Memuru
1969	444	Kaptan
1969	18	Birinci Subay
1969	475	Kabin Amiri
1969	506	Kabin Memuru
1969	507	Kabin Memuru
1969	508	Kabin Memuru
1969	509	Kabin Memuru
1973	444	Kaptan
1973	18	Birinci Subay
1973	475	Kabin Amiri
1973	506	Kabin Memuru
1973	507	Kabin Memuru
1973	508	Kabin Memuru
1973	509	Kabin Memuru
1955	451	Kaptan
1955	462	Birinci Subay
1955	477	Kabin Amiri
1961	451	Kaptan
1961	462	Birinci Subay
1961	477	Kabin Amiri
1970	451	Kaptan
1970	462	Birinci Subay
1970	477	Kabin Amiri
1974	451	Kaptan
1974	462	Birinci Subay
1974	477	Kabin Amiri
3653	14	Kaptan
3653	453	Birinci Subay
3653	478	Kabin Amiri
3653	20	Kabin Memuru
3653	96	Kabin Memuru
3653	98	Kabin Memuru
3653	101	Kabin Memuru
3654	14	Kaptan
3654	453	Birinci Subay
3654	478	Kabin Amiri
3654	20	Kabin Memuru
3654	96	Kabin Memuru
3654	98	Kabin Memuru
3654	101	Kabin Memuru
3656	445	Kaptan
3656	458	Birinci Subay
3656	75	Kabin Amiri
3656	109	Kabin Memuru
3656	110	Kabin Memuru
3656	112	Kabin Memuru
3657	445	Kaptan
3657	458	Birinci Subay
3657	75	Kabin Amiri
3657	109	Kabin Memuru
3657	110	Kabin Memuru
3657	112	Kabin Memuru
3655	445	Kaptan
3655	458	Birinci Subay
3655	75	Kabin Amiri
3655	109	Kabin Memuru
3655	110	Kabin Memuru
3655	112	Kabin Memuru
3658	445	Kaptan
3658	458	Birinci Subay
3658	75	Kabin Amiri
3658	109	Kabin Memuru
3658	110	Kabin Memuru
3658	112	Kabin Memuru
3659	452	Kaptan
3659	463	Birinci Subay
3659	476	Kabin Amiri
3660	452	Kaptan
3660	463	Birinci Subay
3660	476	Kabin Amiri
1958	446	Kaptan
1958	459	Birinci Subay
1958	77	Kabin Amiri
1958	115	Kabin Memuru
1958	480	Kabin Memuru
1958	481	Kabin Memuru
1965	446	Kaptan
1965	459	Birinci Subay
1965	77	Kabin Amiri
1965	115	Kabin Memuru
1965	480	Kabin Memuru
1965	481	Kabin Memuru
1972	447	Kaptan
1972	460	Birinci Subay
1972	79	Kabin Amiri
1972	482	Kabin Memuru
1972	483	Kabin Memuru
1972	488	Kabin Memuru
1980	447	Kaptan
1980	460	Birinci Subay
1980	79	Kabin Amiri
1980	482	Kabin Memuru
1980	483	Kabin Memuru
1980	488	Kabin Memuru
3645	40	Kaptan
3645	27	Birinci Subay
3645	80	Kabin Amiri
3645	22	Kabin Memuru
3645	24	Kabin Memuru
3645	83	Kabin Memuru
3648	40	Kaptan
3648	27	Birinci Subay
3648	80	Kabin Amiri
3648	22	Kabin Memuru
3648	24	Kabin Memuru
3648	83	Kabin Memuru
3646	28	Kaptan
3646	39	Birinci Subay
3646	81	Kabin Amiri
3646	111	Kabin Memuru
3646	84	Kabin Memuru
3646	85	Kabin Memuru
3647	28	Kaptan
3647	39	Birinci Subay
3647	81	Kabin Amiri
3647	111	Kabin Memuru
3647	84	Kabin Memuru
3647	85	Kabin Memuru
3358	455	Birinci Subay
3359	455	Birinci Subay
3374	456	Birinci Subay
3375	456	Birinci Subay
3326	482	Kabin Memuru
3327	482	Kabin Memuru
3533	441	Kaptan
3533	516	Birinci Subay
3533	465	Kabin Amiri
3533	24	Kabin Memuru
3533	83	Kabin Memuru
3533	89	Kabin Memuru
3536	441	Kaptan
3536	516	Birinci Subay
3536	465	Kabin Amiri
3536	24	Kabin Memuru
3536	83	Kabin Memuru
3536	89	Kabin Memuru
3109	34	Kaptan
3110	34	Kaptan
3109	33	Birinci Subay
3110	33	Birinci Subay
3109	70	Kabin Amiri
3110	70	Kabin Amiri
3109	100	Kabin Memuru
3110	100	Kabin Memuru
3109	102	Kabin Memuru
3110	102	Kabin Memuru
3109	103	Kabin Memuru
3110	103	Kabin Memuru
3109	104	Kabin Memuru
3110	104	Kabin Memuru
3125	36	Kaptan
3126	36	Kaptan
3125	31	Birinci Subay
3126	31	Birinci Subay
3125	71	Kabin Amiri
3126	71	Kabin Amiri
3125	105	Kabin Memuru
3126	105	Kabin Memuru
3125	106	Kabin Memuru
3126	106	Kabin Memuru
3125	107	Kabin Memuru
3126	107	Kabin Memuru
3125	108	Kabin Memuru
3126	108	Kabin Memuru
3141	38	Kaptan
3142	38	Kaptan
3141	37	Birinci Subay
3142	37	Birinci Subay
3141	73	Kabin Amiri
3142	73	Kabin Amiri
3141	109	Kabin Memuru
3142	109	Kabin Memuru
3141	110	Kabin Memuru
3142	110	Kabin Memuru
3141	111	Kabin Memuru
3142	111	Kabin Memuru
3141	112	Kabin Memuru
3142	112	Kabin Memuru
3157	32	Kaptan
3158	32	Kaptan
3157	41	Birinci Subay
3158	41	Birinci Subay
3157	74	Kabin Amiri
3158	74	Kabin Amiri
3157	113	Kabin Memuru
3158	113	Kabin Memuru
3157	114	Kabin Memuru
3158	114	Kabin Memuru
3157	115	Kabin Memuru
3158	115	Kabin Memuru
3157	116	Kabin Memuru
3158	116	Kabin Memuru
3173	3	Kaptan
3174	3	Kaptan
3173	29	Birinci Subay
3174	29	Birinci Subay
3173	80	Kabin Amiri
3174	80	Kabin Amiri
3173	117	Kabin Memuru
3174	117	Kabin Memuru
3173	118	Kabin Memuru
3174	118	Kabin Memuru
3173	119	Kabin Memuru
3174	119	Kabin Memuru
3173	120	Kabin Memuru
3174	120	Kabin Memuru
3189	14	Kaptan
3190	14	Kaptan
3189	27	Birinci Subay
3190	27	Birinci Subay
3189	77	Kabin Amiri
3190	77	Kabin Amiri
3189	121	Kabin Memuru
3190	121	Kabin Memuru
3189	122	Kabin Memuru
3190	122	Kabin Memuru
3189	123	Kabin Memuru
3190	123	Kabin Memuru
3189	124	Kabin Memuru
3190	124	Kabin Memuru
3205	30	Kaptan
3206	30	Kaptan
3205	16	Birinci Subay
3206	16	Birinci Subay
3205	75	Kabin Amiri
3206	75	Kabin Amiri
3205	125	Kabin Memuru
3206	125	Kabin Memuru
3205	126	Kabin Memuru
3206	126	Kabin Memuru
3205	127	Kabin Memuru
3206	127	Kabin Memuru
3205	128	Kabin Memuru
3206	128	Kabin Memuru
3221	40	Kaptan
3222	40	Kaptan
3221	29	Birinci Subay
3222	29	Birinci Subay
3221	76	Kabin Amiri
3222	76	Kabin Amiri
3221	129	Kabin Memuru
3222	129	Kabin Memuru
3221	130	Kabin Memuru
3222	130	Kabin Memuru
3221	131	Kabin Memuru
3222	131	Kabin Memuru
3221	132	Kabin Memuru
3222	132	Kabin Memuru
3237	42	Kaptan
3238	42	Kaptan
3237	39	Birinci Subay
3238	39	Birinci Subay
3237	79	Kabin Amiri
3238	79	Kabin Amiri
3237	133	Kabin Memuru
3238	133	Kabin Memuru
3237	134	Kabin Memuru
3238	134	Kabin Memuru
3237	135	Kabin Memuru
3238	135	Kabin Memuru
3237	136	Kabin Memuru
3238	136	Kabin Memuru
3253	44	Kaptan
3254	44	Kaptan
3253	35	Birinci Subay
3254	35	Birinci Subay
3253	72	Kabin Amiri
3254	72	Kabin Amiri
3253	21	Kabin Memuru
3254	21	Kabin Memuru
3253	22	Kabin Memuru
3254	22	Kabin Memuru
3253	23	Kabin Memuru
3254	23	Kabin Memuru
3253	86	Kabin Memuru
3254	86	Kabin Memuru
3269	28	Kaptan
3270	28	Kaptan
3269	31	Birinci Subay
3270	31	Birinci Subay
3269	74	Kabin Amiri
3270	74	Kabin Amiri
3269	20	Kabin Memuru
3270	20	Kabin Memuru
3269	85	Kabin Memuru
3270	85	Kabin Memuru
3269	90	Kabin Memuru
3270	90	Kabin Memuru
3269	91	Kabin Memuru
3270	91	Kabin Memuru
3285	32	Kaptan
3286	32	Kaptan
3285	43	Birinci Subay
3286	43	Birinci Subay
3285	67	Kabin Amiri
3286	67	Kabin Amiri
3285	83	Kabin Memuru
3286	83	Kabin Memuru
3285	84	Kabin Memuru
3286	84	Kabin Memuru
3285	94	Kabin Memuru
3286	94	Kabin Memuru
3285	95	Kabin Memuru
3286	95	Kabin Memuru
3112	54	Kaptan
3113	54	Kaptan
3111	54	Kaptan
3114	54	Kaptan
3112	47	Birinci Subay
3113	47	Birinci Subay
3111	47	Birinci Subay
3114	47	Birinci Subay
3112	69	Kabin Amiri
3113	69	Kabin Amiri
3111	69	Kabin Amiri
3114	69	Kabin Amiri
3112	123	Kabin Memuru
3113	123	Kabin Memuru
3111	123	Kabin Memuru
3114	123	Kabin Memuru
3112	124	Kabin Memuru
3113	124	Kabin Memuru
3111	124	Kabin Memuru
3114	124	Kabin Memuru
3112	125	Kabin Memuru
3113	125	Kabin Memuru
3111	125	Kabin Memuru
3114	125	Kabin Memuru
3128	56	Kaptan
3129	56	Kaptan
3127	56	Kaptan
3130	56	Kaptan
3128	17	Birinci Subay
3129	17	Birinci Subay
3127	17	Birinci Subay
3130	17	Birinci Subay
3128	72	Kabin Amiri
3129	72	Kabin Amiri
3127	72	Kabin Amiri
3130	72	Kabin Amiri
3128	126	Kabin Memuru
3129	126	Kabin Memuru
3127	126	Kabin Memuru
3130	126	Kabin Memuru
3128	127	Kabin Memuru
3129	127	Kabin Memuru
3127	127	Kabin Memuru
3130	127	Kabin Memuru
3128	128	Kabin Memuru
3129	128	Kabin Memuru
3127	128	Kabin Memuru
3130	128	Kabin Memuru
3144	58	Kaptan
3145	58	Kaptan
3143	58	Kaptan
3146	58	Kaptan
3144	49	Birinci Subay
3145	49	Birinci Subay
3143	49	Birinci Subay
3146	49	Birinci Subay
3144	71	Kabin Amiri
3145	71	Kabin Amiri
3143	71	Kabin Amiri
3146	71	Kabin Amiri
3144	131	Kabin Memuru
3145	131	Kabin Memuru
3143	131	Kabin Memuru
3146	131	Kabin Memuru
3144	132	Kabin Memuru
3145	132	Kabin Memuru
3143	132	Kabin Memuru
3146	132	Kabin Memuru
3144	136	Kabin Memuru
3145	136	Kabin Memuru
3143	136	Kabin Memuru
3146	136	Kabin Memuru
3160	60	Kaptan
3161	60	Kaptan
3159	60	Kaptan
3162	60	Kaptan
3160	45	Birinci Subay
3161	45	Birinci Subay
3159	45	Birinci Subay
3162	45	Birinci Subay
3160	73	Kabin Amiri
3161	73	Kabin Amiri
3159	73	Kabin Amiri
3162	73	Kabin Amiri
3160	135	Kabin Memuru
3161	135	Kabin Memuru
3159	135	Kabin Memuru
3162	135	Kabin Memuru
3160	22	Kabin Memuru
3161	22	Kabin Memuru
3159	22	Kabin Memuru
3162	22	Kabin Memuru
3160	23	Kabin Memuru
3161	23	Kabin Memuru
3159	23	Kabin Memuru
3162	23	Kabin Memuru
3176	48	Kaptan
3177	48	Kaptan
3175	48	Kaptan
3178	48	Kaptan
3176	51	Birinci Subay
3177	51	Birinci Subay
3175	51	Birinci Subay
3178	51	Birinci Subay
3176	78	Kabin Amiri
3177	78	Kabin Amiri
3175	78	Kabin Amiri
3178	78	Kabin Amiri
3176	129	Kabin Memuru
3177	129	Kabin Memuru
3175	129	Kabin Memuru
3178	129	Kabin Memuru
3176	130	Kabin Memuru
3177	130	Kabin Memuru
3175	130	Kabin Memuru
3178	130	Kabin Memuru
3176	88	Kabin Memuru
3177	88	Kabin Memuru
3175	88	Kabin Memuru
3178	88	Kabin Memuru
3192	15	Kaptan
3193	15	Kaptan
3191	15	Kaptan
3194	15	Kaptan
3192	53	Birinci Subay
3193	53	Birinci Subay
3191	53	Birinci Subay
3194	53	Birinci Subay
3192	81	Kabin Amiri
3193	81	Kabin Amiri
3191	81	Kabin Amiri
3194	81	Kabin Amiri
3192	133	Kabin Memuru
3193	133	Kabin Memuru
3191	133	Kabin Memuru
3194	133	Kabin Memuru
3192	134	Kabin Memuru
3193	134	Kabin Memuru
3191	134	Kabin Memuru
3194	134	Kabin Memuru
3192	92	Kabin Memuru
3193	92	Kabin Memuru
3191	92	Kabin Memuru
3194	92	Kabin Memuru
3208	46	Kaptan
3209	46	Kaptan
3207	46	Kaptan
3210	46	Kaptan
3208	55	Birinci Subay
3209	55	Birinci Subay
3207	55	Birinci Subay
3210	55	Birinci Subay
3208	74	Kabin Amiri
3209	74	Kabin Amiri
3207	74	Kabin Amiri
3210	74	Kabin Amiri
3208	20	Kabin Memuru
3209	20	Kabin Memuru
3207	20	Kabin Memuru
3210	20	Kabin Memuru
3208	21	Kabin Memuru
3209	21	Kabin Memuru
3207	21	Kabin Memuru
3210	21	Kabin Memuru
3208	84	Kabin Memuru
3209	84	Kabin Memuru
3207	84	Kabin Memuru
3210	84	Kabin Memuru
3224	50	Kaptan
3225	50	Kaptan
3223	50	Kaptan
3226	50	Kaptan
3224	59	Birinci Subay
3225	59	Birinci Subay
3223	59	Birinci Subay
3226	59	Birinci Subay
3224	69	Kabin Amiri
3225	69	Kabin Amiri
3223	69	Kabin Amiri
3226	69	Kabin Amiri
3224	83	Kabin Memuru
3225	83	Kabin Memuru
3223	83	Kabin Memuru
3226	83	Kabin Memuru
3224	85	Kabin Memuru
3225	85	Kabin Memuru
3223	85	Kabin Memuru
3226	85	Kabin Memuru
3224	86	Kabin Memuru
3225	86	Kabin Memuru
3223	86	Kabin Memuru
3226	86	Kabin Memuru
3240	52	Kaptan
3241	52	Kaptan
3239	52	Kaptan
3242	52	Kaptan
3240	17	Birinci Subay
3241	17	Birinci Subay
3239	17	Birinci Subay
3242	17	Birinci Subay
3240	72	Kabin Amiri
3241	72	Kabin Amiri
3239	72	Kabin Amiri
3242	72	Kabin Amiri
3240	87	Kabin Memuru
3241	87	Kabin Memuru
3239	87	Kabin Memuru
3242	87	Kabin Memuru
3240	89	Kabin Memuru
3241	89	Kabin Memuru
3239	89	Kabin Memuru
3242	89	Kabin Memuru
3240	90	Kabin Memuru
3241	90	Kabin Memuru
3239	90	Kabin Memuru
3242	90	Kabin Memuru
3256	54	Kaptan
3257	54	Kaptan
3255	54	Kaptan
3258	54	Kaptan
3256	57	Birinci Subay
3257	57	Birinci Subay
3255	57	Birinci Subay
3258	57	Birinci Subay
3256	76	Kabin Amiri
3257	76	Kabin Amiri
3255	76	Kabin Amiri
3258	76	Kabin Amiri
3256	91	Kabin Memuru
3257	91	Kabin Memuru
3255	91	Kabin Memuru
3258	91	Kabin Memuru
3256	93	Kabin Memuru
3257	93	Kabin Memuru
3255	93	Kabin Memuru
3258	93	Kabin Memuru
3256	94	Kabin Memuru
3257	94	Kabin Memuru
3255	94	Kabin Memuru
3258	94	Kabin Memuru
3272	56	Kaptan
3273	56	Kaptan
3271	56	Kaptan
3274	56	Kaptan
3272	51	Birinci Subay
3273	51	Birinci Subay
3271	51	Birinci Subay
3274	51	Birinci Subay
3272	77	Kabin Amiri
3273	77	Kabin Amiri
3271	77	Kabin Amiri
3274	77	Kabin Amiri
3272	95	Kabin Memuru
3273	95	Kabin Memuru
3271	95	Kabin Memuru
3274	95	Kabin Memuru
3272	96	Kabin Memuru
3273	96	Kabin Memuru
3271	96	Kabin Memuru
3274	96	Kabin Memuru
3272	100	Kabin Memuru
3273	100	Kabin Memuru
3271	100	Kabin Memuru
3274	100	Kabin Memuru
3288	58	Kaptan
3289	58	Kaptan
3287	58	Kaptan
3290	58	Kaptan
3288	45	Birinci Subay
3289	45	Birinci Subay
3287	45	Birinci Subay
3290	45	Birinci Subay
3288	79	Kabin Amiri
3289	79	Kabin Amiri
3287	79	Kabin Amiri
3290	79	Kabin Amiri
3288	97	Kabin Memuru
3289	97	Kabin Memuru
3287	97	Kabin Memuru
3290	97	Kabin Memuru
3288	98	Kabin Memuru
3289	98	Kabin Memuru
3287	98	Kabin Memuru
3290	98	Kabin Memuru
3288	99	Kabin Memuru
3289	99	Kabin Memuru
3287	99	Kabin Memuru
3290	99	Kabin Memuru
3115	66	Kaptan
3116	66	Kaptan
3115	63	Birinci Subay
3116	63	Birinci Subay
3115	74	Kabin Amiri
3116	74	Kabin Amiri
3131	66	Kaptan
3132	66	Kaptan
3131	65	Birinci Subay
3132	65	Birinci Subay
3131	69	Kabin Amiri
3132	69	Kabin Amiri
3147	64	Kaptan
3148	64	Kaptan
3147	61	Birinci Subay
3148	61	Birinci Subay
3147	72	Kabin Amiri
3148	72	Kabin Amiri
3163	66	Kaptan
3164	66	Kaptan
3163	63	Birinci Subay
3164	63	Birinci Subay
3163	75	Kabin Amiri
3164	75	Kabin Amiri
3179	64	Kaptan
3180	64	Kaptan
3179	65	Birinci Subay
3180	65	Birinci Subay
3179	70	Kabin Amiri
3180	70	Kabin Amiri
3195	66	Kaptan
3196	66	Kaptan
3195	61	Birinci Subay
3196	61	Birinci Subay
3195	82	Kabin Amiri
3196	82	Kabin Amiri
3211	64	Kaptan
3212	64	Kaptan
3211	63	Birinci Subay
3212	63	Birinci Subay
3211	4	Kabin Amiri
3212	4	Kabin Amiri
3227	64	Kaptan
3228	64	Kaptan
3227	65	Birinci Subay
3228	65	Birinci Subay
3227	73	Kabin Amiri
3228	73	Kabin Amiri
3243	62	Kaptan
3244	62	Kaptan
3243	61	Birinci Subay
3244	61	Birinci Subay
3243	73	Kabin Amiri
3244	73	Kabin Amiri
3259	66	Kaptan
3260	66	Kaptan
3259	63	Birinci Subay
3260	63	Birinci Subay
3259	77	Kabin Amiri
3260	77	Kabin Amiri
3275	62	Kaptan
3276	62	Kaptan
3275	65	Birinci Subay
3276	65	Birinci Subay
3275	76	Kabin Amiri
3276	76	Kabin Amiri
3291	62	Kaptan
3292	62	Kaptan
3291	61	Birinci Subay
3292	61	Birinci Subay
3291	78	Kabin Amiri
3292	78	Kabin Amiri
1302	466	Kabin Amiri
1302	485	Kabin Memuru
1302	486	Kabin Memuru
1302	487	Kabin Memuru
1304	442	Kaptan
1304	455	Birinci Subay
1304	466	Kabin Amiri
1304	485	Kabin Memuru
1304	486	Kabin Memuru
1304	487	Kabin Memuru
1312	443	Kaptan
1312	456	Birinci Subay
1312	467	Kabin Amiri
1312	488	Kabin Memuru
1312	489	Kabin Memuru
1312	490	Kabin Memuru
1316	443	Kaptan
1316	456	Birinci Subay
1316	467	Kabin Amiri
1316	488	Kabin Memuru
1316	489	Kabin Memuru
1316	490	Kabin Memuru
1293	445	Kaptan
1293	458	Birinci Subay
1293	468	Kabin Amiri
1293	491	Kabin Memuru
1293	492	Kabin Memuru
1293	493	Kabin Memuru
1299	445	Kaptan
1299	458	Birinci Subay
1299	468	Kabin Amiri
1299	491	Kabin Memuru
1299	492	Kabin Memuru
1299	493	Kabin Memuru
1306	445	Kaptan
1306	458	Birinci Subay
1306	468	Kabin Amiri
1306	491	Kabin Memuru
1306	492	Kabin Memuru
1306	493	Kabin Memuru
1308	445	Kaptan
1308	458	Birinci Subay
1308	468	Kabin Amiri
1308	491	Kabin Memuru
1308	492	Kabin Memuru
1308	493	Kabin Memuru
1317	446	Kaptan
1317	459	Birinci Subay
1317	469	Kabin Amiri
1317	494	Kabin Memuru
1317	495	Kabin Memuru
1317	496	Kabin Memuru
1319	446	Kaptan
1319	459	Birinci Subay
1319	469	Kabin Amiri
1319	494	Kabin Memuru
1319	495	Kabin Memuru
1319	496	Kabin Memuru
3298	444	Kaptan
3298	457	Birinci Subay
3298	470	Kabin Amiri
3298	497	Kabin Memuru
3298	498	Kabin Memuru
3298	499	Kabin Memuru
3299	444	Kaptan
3299	457	Birinci Subay
3299	470	Kabin Amiri
3299	497	Kabin Memuru
3299	498	Kabin Memuru
3299	499	Kabin Memuru
3297	36	Kaptan
3297	33	Birinci Subay
3297	471	Kabin Amiri
3297	500	Kabin Memuru
3297	501	Kabin Memuru
3297	502	Kabin Memuru
3300	36	Kaptan
3300	33	Birinci Subay
3300	471	Kabin Amiri
3300	500	Kabin Memuru
3300	501	Kabin Memuru
3300	502	Kabin Memuru
1294	3	Kaptan
1294	35	Birinci Subay
1294	472	Kabin Amiri
1294	503	Kabin Memuru
1294	504	Kabin Memuru
1294	505	Kabin Memuru
1294	506	Kabin Memuru
1300	3	Kaptan
1300	35	Birinci Subay
1300	472	Kabin Amiri
1300	503	Kabin Memuru
1300	504	Kabin Memuru
1300	505	Kabin Memuru
1300	506	Kabin Memuru
1310	3	Kaptan
1310	35	Birinci Subay
1310	472	Kabin Amiri
1310	503	Kabin Memuru
1310	504	Kabin Memuru
1310	505	Kabin Memuru
1310	506	Kabin Memuru
1313	3	Kaptan
1313	35	Birinci Subay
1313	472	Kabin Amiri
1313	503	Kabin Memuru
1313	504	Kabin Memuru
1313	505	Kabin Memuru
1313	506	Kabin Memuru
1295	449	Kaptan
1295	462	Birinci Subay
1295	473	Kabin Amiri
1301	449	Kaptan
1301	462	Birinci Subay
1301	473	Kabin Amiri
1309	449	Kaptan
1309	462	Birinci Subay
1309	473	Kabin Amiri
1314	449	Kaptan
1314	462	Birinci Subay
1314	473	Kabin Amiri
3301	30	Kaptan
3301	37	Birinci Subay
3301	474	Kabin Amiri
3301	507	Kabin Memuru
3301	508	Kabin Memuru
3301	509	Kabin Memuru
3301	104	Kabin Memuru
3302	30	Kaptan
3302	37	Birinci Subay
3302	474	Kabin Amiri
3302	507	Kabin Memuru
3302	508	Kabin Memuru
3302	509	Kabin Memuru
3302	104	Kabin Memuru
3304	447	Kaptan
3304	460	Birinci Subay
3304	475	Kabin Amiri
3304	105	Kabin Memuru
3304	106	Kabin Memuru
3304	107	Kabin Memuru
3305	447	Kaptan
3305	460	Birinci Subay
3305	475	Kabin Amiri
3305	105	Kabin Memuru
3305	106	Kabin Memuru
3305	107	Kabin Memuru
3303	447	Kaptan
3303	460	Birinci Subay
3303	475	Kabin Amiri
3303	105	Kabin Memuru
3303	106	Kabin Memuru
3303	107	Kabin Memuru
3306	447	Kaptan
3306	460	Birinci Subay
3306	475	Kabin Amiri
3306	105	Kabin Memuru
3306	106	Kabin Memuru
3306	107	Kabin Memuru
1298	448	Kaptan
1298	461	Birinci Subay
1298	476	Kabin Amiri
1298	108	Kabin Memuru
1298	120	Kabin Memuru
1298	126	Kabin Memuru
1305	448	Kaptan
1305	461	Birinci Subay
1305	476	Kabin Amiri
1305	108	Kabin Memuru
1305	120	Kabin Memuru
1305	126	Kabin Memuru
1311	46	Kaptan
1311	17	Birinci Subay
1311	477	Kabin Amiri
1311	121	Kabin Memuru
1311	122	Kabin Memuru
1311	123	Kabin Memuru
1320	46	Kaptan
1320	17	Birinci Subay
1320	477	Kabin Amiri
1320	121	Kabin Memuru
1320	122	Kabin Memuru
1320	123	Kabin Memuru
3307	450	Kaptan
3307	463	Birinci Subay
3307	478	Kabin Amiri
3308	450	Kaptan
3308	463	Birinci Subay
3308	478	Kabin Amiri
3294	32	Kaptan
3294	18	Birinci Subay
3294	479	Kabin Amiri
3294	127	Kabin Memuru
3294	128	Kabin Memuru
3294	129	Kabin Memuru
3295	32	Kaptan
3295	18	Birinci Subay
3295	479	Kabin Amiri
3295	127	Kabin Memuru
3295	128	Kabin Memuru
3295	129	Kabin Memuru
1321	440	Kaptan
1321	453	Birinci Subay
1321	80	Kabin Amiri
1321	159	Kabin Memuru
1321	480	Kabin Memuru
1321	481	Kabin Memuru
1326	440	Kaptan
1326	453	Birinci Subay
1326	80	Kabin Amiri
1326	159	Kabin Memuru
1326	480	Kabin Memuru
1326	481	Kabin Memuru
1333	440	Kaptan
1333	453	Birinci Subay
1333	80	Kabin Amiri
1333	159	Kabin Memuru
1333	480	Kabin Memuru
1333	481	Kabin Memuru
1337	440	Kaptan
1337	453	Birinci Subay
1337	80	Kabin Amiri
1337	159	Kabin Memuru
1337	480	Kabin Memuru
1337	481	Kabin Memuru
1345	441	Kaptan
1345	454	Birinci Subay
1345	75	Kabin Amiri
1345	482	Kabin Memuru
1345	483	Kabin Memuru
1345	484	Kabin Memuru
1348	441	Kaptan
1348	454	Birinci Subay
1348	75	Kabin Amiri
1348	482	Kabin Memuru
1348	483	Kabin Memuru
1348	484	Kabin Memuru
1322	442	Kaptan
1322	455	Birinci Subay
1322	464	Kabin Amiri
1322	485	Kabin Memuru
1322	486	Kabin Memuru
1322	487	Kabin Memuru
1327	442	Kaptan
1327	455	Birinci Subay
1327	464	Kabin Amiri
1327	485	Kabin Memuru
1327	486	Kabin Memuru
1327	487	Kabin Memuru
1332	442	Kaptan
1332	455	Birinci Subay
1332	464	Kabin Amiri
1332	485	Kabin Memuru
1332	486	Kabin Memuru
1332	487	Kabin Memuru
1334	442	Kaptan
1334	455	Birinci Subay
1334	464	Kabin Amiri
1334	485	Kabin Memuru
1334	486	Kabin Memuru
1334	487	Kabin Memuru
1341	443	Kaptan
1341	456	Birinci Subay
1341	465	Kabin Amiri
1341	488	Kabin Memuru
1341	489	Kabin Memuru
1341	490	Kabin Memuru
1346	443	Kaptan
1346	456	Birinci Subay
1346	465	Kabin Amiri
1346	488	Kabin Memuru
1346	489	Kabin Memuru
1346	490	Kabin Memuru
1323	48	Kaptan
1323	49	Birinci Subay
1323	466	Kabin Amiri
1323	491	Kabin Memuru
1323	492	Kabin Memuru
1323	493	Kabin Memuru
1329	48	Kaptan
1329	49	Birinci Subay
1329	466	Kabin Amiri
1329	491	Kabin Memuru
1329	492	Kabin Memuru
1329	493	Kabin Memuru
1335	48	Kaptan
1335	49	Birinci Subay
1335	466	Kabin Amiri
1335	491	Kabin Memuru
1335	492	Kabin Memuru
1335	493	Kabin Memuru
1338	48	Kaptan
1338	49	Birinci Subay
1338	466	Kabin Amiri
1338	491	Kabin Memuru
1338	492	Kabin Memuru
1338	493	Kabin Memuru
1347	445	Kaptan
1347	458	Birinci Subay
1347	467	Kabin Amiri
1347	494	Kabin Memuru
1347	495	Kabin Memuru
1347	496	Kabin Memuru
1349	445	Kaptan
1349	458	Birinci Subay
1349	467	Kabin Amiri
1349	494	Kabin Memuru
1349	495	Kabin Memuru
1349	496	Kabin Memuru
3314	444	Kaptan
3314	457	Birinci Subay
3314	468	Kabin Amiri
3314	497	Kabin Memuru
3314	498	Kabin Memuru
3314	499	Kabin Memuru
3315	444	Kaptan
3315	457	Birinci Subay
3315	468	Kabin Amiri
3315	497	Kabin Memuru
3315	498	Kabin Memuru
3315	499	Kabin Memuru
3313	34	Kaptan
3313	33	Birinci Subay
3313	469	Kabin Amiri
3313	500	Kabin Memuru
3313	501	Kabin Memuru
3313	502	Kabin Memuru
3316	34	Kaptan
3316	33	Birinci Subay
3316	469	Kabin Amiri
3316	500	Kabin Memuru
3316	501	Kabin Memuru
3316	502	Kabin Memuru
1324	14	Kaptan
1324	16	Birinci Subay
1324	470	Kabin Amiri
1324	503	Kabin Memuru
1324	504	Kabin Memuru
1324	505	Kabin Memuru
1324	506	Kabin Memuru
1330	14	Kaptan
1330	16	Birinci Subay
1330	470	Kabin Amiri
1330	503	Kabin Memuru
1330	504	Kabin Memuru
1330	505	Kabin Memuru
1330	506	Kabin Memuru
1339	14	Kaptan
1339	16	Birinci Subay
1339	470	Kabin Amiri
1339	503	Kabin Memuru
1339	504	Kabin Memuru
1339	505	Kabin Memuru
1339	506	Kabin Memuru
1343	14	Kaptan
1343	16	Birinci Subay
1343	470	Kabin Amiri
1343	503	Kabin Memuru
1343	504	Kabin Memuru
1343	505	Kabin Memuru
1343	506	Kabin Memuru
1325	451	Kaptan
1325	463	Birinci Subay
1325	472	Kabin Amiri
1331	451	Kaptan
1331	463	Birinci Subay
1331	472	Kabin Amiri
1340	451	Kaptan
1340	463	Birinci Subay
1340	472	Kabin Amiri
1344	451	Kaptan
1344	463	Birinci Subay
1344	472	Kabin Amiri
3317	28	Kaptan
3317	27	Birinci Subay
3317	474	Kabin Amiri
3317	507	Kabin Memuru
3317	508	Kabin Memuru
3317	509	Kabin Memuru
3317	133	Kabin Memuru
3318	28	Kaptan
3318	27	Birinci Subay
3318	474	Kabin Amiri
3318	507	Kabin Memuru
3318	508	Kabin Memuru
3318	509	Kabin Memuru
3318	133	Kabin Memuru
3320	447	Kaptan
3320	460	Birinci Subay
3320	475	Kabin Amiri
3320	134	Kabin Memuru
3320	20	Kabin Memuru
3320	22	Kabin Memuru
3321	447	Kaptan
3321	460	Birinci Subay
3321	475	Kabin Amiri
3321	134	Kabin Memuru
3321	20	Kabin Memuru
3321	22	Kabin Memuru
3319	447	Kaptan
3319	460	Birinci Subay
3319	475	Kabin Amiri
3319	134	Kabin Memuru
3319	20	Kabin Memuru
3319	22	Kabin Memuru
3322	447	Kaptan
3322	460	Birinci Subay
3322	475	Kabin Amiri
3322	134	Kabin Memuru
3322	20	Kabin Memuru
3322	22	Kabin Memuru
1328	448	Kaptan
1328	461	Birinci Subay
1328	473	Kabin Amiri
1328	23	Kabin Memuru
1328	87	Kabin Memuru
1328	88	Kabin Memuru
1336	448	Kaptan
1336	461	Birinci Subay
1336	473	Kabin Amiri
1336	23	Kabin Memuru
1336	87	Kabin Memuru
1336	88	Kabin Memuru
1342	446	Kaptan
1342	459	Birinci Subay
1342	471	Kabin Amiri
1342	92	Kabin Memuru
1342	96	Kabin Memuru
1342	101	Kabin Memuru
1350	446	Kaptan
1350	459	Birinci Subay
1350	471	Kabin Amiri
1350	92	Kabin Memuru
1350	96	Kabin Memuru
1350	101	Kabin Memuru
3309	30	Kaptan
3309	29	Birinci Subay
3309	476	Kabin Amiri
3309	109	Kabin Memuru
3309	110	Kabin Memuru
3309	111	Kabin Memuru
3312	30	Kaptan
3312	29	Birinci Subay
3312	476	Kabin Amiri
3312	109	Kabin Memuru
3312	110	Kabin Memuru
3312	111	Kabin Memuru
3310	36	Kaptan
3310	18	Birinci Subay
3310	477	Kabin Amiri
3310	112	Kabin Memuru
3310	115	Kabin Memuru
3310	116	Kabin Memuru
3311	36	Kaptan
3311	18	Birinci Subay
3311	477	Kabin Amiri
3311	112	Kabin Memuru
3311	115	Kabin Memuru
3311	116	Kabin Memuru
3323	452	Kaptan
3323	462	Birinci Subay
3323	478	Kabin Amiri
3324	452	Kaptan
3324	462	Birinci Subay
3324	478	Kabin Amiri
1351	440	Kaptan
1351	453	Birinci Subay
1351	80	Kabin Amiri
1351	124	Kabin Memuru
1351	125	Kabin Memuru
1351	130	Kabin Memuru
1356	440	Kaptan
1356	453	Birinci Subay
1356	80	Kabin Amiri
1356	124	Kabin Memuru
1356	125	Kabin Memuru
1356	130	Kabin Memuru
1363	440	Kaptan
1363	453	Birinci Subay
1363	80	Kabin Amiri
1363	124	Kabin Memuru
1363	125	Kabin Memuru
1363	130	Kabin Memuru
1367	440	Kaptan
1367	453	Birinci Subay
1367	80	Kabin Amiri
1367	124	Kabin Memuru
1367	125	Kabin Memuru
1367	130	Kabin Memuru
1375	441	Kaptan
1375	454	Birinci Subay
1375	75	Kabin Amiri
1375	131	Kabin Memuru
1375	132	Kabin Memuru
1375	135	Kabin Memuru
1378	441	Kaptan
1378	454	Birinci Subay
1378	75	Kabin Amiri
1378	131	Kabin Memuru
1378	132	Kabin Memuru
1378	135	Kabin Memuru
1352	442	Kaptan
1352	455	Birinci Subay
1352	136	Kabin Memuru
1352	159	Kabin Memuru
1352	480	Kabin Memuru
1357	442	Kaptan
1357	455	Birinci Subay
1357	136	Kabin Memuru
1357	159	Kabin Memuru
1357	480	Kabin Memuru
1362	442	Kaptan
1362	455	Birinci Subay
1362	136	Kabin Memuru
1362	159	Kabin Memuru
1362	480	Kabin Memuru
1364	442	Kaptan
1364	455	Birinci Subay
1364	136	Kabin Memuru
1364	159	Kabin Memuru
1364	480	Kabin Memuru
1372	443	Kaptan
1372	456	Birinci Subay
1372	74	Kabin Amiri
1372	481	Kabin Memuru
1376	443	Kaptan
1376	456	Birinci Subay
1376	74	Kabin Amiri
1376	481	Kabin Memuru
1353	50	Kaptan
1353	53	Birinci Subay
1353	464	Kabin Amiri
1353	485	Kabin Memuru
1353	486	Kabin Memuru
1353	487	Kabin Memuru
1359	50	Kaptan
1359	53	Birinci Subay
1359	464	Kabin Amiri
1359	485	Kabin Memuru
1359	486	Kabin Memuru
1359	487	Kabin Memuru
1366	50	Kaptan
1366	53	Birinci Subay
1366	464	Kabin Amiri
1366	485	Kabin Memuru
1366	486	Kabin Memuru
1366	487	Kabin Memuru
1368	50	Kaptan
1368	53	Birinci Subay
1368	464	Kabin Amiri
1368	485	Kabin Memuru
1368	486	Kabin Memuru
1368	487	Kabin Memuru
1377	46	Kaptan
1377	55	Birinci Subay
1377	465	Kabin Amiri
1377	484	Kabin Memuru
1377	488	Kabin Memuru
1377	489	Kabin Memuru
1379	46	Kaptan
1379	55	Birinci Subay
1379	465	Kabin Amiri
1379	484	Kabin Memuru
1379	488	Kabin Memuru
1379	489	Kabin Memuru
3330	444	Kaptan
3330	457	Birinci Subay
3330	466	Kabin Amiri
3330	491	Kabin Memuru
3330	492	Kabin Memuru
3330	493	Kabin Memuru
3331	444	Kaptan
3331	457	Birinci Subay
3331	466	Kabin Amiri
3331	491	Kabin Memuru
3331	492	Kabin Memuru
3331	493	Kabin Memuru
3329	38	Kaptan
3329	33	Birinci Subay
3329	467	Kabin Amiri
3329	490	Kabin Memuru
3329	494	Kabin Memuru
3329	495	Kabin Memuru
3332	38	Kaptan
3332	33	Birinci Subay
3332	467	Kabin Amiri
3332	490	Kabin Memuru
3332	494	Kabin Memuru
3332	495	Kabin Memuru
1354	40	Kaptan
1354	37	Birinci Subay
1354	468	Kabin Amiri
1354	497	Kabin Memuru
1354	498	Kabin Memuru
1354	499	Kabin Memuru
1354	503	Kabin Memuru
1360	40	Kaptan
1360	37	Birinci Subay
1360	468	Kabin Amiri
1360	497	Kabin Memuru
1360	498	Kabin Memuru
1360	499	Kabin Memuru
1360	503	Kabin Memuru
1369	40	Kaptan
1369	37	Birinci Subay
1369	468	Kabin Amiri
1369	497	Kabin Memuru
1369	498	Kabin Memuru
1369	499	Kabin Memuru
1369	503	Kabin Memuru
1373	40	Kaptan
1373	37	Birinci Subay
1373	468	Kabin Amiri
1373	497	Kabin Memuru
1373	498	Kabin Memuru
1373	499	Kabin Memuru
1373	503	Kabin Memuru
1355	64	Kaptan
1355	63	Birinci Subay
1355	470	Kabin Amiri
1361	64	Kaptan
1361	63	Birinci Subay
1361	470	Kabin Amiri
1370	64	Kaptan
1370	63	Birinci Subay
1370	470	Kabin Amiri
1374	64	Kaptan
1374	63	Birinci Subay
1374	470	Kabin Amiri
3333	42	Kaptan
3333	39	Birinci Subay
3333	473	Kabin Amiri
3333	504	Kabin Memuru
3333	505	Kabin Memuru
3333	506	Kabin Memuru
3333	507	Kabin Memuru
3334	42	Kaptan
3334	39	Birinci Subay
3334	473	Kabin Amiri
3334	504	Kabin Memuru
3334	505	Kabin Memuru
3334	506	Kabin Memuru
3334	507	Kabin Memuru
3336	48	Kaptan
3336	47	Birinci Subay
3336	474	Kabin Amiri
3336	508	Kabin Memuru
3336	509	Kabin Memuru
3336	20	Kabin Memuru
3337	48	Kaptan
3337	47	Birinci Subay
3337	474	Kabin Amiri
3337	508	Kabin Memuru
3337	509	Kabin Memuru
3337	20	Kabin Memuru
3335	48	Kaptan
3335	47	Birinci Subay
3335	474	Kabin Amiri
3335	508	Kabin Memuru
3335	509	Kabin Memuru
3335	20	Kabin Memuru
3338	48	Kaptan
3338	47	Birinci Subay
3338	474	Kabin Amiri
3338	508	Kabin Memuru
3338	509	Kabin Memuru
3338	20	Kabin Memuru
3339	449	Kaptan
3339	462	Birinci Subay
3339	472	Kabin Amiri
3340	449	Kaptan
3340	462	Birinci Subay
3340	472	Kabin Amiri
1358	52	Kaptan
1358	49	Birinci Subay
1358	475	Kabin Amiri
1358	83	Kabin Memuru
1358	84	Kabin Memuru
1358	85	Kabin Memuru
1365	52	Kaptan
1365	49	Birinci Subay
1365	475	Kabin Amiri
1365	83	Kabin Memuru
1365	84	Kabin Memuru
1365	85	Kabin Memuru
1371	56	Kaptan
1371	501	Kabin Memuru
1380	56	Kaptan
1380	501	Kabin Memuru
3325	44	Kaptan
3325	43	Birinci Subay
3325	476	Kabin Amiri
3325	88	Kabin Memuru
3325	90	Kabin Memuru
3325	91	Kabin Memuru
3328	44	Kaptan
3328	43	Birinci Subay
3328	476	Kabin Amiri
3328	88	Kabin Memuru
3328	90	Kabin Memuru
3328	91	Kabin Memuru
3326	3	Kaptan
3326	16	Birinci Subay
3326	471	Kabin Amiri
3326	502	Kabin Memuru
3326	92	Kabin Memuru
3327	3	Kaptan
3327	16	Birinci Subay
3327	471	Kabin Amiri
3327	502	Kabin Memuru
3327	92	Kabin Memuru
1381	14	Kaptan
1381	27	Birinci Subay
1381	73	Kabin Amiri
1381	89	Kabin Memuru
1381	94	Kabin Memuru
1381	97	Kabin Memuru
1386	14	Kaptan
1386	27	Birinci Subay
1386	73	Kabin Amiri
1386	89	Kabin Memuru
1386	94	Kabin Memuru
1386	97	Kabin Memuru
1393	14	Kaptan
1393	27	Birinci Subay
1393	73	Kabin Amiri
1393	89	Kabin Memuru
1393	94	Kabin Memuru
1393	97	Kabin Memuru
1397	14	Kaptan
1397	27	Birinci Subay
1397	73	Kabin Amiri
1397	89	Kabin Memuru
1397	94	Kabin Memuru
1397	97	Kabin Memuru
1405	30	Kaptan
1405	29	Birinci Subay
1405	75	Kabin Amiri
1405	99	Kabin Memuru
1405	100	Kabin Memuru
1405	102	Kabin Memuru
1408	30	Kaptan
1408	29	Birinci Subay
1408	75	Kabin Amiri
1408	99	Kabin Memuru
1408	100	Kabin Memuru
1408	102	Kabin Memuru
1382	34	Kaptan
1382	31	Birinci Subay
1382	76	Kabin Amiri
1382	103	Kabin Memuru
1382	104	Kabin Memuru
1382	117	Kabin Memuru
1387	34	Kaptan
1387	31	Birinci Subay
1387	76	Kabin Amiri
1387	103	Kabin Memuru
1387	104	Kabin Memuru
1387	117	Kabin Memuru
1392	34	Kaptan
1392	31	Birinci Subay
1392	76	Kabin Amiri
1392	103	Kabin Memuru
1392	104	Kabin Memuru
1392	117	Kabin Memuru
1394	34	Kaptan
1394	31	Birinci Subay
1394	76	Kabin Amiri
1394	103	Kabin Memuru
1394	104	Kabin Memuru
1394	117	Kabin Memuru
1402	36	Kaptan
1402	35	Birinci Subay
1402	77	Kabin Amiri
1402	118	Kabin Memuru
1402	119	Kabin Memuru
1402	120	Kabin Memuru
1406	36	Kaptan
1406	35	Birinci Subay
1406	77	Kabin Amiri
1406	118	Kabin Memuru
1406	119	Kabin Memuru
1406	120	Kabin Memuru
1383	60	Kaptan
1383	57	Birinci Subay
1383	78	Kabin Amiri
1383	126	Kabin Memuru
1383	127	Kabin Memuru
1383	128	Kabin Memuru
1389	60	Kaptan
1389	57	Birinci Subay
1389	78	Kabin Amiri
1389	126	Kabin Memuru
1389	127	Kabin Memuru
1389	128	Kabin Memuru
1396	60	Kaptan
1396	57	Birinci Subay
1396	78	Kabin Amiri
1396	126	Kabin Memuru
1396	127	Kabin Memuru
1396	128	Kabin Memuru
1398	60	Kaptan
1398	57	Birinci Subay
1398	78	Kabin Amiri
1398	126	Kabin Memuru
1398	127	Kabin Memuru
1398	128	Kabin Memuru
1407	50	Kaptan
1407	55	Birinci Subay
1407	79	Kabin Amiri
1407	129	Kabin Memuru
1407	130	Kabin Memuru
1407	131	Kabin Memuru
1409	50	Kaptan
1409	55	Birinci Subay
1409	79	Kabin Amiri
1409	129	Kabin Memuru
1409	130	Kabin Memuru
1409	131	Kabin Memuru
3346	440	Kaptan
3346	41	Birinci Subay
3346	80	Kabin Amiri
3346	133	Kabin Memuru
3346	134	Kabin Memuru
3346	136	Kabin Memuru
3347	440	Kaptan
3347	41	Birinci Subay
3347	80	Kabin Amiri
3347	133	Kabin Memuru
3347	134	Kabin Memuru
3347	136	Kabin Memuru
3345	38	Kaptan
3345	37	Birinci Subay
3345	477	Kabin Amiri
3345	135	Kabin Memuru
3345	22	Kabin Memuru
3345	23	Kabin Memuru
3348	38	Kaptan
3348	37	Birinci Subay
3348	477	Kabin Amiri
3348	135	Kabin Memuru
3348	22	Kabin Memuru
3348	23	Kabin Memuru
1384	40	Kaptan
1384	39	Birinci Subay
1384	478	Kabin Amiri
1384	24	Kabin Memuru
1384	87	Kabin Memuru
1384	90	Kabin Memuru
1384	95	Kabin Memuru
1390	40	Kaptan
1390	39	Birinci Subay
1390	478	Kabin Amiri
1390	24	Kabin Memuru
1390	87	Kabin Memuru
1390	90	Kabin Memuru
1390	95	Kabin Memuru
1399	40	Kaptan
1399	39	Birinci Subay
1399	478	Kabin Amiri
1399	24	Kabin Memuru
1399	87	Kabin Memuru
1399	90	Kabin Memuru
1399	95	Kabin Memuru
1403	40	Kaptan
1403	39	Birinci Subay
1403	478	Kabin Amiri
1403	24	Kabin Memuru
1403	87	Kabin Memuru
1403	90	Kabin Memuru
1403	95	Kabin Memuru
1385	450	Kaptan
1385	17	Birinci Subay
1385	479	Kabin Amiri
1391	450	Kaptan
1391	17	Birinci Subay
1391	479	Kabin Amiri
1400	450	Kaptan
1400	17	Birinci Subay
1400	479	Kabin Amiri
1404	450	Kaptan
1404	17	Birinci Subay
1404	479	Kabin Amiri
3349	42	Kaptan
3349	453	Birinci Subay
3349	4	Kabin Amiri
3349	96	Kabin Memuru
3349	101	Kabin Memuru
3349	105	Kabin Memuru
3349	106	Kabin Memuru
3350	42	Kaptan
3350	453	Birinci Subay
3350	4	Kabin Amiri
3350	96	Kabin Memuru
3350	101	Kabin Memuru
3350	105	Kabin Memuru
3350	106	Kabin Memuru
3352	52	Kaptan
3352	59	Birinci Subay
3352	19	Kabin Amiri
3352	107	Kabin Memuru
3352	108	Kabin Memuru
3352	109	Kabin Memuru
3353	52	Kaptan
3353	59	Birinci Subay
3353	19	Kabin Amiri
3353	107	Kabin Memuru
3353	108	Kabin Memuru
3353	109	Kabin Memuru
3351	52	Kaptan
3351	59	Birinci Subay
3351	19	Kabin Amiri
3351	107	Kabin Memuru
3351	108	Kabin Memuru
3351	109	Kabin Memuru
3354	52	Kaptan
3354	59	Birinci Subay
3354	19	Kabin Amiri
3354	107	Kabin Memuru
3354	108	Kabin Memuru
3354	109	Kabin Memuru
1388	54	Kaptan
1388	53	Birinci Subay
1388	67	Kabin Amiri
1388	110	Kabin Memuru
1388	113	Kabin Memuru
1388	114	Kabin Memuru
1395	54	Kaptan
1395	53	Birinci Subay
1395	67	Kabin Amiri
1395	110	Kabin Memuru
1395	113	Kabin Memuru
1395	114	Kabin Memuru
1401	58	Kaptan
1401	458	Birinci Subay
1401	68	Kabin Amiri
1401	92	Kabin Memuru
1401	93	Kabin Memuru
1401	115	Kabin Memuru
1410	58	Kaptan
1410	458	Birinci Subay
1410	68	Kabin Amiri
1410	92	Kabin Memuru
1410	93	Kabin Memuru
1410	115	Kabin Memuru
3355	451	Kaptan
3355	61	Birinci Subay
3355	69	Kabin Amiri
3356	451	Kaptan
3356	61	Birinci Subay
3356	69	Kabin Amiri
3341	442	Kaptan
3341	455	Birinci Subay
3341	70	Kabin Amiri
3341	116	Kabin Memuru
3341	121	Kabin Memuru
3341	122	Kabin Memuru
3344	442	Kaptan
3344	455	Birinci Subay
3344	70	Kabin Amiri
3344	116	Kabin Memuru
3344	121	Kabin Memuru
3344	122	Kabin Memuru
3342	441	Kaptan
3342	454	Birinci Subay
3342	71	Kabin Amiri
3342	123	Kabin Memuru
3342	124	Kabin Memuru
3342	125	Kabin Memuru
3343	441	Kaptan
3343	454	Birinci Subay
3343	71	Kabin Amiri
3343	123	Kabin Memuru
3343	124	Kabin Memuru
3343	125	Kabin Memuru
1411	28	Kaptan
1411	31	Birinci Subay
1411	72	Kabin Amiri
1411	89	Kabin Memuru
1411	94	Kabin Memuru
1411	103	Kabin Memuru
1416	28	Kaptan
1416	31	Birinci Subay
1416	72	Kabin Amiri
1416	89	Kabin Memuru
1416	94	Kabin Memuru
1416	103	Kabin Memuru
1423	28	Kaptan
1423	31	Birinci Subay
1423	72	Kabin Amiri
1423	89	Kabin Memuru
1423	94	Kabin Memuru
1423	103	Kabin Memuru
1427	28	Kaptan
1427	31	Birinci Subay
1427	72	Kabin Amiri
1427	89	Kabin Memuru
1427	94	Kabin Memuru
1427	103	Kabin Memuru
1435	30	Kaptan
1435	29	Birinci Subay
1435	76	Kabin Amiri
1435	100	Kabin Memuru
1435	102	Kabin Memuru
1435	104	Kabin Memuru
1438	30	Kaptan
1438	29	Birinci Subay
1438	76	Kabin Amiri
1438	100	Kabin Memuru
1438	102	Kabin Memuru
1438	104	Kabin Memuru
1412	32	Kaptan
1412	33	Birinci Subay
1412	78	Kabin Amiri
1412	132	Kabin Memuru
1412	133	Kabin Memuru
1412	134	Kabin Memuru
1417	32	Kaptan
1417	33	Birinci Subay
1417	78	Kabin Amiri
1417	132	Kabin Memuru
1417	133	Kabin Memuru
1417	134	Kabin Memuru
1422	32	Kaptan
1422	33	Birinci Subay
1422	78	Kabin Amiri
1422	132	Kabin Memuru
1422	133	Kabin Memuru
1422	134	Kabin Memuru
1424	32	Kaptan
1424	33	Birinci Subay
1424	78	Kabin Amiri
1424	132	Kabin Memuru
1424	133	Kabin Memuru
1424	134	Kabin Memuru
1431	38	Kaptan
1431	35	Birinci Subay
1431	77	Kabin Amiri
1431	135	Kabin Memuru
1431	136	Kabin Memuru
1436	38	Kaptan
1436	35	Birinci Subay
1436	77	Kabin Amiri
1436	135	Kabin Memuru
1436	136	Kabin Memuru
1413	46	Kaptan
1413	57	Birinci Subay
1413	81	Kabin Amiri
1413	83	Kabin Memuru
1413	84	Kabin Memuru
1413	85	Kabin Memuru
1419	46	Kaptan
1419	57	Birinci Subay
1419	81	Kabin Amiri
1419	83	Kabin Memuru
1419	84	Kabin Memuru
1419	85	Kabin Memuru
1425	46	Kaptan
1425	57	Birinci Subay
1425	81	Kabin Amiri
1425	83	Kabin Memuru
1425	84	Kabin Memuru
1425	85	Kabin Memuru
1428	46	Kaptan
1428	57	Birinci Subay
1428	81	Kabin Amiri
1428	83	Kabin Memuru
1428	84	Kabin Memuru
1428	85	Kabin Memuru
1437	54	Kaptan
1437	59	Birinci Subay
1437	79	Kabin Amiri
1437	22	Kabin Memuru
1437	23	Kabin Memuru
1437	24	Kabin Memuru
1439	54	Kaptan
1439	59	Birinci Subay
1439	79	Kabin Amiri
1439	22	Kabin Memuru
1439	23	Kabin Memuru
1439	24	Kabin Memuru
3362	44	Kaptan
3362	41	Birinci Subay
3362	82	Kabin Amiri
3362	91	Kabin Memuru
3362	97	Kabin Memuru
3362	108	Kabin Memuru
3363	44	Kaptan
3363	41	Birinci Subay
3363	82	Kabin Amiri
3363	91	Kabin Memuru
3363	97	Kabin Memuru
3363	108	Kabin Memuru
3361	40	Kaptan
3361	39	Birinci Subay
3361	4	Kabin Amiri
3361	95	Kabin Memuru
3361	96	Kabin Memuru
3361	99	Kabin Memuru
3364	40	Kaptan
3364	39	Birinci Subay
3364	4	Kabin Amiri
3364	95	Kabin Memuru
3364	96	Kabin Memuru
3364	99	Kabin Memuru
1414	42	Kaptan
1414	43	Birinci Subay
1414	19	Kabin Amiri
1414	101	Kabin Memuru
1414	105	Kabin Memuru
1414	106	Kabin Memuru
1414	109	Kabin Memuru
1420	42	Kaptan
1420	43	Birinci Subay
1420	19	Kabin Amiri
1420	101	Kabin Memuru
1420	105	Kabin Memuru
1420	106	Kabin Memuru
1420	109	Kabin Memuru
1430	42	Kaptan
1430	43	Birinci Subay
1430	19	Kabin Amiri
1430	101	Kabin Memuru
1430	105	Kabin Memuru
1430	106	Kabin Memuru
1430	109	Kabin Memuru
1433	42	Kaptan
1433	43	Birinci Subay
1433	19	Kabin Amiri
1433	101	Kabin Memuru
1433	105	Kabin Memuru
1433	106	Kabin Memuru
1433	109	Kabin Memuru
1415	66	Kaptan
1415	61	Birinci Subay
1415	67	Kabin Amiri
1421	66	Kaptan
1421	61	Birinci Subay
1421	67	Kabin Amiri
1429	66	Kaptan
1429	61	Birinci Subay
1429	67	Kabin Amiri
1434	66	Kaptan
1434	61	Birinci Subay
1434	67	Kabin Amiri
3365	443	Kaptan
3365	456	Birinci Subay
3365	69	Kabin Amiri
3365	110	Kabin Memuru
3365	111	Kabin Memuru
3365	112	Kabin Memuru
3365	113	Kabin Memuru
3366	443	Kaptan
3366	456	Birinci Subay
3366	69	Kabin Amiri
3366	110	Kabin Memuru
3366	111	Kabin Memuru
3366	112	Kabin Memuru
3366	113	Kabin Memuru
3368	56	Kaptan
3368	45	Birinci Subay
3368	70	Kabin Amiri
3368	114	Kabin Memuru
3368	117	Kabin Memuru
3368	121	Kabin Memuru
3369	56	Kaptan
3369	45	Birinci Subay
3369	70	Kabin Amiri
3369	114	Kabin Memuru
3369	117	Kabin Memuru
3369	121	Kabin Memuru
3367	56	Kaptan
3367	45	Birinci Subay
3367	70	Kabin Amiri
3367	114	Kabin Memuru
3367	117	Kabin Memuru
3367	121	Kabin Memuru
3370	56	Kaptan
3370	45	Birinci Subay
3370	70	Kabin Amiri
3370	114	Kabin Memuru
3370	117	Kabin Memuru
3370	121	Kabin Memuru
1418	60	Kaptan
1418	17	Birinci Subay
1418	73	Kabin Amiri
1418	122	Kabin Memuru
1418	126	Kabin Memuru
1418	127	Kabin Memuru
1426	60	Kaptan
1426	17	Birinci Subay
1426	73	Kabin Amiri
1426	122	Kabin Memuru
1426	126	Kabin Memuru
1426	127	Kabin Memuru
1432	445	Kaptan
1432	55	Birinci Subay
1432	68	Kabin Amiri
1432	93	Kabin Memuru
1432	118	Kabin Memuru
1432	119	Kabin Memuru
1440	445	Kaptan
1440	55	Birinci Subay
1440	68	Kabin Amiri
1440	93	Kabin Memuru
1440	118	Kabin Memuru
1440	119	Kabin Memuru
3357	444	Kaptan
3357	457	Birinci Subay
3357	74	Kabin Amiri
3357	128	Kabin Memuru
3357	159	Kabin Memuru
3357	480	Kabin Memuru
3360	444	Kaptan
3360	457	Birinci Subay
3360	74	Kabin Amiri
3360	128	Kabin Memuru
3360	159	Kabin Memuru
3360	480	Kabin Memuru
3358	3	Kaptan
3358	71	Kabin Amiri
3358	120	Kabin Memuru
3358	123	Kabin Memuru
3358	124	Kabin Memuru
3359	3	Kaptan
3359	71	Kabin Amiri
3359	120	Kabin Memuru
3359	123	Kabin Memuru
3359	124	Kabin Memuru
3371	452	Kaptan
3371	63	Birinci Subay
3371	80	Kabin Amiri
3372	452	Kaptan
3372	63	Birinci Subay
3372	80	Kabin Amiri
1441	14	Kaptan
1441	18	Birinci Subay
1441	72	Kabin Amiri
1441	89	Kabin Memuru
1441	83	Kabin Memuru
1441	84	Kabin Memuru
1446	14	Kaptan
1446	18	Birinci Subay
1446	72	Kabin Amiri
1446	89	Kabin Memuru
1446	83	Kabin Memuru
1446	84	Kabin Memuru
1453	14	Kaptan
1453	18	Birinci Subay
1453	72	Kabin Amiri
1453	89	Kabin Memuru
1453	83	Kabin Memuru
1453	84	Kabin Memuru
1457	14	Kaptan
1457	18	Birinci Subay
1457	72	Kabin Amiri
1457	89	Kabin Memuru
1457	83	Kabin Memuru
1457	84	Kabin Memuru
1465	28	Kaptan
1465	27	Birinci Subay
1465	76	Kabin Amiri
1465	100	Kabin Memuru
1465	20	Kabin Memuru
1465	22	Kabin Memuru
1468	28	Kaptan
1468	27	Birinci Subay
1468	76	Kabin Amiri
1468	100	Kabin Memuru
1468	20	Kabin Memuru
1468	22	Kabin Memuru
1442	32	Kaptan
1442	31	Birinci Subay
1442	81	Kabin Amiri
1442	85	Kabin Memuru
1442	87	Kabin Memuru
1442	88	Kabin Memuru
1447	32	Kaptan
1447	31	Birinci Subay
1447	81	Kabin Amiri
1447	85	Kabin Memuru
1447	87	Kabin Memuru
1447	88	Kabin Memuru
1452	32	Kaptan
1452	31	Birinci Subay
1452	81	Kabin Amiri
1452	85	Kabin Memuru
1452	87	Kabin Memuru
1452	88	Kabin Memuru
1454	32	Kaptan
1454	31	Birinci Subay
1454	81	Kabin Amiri
1454	85	Kabin Memuru
1454	87	Kabin Memuru
1454	88	Kabin Memuru
1461	34	Kaptan
1461	35	Birinci Subay
1461	77	Kabin Amiri
1461	23	Kabin Memuru
1461	24	Kabin Memuru
1461	90	Kabin Memuru
1466	34	Kaptan
1466	35	Birinci Subay
1466	77	Kabin Amiri
1466	23	Kabin Memuru
1466	24	Kabin Memuru
1466	90	Kabin Memuru
1443	48	Kaptan
1443	45	Birinci Subay
1443	82	Kabin Amiri
1443	91	Kabin Memuru
1443	94	Kabin Memuru
1443	97	Kabin Memuru
1449	48	Kaptan
1449	45	Birinci Subay
1449	82	Kabin Amiri
1449	91	Kabin Memuru
1449	94	Kabin Memuru
1449	97	Kabin Memuru
1455	48	Kaptan
1455	45	Birinci Subay
1455	82	Kabin Amiri
1455	91	Kabin Memuru
1455	94	Kabin Memuru
1455	97	Kabin Memuru
1458	48	Kaptan
1458	45	Birinci Subay
1458	82	Kabin Amiri
1458	91	Kabin Memuru
1458	94	Kabin Memuru
1458	97	Kabin Memuru
1467	50	Kaptan
1467	47	Birinci Subay
1467	4	Kabin Amiri
1467	95	Kabin Memuru
1467	96	Kabin Memuru
1467	99	Kabin Memuru
1469	50	Kaptan
1469	47	Birinci Subay
1469	4	Kabin Amiri
1469	95	Kabin Memuru
1469	96	Kabin Memuru
1469	99	Kabin Memuru
3378	36	Kaptan
3378	37	Birinci Subay
3378	70	Kabin Amiri
3378	103	Kabin Memuru
3378	108	Kabin Memuru
3378	114	Kabin Memuru
3379	36	Kaptan
3379	37	Birinci Subay
3379	70	Kabin Amiri
3379	103	Kabin Memuru
3379	108	Kabin Memuru
3379	114	Kabin Memuru
3377	42	Kaptan
3377	41	Birinci Subay
3377	19	Kabin Amiri
3377	102	Kabin Memuru
3377	104	Kabin Memuru
3377	105	Kabin Memuru
3380	42	Kaptan
3380	41	Birinci Subay
3380	19	Kabin Amiri
3380	102	Kabin Memuru
3380	104	Kabin Memuru
3380	105	Kabin Memuru
1444	44	Kaptan
1444	43	Birinci Subay
1444	69	Kabin Amiri
1444	106	Kabin Memuru
1444	109	Kabin Memuru
1444	110	Kabin Memuru
1444	111	Kabin Memuru
1450	44	Kaptan
1450	43	Birinci Subay
1450	69	Kabin Amiri
1450	106	Kabin Memuru
1450	109	Kabin Memuru
1450	110	Kabin Memuru
1450	111	Kabin Memuru
1459	44	Kaptan
1459	43	Birinci Subay
1459	69	Kabin Amiri
1459	106	Kabin Memuru
1459	109	Kabin Memuru
1459	110	Kabin Memuru
1459	111	Kabin Memuru
1463	44	Kaptan
1463	43	Birinci Subay
1463	69	Kabin Amiri
1463	106	Kabin Memuru
1463	109	Kabin Memuru
1463	110	Kabin Memuru
1463	111	Kabin Memuru
1445	62	Kaptan
1445	65	Birinci Subay
1445	73	Kabin Amiri
1451	62	Kaptan
1451	65	Birinci Subay
1451	73	Kabin Amiri
1460	62	Kaptan
1460	65	Birinci Subay
1460	73	Kabin Amiri
1464	62	Kaptan
1464	65	Birinci Subay
1464	73	Kabin Amiri
3381	440	Kaptan
3381	453	Birinci Subay
3381	74	Kabin Amiri
3381	112	Kabin Memuru
3381	113	Kabin Memuru
3381	115	Kabin Memuru
3381	116	Kabin Memuru
3382	440	Kaptan
3382	453	Birinci Subay
3382	74	Kabin Amiri
3382	112	Kabin Memuru
3382	113	Kabin Memuru
3382	115	Kabin Memuru
3382	116	Kabin Memuru
3384	56	Kaptan
3384	49	Birinci Subay
3384	75	Kabin Amiri
3384	117	Kabin Memuru
3384	125	Kabin Memuru
3384	126	Kabin Memuru
3385	56	Kaptan
3385	49	Birinci Subay
3385	75	Kabin Amiri
3385	117	Kabin Memuru
3385	125	Kabin Memuru
3385	126	Kabin Memuru
3383	56	Kaptan
3383	49	Birinci Subay
3383	75	Kabin Amiri
3383	117	Kabin Memuru
3383	125	Kabin Memuru
3383	126	Kabin Memuru
3386	56	Kaptan
3386	49	Birinci Subay
3386	75	Kabin Amiri
3386	117	Kabin Memuru
3386	125	Kabin Memuru
3386	126	Kabin Memuru
3387	64	Kaptan
3387	63	Birinci Subay
3387	67	Kabin Amiri
3388	64	Kaptan
3388	63	Birinci Subay
3388	67	Kabin Amiri
1448	58	Kaptan
1448	51	Birinci Subay
1448	78	Kabin Amiri
1448	127	Kabin Memuru
1448	128	Kabin Memuru
1448	129	Kabin Memuru
1456	58	Kaptan
1456	51	Birinci Subay
1456	78	Kabin Amiri
1456	127	Kabin Memuru
1456	128	Kabin Memuru
1456	129	Kabin Memuru
1462	446	Kaptan
1462	57	Birinci Subay
1462	68	Kabin Amiri
1462	118	Kabin Memuru
1462	119	Kabin Memuru
1462	130	Kabin Memuru
1470	446	Kaptan
1470	57	Birinci Subay
1470	68	Kabin Amiri
1470	118	Kabin Memuru
1470	119	Kabin Memuru
1470	130	Kabin Memuru
3373	441	Kaptan
3373	454	Birinci Subay
3373	464	Kabin Amiri
3373	131	Kabin Memuru
3373	132	Kabin Memuru
3373	133	Kabin Memuru
3376	441	Kaptan
3376	454	Birinci Subay
3376	464	Kabin Amiri
3376	131	Kabin Memuru
3376	132	Kabin Memuru
3376	133	Kabin Memuru
3374	3	Kaptan
3374	71	Kabin Amiri
3374	134	Kabin Memuru
3374	135	Kabin Memuru
3374	136	Kabin Memuru
3375	3	Kaptan
3375	71	Kabin Amiri
3375	134	Kabin Memuru
3375	135	Kabin Memuru
3375	136	Kabin Memuru
\.


--
-- Data for Name: sefer_programi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.sefer_programi (id, sefer_no, kalkis_id, varis_id, model_id, tercih_ucak_id, kalkis_saati, sure_dakika, gunler, gecerlilik_bas, gecerlilik_bit, fiyat, business_fiyat, aktif) FROM stdin;
3	AK103	1	3	1	1	11:00:00	70	1234567	2026-10-11	2027-04-09	1450.00	3600.00	t
5	AK105	1	3	1	1	17:00:00	70	1234567	2026-10-11	2027-04-09	1550.00	3800.00	t
7	AK201	1	4	3	2	07:30:00	65	1234567	2026-10-11	2027-04-09	1300.00	3200.00	t
8	AK202	4	1	3	2	09:20:00	65	1234567	2026-10-11	2027-04-09	1300.00	3200.00	t
9	AK203	1	4	3	2	13:00:00	65	1234567	2026-10-11	2027-04-09	1250.00	3100.00	t
10	AK204	4	1	3	2	14:50:00	65	1234567	2026-10-11	2027-04-09	1250.00	3100.00	t
11	AK205	1	4	3	2	19:30:00	65	1234567	2026-10-11	2027-04-09	1400.00	3400.00	t
13	AK301	1	5	2	3	08:00:00	75	1234567	2026-10-11	2027-04-09	1750.00	4300.00	t
14	AK302	5	1	2	3	10:05:00	75	1234567	2026-10-11	2027-04-09	1750.00	4300.00	t
15	AK303	1	5	2	3	15:00:00	75	1234567	2026-10-11	2027-04-09	1800.00	4400.00	t
16	AK304	5	1	2	3	17:05:00	75	1234567	2026-10-11	2027-04-09	1800.00	4400.00	t
17	AK401	1	6	4	4	08:15:00	95	1234567	2026-10-11	2027-04-09	1600.00	1600.00	t
18	AK402	6	1	4	4	10:40:00	100	1234567	2026-10-11	2027-04-09	1600.00	1600.00	t
19	AK403	1	6	4	4	15:00:00	95	1234567	2026-10-11	2027-04-09	1650.00	1650.00	t
20	AK404	6	1	4	4	17:25:00	100	1234567	2026-10-11	2027-04-09	1650.00	1650.00	t
22	AK502	5	1	1	6	08:35:00	75	1234567	2026-10-11	2027-04-09	1700.00	4200.00	t
23	AK503	1	4	1	6	12:00:00	65	1234567	2026-10-11	2027-04-09	1300.00	3200.00	t
24	AK504	4	1	1	6	13:50:00	65	1234567	2026-10-11	2027-04-09	1300.00	3200.00	t
25	AK505	1	5	1	6	18:00:00	75	1234567	2026-10-11	2027-04-09	1750.00	4300.00	t
26	AK506	5	1	1	6	20:05:00	75	1234567	2026-10-11	2027-04-09	1750.00	4300.00	t
27	AK701	1	7	3	7	09:00:00	180	1234567	2026-10-11	2027-04-09	3900.00	9500.00	t
28	AK702	7	1	3	7	13:00:00	175	1234567	2026-10-11	2027-04-09	3900.00	9500.00	t
29	AK703	1	8	3	7	17:00:00	215	1234567	2026-10-11	2027-04-09	4200.00	10500.00	t
30	AK704	8	1	3	7	21:35:00	205	1234567	2026-10-11	2027-04-09	4200.00	10500.00	t
63	AK709	1	29	1	20	09:00:00	215	1234567	2026-12-01	2027-04-09	4200.00	9900.00	t
64	AK603	1	24	1	20	19:30:00	95	1234567	2026-12-01	2027-04-09	1600.00	3900.00	t
65	AK604	24	1	1	20	21:50:00	95	1234567	2026-12-01	2027-04-09	1600.00	3900.00	t
66	AK710	29	1	1	20	14:00:00	210	1234567	2026-12-01	2027-04-09	4200.00	9900.00	t
67	AK707	1	28	1	21	14:00:00	185	1234567	2026-12-01	2027-04-09	3900.00	9500.00	t
68	AK601	1	23	1	21	07:45:00	95	1234567	2026-12-01	2027-04-09	1650.00	4000.00	t
69	AK602	23	1	1	21	10:10:00	95	1234567	2026-12-01	2027-04-09	1650.00	4000.00	t
70	AK708	28	1	1	21	18:30:00	180	1234567	2026-12-01	2027-04-09	3900.00	9500.00	t
71	AK705	1	27	2	22	08:30:00	240	1234567	2026-12-01	2027-04-09	4900.00	11500.00	t
72	AK706	27	1	2	22	14:30:00	235	1234567	2026-12-01	2027-04-09	4900.00	11500.00	t
73	AK803	1	26	3	24	14:15:00	75	1234567	2026-12-01	2027-04-09	1550.00	3800.00	t
74	AK801	1	25	3	24	08:45:00	75	1234567	2026-12-01	2027-04-09	1500.00	3700.00	t
75	AK802	25	1	3	24	10:50:00	75	1234567	2026-12-01	2027-04-09	1500.00	3700.00	t
76	AK804	26	1	3	24	16:20:00	75	1234567	2026-12-01	2027-04-09	1550.00	3800.00	t
77	AK405	2	3	4	25	09:00:00	75	1234567	2026-12-01	2027-04-09	1250.00	1250.00	t
78	AK406	3	2	4	25	11:00:00	75	1234567	2026-12-01	2027-04-09	1250.00	1250.00	t
2	AK102	3	1	1	1	08:50:00	70	1234567	2026-10-11	2027-04-09	1450.00	3600.00	f
21	AK501	1	5	1	6	06:30:00	75	1234567	2026-10-11	2027-04-09	1700.00	4200.00	t
12	AK206	4	1	2	\N	21:20:00	65	1234567	2026-10-11	2027-04-09	1400.00	3400.00	t
4	AK104	3	1	1	1	12:50:00	70	1234567	2026-10-11	2027-04-09	1450.00	3600.00	f
6	AK106	3	1	2	\N	19:00:00	70	1234567	2026-10-11	2027-04-09	1550.00	3800.00	t
1	AK101	1	3	3	\N	07:00:00	70	1234567	2026-10-11	2027-04-09	2390.00	5934.00	t
\.


--
-- Data for Name: sezon_tarifesi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.sezon_tarifesi (id, ad, baslangic, bitis, carpan, talep_carpani) FROM stdin;
2	Yılbaşı tatili	2026-12-20	2027-01-04	1.25	1.20
3	Kış (sakin)	2027-01-05	2027-03-31	0.90	0.75
4	Yaz sezonu	2027-06-01	2027-09-15	1.35	1.30
1	Kış (normal)	2026-11-01	2026-12-19	2.00	0.85
6	sonbahar	2027-09-01	2027-11-30	0.50	1.00
5	yaz	2026-12-18	2027-01-18	1.00	1.00
\.


--
-- Data for Name: standby; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.standby (id, calisan_id, tarih, yer, baslangic, bitis, durum, sefer_id) FROM stdin;
1307	42	2026-12-18	Ev	05:00:00	17:00:00	Bekliyor	\N
1308	56	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1309	48	2026-12-18	Ev	11:00:00	23:00:00	Bekliyor	\N
1310	49	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1311	55	2026-12-18	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1312	452	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1313	451	2026-12-18	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1314	63	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1315	76	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1316	77	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1317	75	2026-12-18	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1318	80	2026-12-18	Ev	11:00:00	23:00:00	Bekliyor	\N
1319	23	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1320	100	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1321	136	2026-12-18	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1322	22	2026-12-18	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1323	20	2026-12-18	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1324	134	2026-12-18	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1325	44	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1326	40	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1327	31	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1328	43	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1329	38	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1330	42	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1331	39	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1332	41	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1333	50	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1334	52	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1335	55	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1336	57	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1337	66	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1338	64	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1339	63	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1340	61	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1341	77	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1342	72	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1343	81	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1344	79	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1345	132	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1346	117	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1347	85	2026-12-19	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1348	93	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1349	124	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1350	91	2026-12-19	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1351	32	2026-12-20	Ev	05:00:00	17:00:00	Bekliyor	\N
1352	35	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1353	41	2026-12-20	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1354	31	2026-12-20	Ev	05:00:00	17:00:00	Bekliyor	\N
1355	54	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1356	60	2026-12-20	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1357	59	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1359	62	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1360	66	2026-12-20	Ev	11:00:00	23:00:00	Bekliyor	\N
1361	65	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1362	61	2026-12-20	Ev	11:00:00	23:00:00	Bekliyor	\N
1364	76	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1365	72	2026-12-20	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1366	67	2026-12-20	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1367	97	2026-12-20	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1371	117	2026-12-20	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1402	494	2026-12-22	Havalimani	05:00:00	17:00:00	Gorevlendirildi	1431
1373	28	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1374	32	2026-12-21	Ev	11:00:00	23:00:00	Bekliyor	\N
1375	18	2026-12-21	Ev	05:00:00	17:00:00	Bekliyor	\N
1376	445	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1377	448	2026-12-21	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1378	459	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1379	45	2026-12-21	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1380	452	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1381	66	2026-12-21	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1382	65	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1383	463	2026-12-21	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1384	72	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1385	82	2026-12-21	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1386	81	2026-12-21	Ev	11:00:00	23:00:00	Bekliyor	\N
1387	111	2026-12-21	Ev	05:00:00	17:00:00	Bekliyor	\N
1388	112	2026-12-21	Ev	05:00:00	17:00:00	Bekliyor	\N
1389	18	2026-12-22	Ev	05:00:00	17:00:00	Bekliyor	\N
1390	446	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1391	448	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1392	51	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1393	459	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1394	62	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1395	64	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1396	65	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1397	462	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1398	476	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1399	474	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1400	464	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1401	470	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1403	486	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1404	506	2026-12-22	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1405	498	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1406	499	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1407	88	2026-12-22	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1408	442	2026-12-23	Ev	05:00:00	17:00:00	Bekliyor	\N
1409	455	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1410	52	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1411	447	2026-12-23	Ev	11:00:00	23:00:00	Bekliyor	\N
1412	458	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1413	461	2026-12-23	Ev	11:00:00	23:00:00	Bekliyor	\N
1414	450	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1415	449	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1416	463	2026-12-23	Ev	05:00:00	17:00:00	Bekliyor	\N
1417	462	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1418	473	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1419	478	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1420	471	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1421	465	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1422	509	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1423	500	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1424	487	2026-12-23	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1425	482	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1426	503	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1427	481	2026-12-23	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1368	129	2026-12-20	Havalimani	05:00:00	17:00:00	Gorevlendirildi	1371
1363	79	2026-12-20	Havalimani	05:00:00	17:00:00	Gorevlendirildi	1371
1369	120	2026-12-20	Havalimani	05:00:00	17:00:00	Gorevlendirildi	1372
1370	102	2026-12-20	Havalimani	11:00:00	23:00:00	Gorevlendirildi	1371
1372	123	2026-12-20	Havalimani	11:00:00	23:00:00	Gorevlendirildi	1372
1358	45	2026-12-20	Ev	11:00:00	23:00:00	Gorevlendirildi	1371
1788	443	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1789	444	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1790	457	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1791	456	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1792	442	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1793	448	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1794	445	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1795	458	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1796	459	2026-12-24	Ev	11:00:00	23:00:00	Bekliyor	\N
1797	450	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1798	452	2026-12-24	Ev	11:00:00	23:00:00	Bekliyor	\N
1799	462	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1800	463	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1801	470	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1802	468	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1803	471	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1804	80	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1805	504	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1806	159	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1807	490	2026-12-24	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1808	492	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1809	491	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1810	496	2026-12-24	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1811	42	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1812	441	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1813	453	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1814	454	2026-12-25	Ev	11:00:00	23:00:00	Bekliyor	\N
1815	440	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1816	50	2026-12-25	Ev	05:00:00	17:00:00	Bekliyor	\N
1817	48	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1818	55	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1819	57	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1820	64	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1821	452	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1822	63	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1823	462	2026-12-25	Ev	11:00:00	23:00:00	Bekliyor	\N
1824	75	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1825	80	2026-12-25	Ev	05:00:00	17:00:00	Bekliyor	\N
1826	4	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1827	464	2026-12-25	Ev	11:00:00	23:00:00	Bekliyor	\N
1828	96	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1829	134	2026-12-25	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1830	136	2026-12-25	Ev	05:00:00	17:00:00	Bekliyor	\N
1831	109	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1832	133	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1833	135	2026-12-25	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1834	40	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1835	44	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1836	42	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1837	52	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1838	54	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1839	55	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1840	47	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1841	64	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1842	66	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1843	61	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1844	63	2026-12-26	Ev	11:00:00	23:00:00	Bekliyor	\N
1845	73	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1846	70	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1847	78	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1848	71	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1849	83	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1850	136	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1851	130	2026-12-26	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1852	119	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1853	85	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1854	124	2026-12-26	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1855	38	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1856	36	2026-12-27	Ev	11:00:00	23:00:00	Bekliyor	\N
1857	35	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1858	31	2026-12-27	Ev	11:00:00	23:00:00	Bekliyor	\N
1859	60	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1860	58	2026-12-27	Ev	11:00:00	23:00:00	Bekliyor	\N
1861	59	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1862	57	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1863	450	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1864	62	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1865	65	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1866	61	2026-12-27	Ev	11:00:00	23:00:00	Bekliyor	\N
1867	69	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1868	70	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1869	68	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1870	76	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1871	126	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1872	104	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1873	106	2026-12-27	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1874	100	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1875	127	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1876	121	2026-12-27	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1877	32	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1878	28	2026-12-28	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1879	446	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1880	448	2026-12-28	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1881	45	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1882	458	2026-12-28	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1883	66	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1884	62	2026-12-28	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1885	65	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1886	463	2026-12-28	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1887	82	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1888	81	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1889	72	2026-12-28	Ev	11:00:00	23:00:00	Bekliyor	\N
1890	23	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1891	111	2026-12-28	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1892	22	2026-12-28	Ev	05:00:00	17:00:00	Bekliyor	\N
1893	112	2026-12-28	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1894	32	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1895	27	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1896	18	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1897	448	2026-12-29	Ev	05:00:00	17:00:00	Bekliyor	\N
1898	48	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1899	47	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1900	461	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1901	64	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1902	449	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1903	65	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1904	463	2026-12-29	Ev	11:00:00	23:00:00	Bekliyor	\N
1905	472	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1906	469	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1907	466	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1908	475	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1909	88	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1910	482	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1911	499	2026-12-29	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1912	497	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1913	501	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1914	508	2026-12-29	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1915	442	2026-12-30	Ev	05:00:00	17:00:00	Bekliyor	\N
1916	39	2026-12-30	Ev	05:00:00	17:00:00	Bekliyor	\N
1917	447	2026-12-30	Ev	05:00:00	17:00:00	Bekliyor	\N
1918	448	2026-12-30	Ev	11:00:00	23:00:00	Bekliyor	\N
1919	458	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1920	460	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1921	450	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1922	449	2026-12-30	Ev	11:00:00	23:00:00	Bekliyor	\N
1923	462	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1924	463	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1925	470	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1926	478	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1927	477	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1928	476	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1929	501	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1930	480	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1931	496	2026-12-30	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1932	98	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1933	506	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1934	483	2026-12-30	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1935	444	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1936	39	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1937	31	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1938	448	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1939	445	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1940	460	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1941	461	2026-12-31	Ev	11:00:00	23:00:00	Bekliyor	\N
1942	452	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1943	450	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1944	463	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1945	462	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1946	475	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1947	78	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1948	478	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1949	74	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1950	491	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1951	501	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1952	497	2026-12-31	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1953	495	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1954	498	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1955	502	2026-12-31	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1956	3	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1957	37	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1958	31	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1959	39	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1960	56	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1961	50	2027-01-01	Ev	11:00:00	23:00:00	Bekliyor	\N
1962	49	2027-01-01	Ev	05:00:00	17:00:00	Bekliyor	\N
1963	57	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1964	64	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1965	452	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1966	63	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1967	462	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1968	80	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1969	74	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1970	4	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1971	78	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1972	133	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1973	107	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1974	96	2027-01-01	Havalimani	05:00:00	17:00:00	Bekliyor	\N
1975	22	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1976	110	2027-01-01	Havalimani	11:00:00	23:00:00	Bekliyor	\N
1977	109	2027-01-01	Ev	11:00:00	23:00:00	Bekliyor	\N
2003	44	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2004	14	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2005	43	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2006	39	2027-01-03	Ev	11:00:00	23:00:00	Bekliyor	\N
2007	35	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2008	60	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2009	58	2027-01-03	Ev	11:00:00	23:00:00	Bekliyor	\N
2010	45	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2011	57	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2012	450	2027-01-03	Ev	05:00:00	17:00:00	Bekliyor	\N
2013	66	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2014	61	2027-01-03	Ev	05:00:00	17:00:00	Bekliyor	\N
2015	65	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2016	479	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2017	70	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2018	72	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2019	69	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2020	100	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2021	102	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2022	113	2027-01-03	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2023	127	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2024	135	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2025	136	2027-01-03	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2026	38	2027-01-04	Ev	05:00:00	17:00:00	Bekliyor	\N
2027	44	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2028	43	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2029	41	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2030	445	2027-01-04	Ev	05:00:00	17:00:00	Bekliyor	\N
2031	447	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2032	45	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2033	460	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2034	66	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2035	452	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2036	463	2027-01-04	Ev	05:00:00	17:00:00	Bekliyor	\N
2037	65	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2038	79	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2039	72	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2040	464	2027-01-04	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2041	82	2027-01-04	Ev	11:00:00	23:00:00	Bekliyor	\N
2042	111	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2043	112	2027-01-04	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2044	85	2027-01-04	Ev	05:00:00	17:00:00	Bekliyor	\N
2045	40	2027-01-05	Ev	05:00:00	17:00:00	Bekliyor	\N
2046	455	2027-01-05	Ev	05:00:00	17:00:00	Bekliyor	\N
2047	446	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2048	448	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2049	461	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2050	45	2027-01-05	Ev	11:00:00	23:00:00	Bekliyor	\N
2051	62	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2052	64	2027-01-05	Ev	11:00:00	23:00:00	Bekliyor	\N
2053	65	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2054	463	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2055	466	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2056	470	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2057	81	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2058	472	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2059	500	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2060	497	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2061	503	2027-01-05	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2062	488	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2063	88	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2064	502	2027-01-05	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2065	442	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2066	36	2027-01-06	Ev	11:00:00	23:00:00	Bekliyor	\N
2067	457	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2068	52	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2069	447	2027-01-06	Ev	11:00:00	23:00:00	Bekliyor	\N
2070	458	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2071	461	2027-01-06	Ev	11:00:00	23:00:00	Bekliyor	\N
2072	451	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2073	449	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2074	462	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2075	463	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2076	468	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2077	475	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2078	471	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2079	476	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2080	504	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2081	490	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2082	507	2027-01-06	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2083	491	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2084	505	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2085	506	2027-01-06	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2086	444	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2087	457	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2088	16	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2089	448	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2090	445	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2091	55	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2092	458	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2093	452	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2094	451	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2095	462	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2096	463	2027-01-07	Ev	11:00:00	23:00:00	Bekliyor	\N
2097	473	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2098	470	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2099	475	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2100	477	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2101	497	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2102	507	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2103	487	2027-01-07	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2104	503	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2105	501	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2106	490	2027-01-07	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2107	28	2027-01-08	Ev	05:00:00	17:00:00	Bekliyor	\N
2108	34	2027-01-08	Ev	11:00:00	23:00:00	Bekliyor	\N
2109	454	2027-01-08	Ev	05:00:00	17:00:00	Bekliyor	\N
2110	56	2027-01-08	Ev	05:00:00	17:00:00	Bekliyor	\N
2111	50	2027-01-08	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2112	57	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2113	49	2027-01-08	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2114	64	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2115	451	2027-01-08	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2116	63	2027-01-08	Ev	05:00:00	17:00:00	Bekliyor	\N
2117	462	2027-01-08	Ev	11:00:00	23:00:00	Bekliyor	\N
2118	75	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2119	74	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2120	77	2027-01-08	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2121	80	2027-01-08	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2122	109	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2123	107	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2124	96	2027-01-08	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2125	22	2027-01-08	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2126	110	2027-01-08	Ev	11:00:00	23:00:00	Bekliyor	\N
2127	3	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2128	31	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2129	56	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2130	54	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2131	55	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2132	59	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2133	62	2027-01-09	Ev	05:00:00	17:00:00	Bekliyor	\N
2134	64	2027-01-09	Ev	11:00:00	23:00:00	Bekliyor	\N
2135	61	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2136	63	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2137	465	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2138	74	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2139	4	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2140	69	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2141	91	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2142	117	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2143	125	2027-01-09	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2144	90	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2145	119	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2146	114	2027-01-09	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2375	32	2027-01-02	Ev	05:00:00	17:00:00	Bekliyor	\N
2376	30	2027-01-02	Ev	11:00:00	23:00:00	Bekliyor	\N
2377	43	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2378	512	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2379	3	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2380	39	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2381	27	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2382	50	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2383	52	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2384	55	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2385	53	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2386	66	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2387	64	2027-01-02	Ev	11:00:00	23:00:00	Bekliyor	\N
2388	63	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2389	61	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2390	19	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2391	68	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2392	70	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2393	74	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2394	113	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2395	117	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2396	93	2027-01-02	Havalimani	05:00:00	17:00:00	Bekliyor	\N
2397	100	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2398	125	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
2399	136	2027-01-02	Havalimani	11:00:00	23:00:00	Bekliyor	\N
\.


--
-- Data for Name: teknisyen_yetkisi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.teknisyen_yetkisi (calisan_id, model_id, kategori, lisans_no, gecerlilik) FROM stdin;
5	1	B1	SHGM-66-0005B1	2028-06-30
25	1	B1	SHGM-66-0025B1	2028-06-30
156	1	B1	SHGM-66-0156B1	2028-06-30
5	1	B2	SHGM-66-0005B2	2028-06-30
26	1	B2	SHGM-66-0026B2	2028-06-30
5	2	B1	SHGM-66-0005B1	2028-06-30
153	2	B1	SHGM-66-0153B1	2028-06-30
157	2	B1	SHGM-66-0157B1	2028-06-30
5	2	B2	SHGM-66-0005B2	2028-06-30
26	2	B2	SHGM-66-0026B2	2028-06-30
5	3	B1	SHGM-66-0005B1	2028-06-30
25	3	B1	SHGM-66-0025B1	2028-06-30
154	3	B1	SHGM-66-0154B1	2028-06-30
158	3	B1	SHGM-66-0158B1	2028-06-30
5	3	B2	SHGM-66-0005B2	2028-06-30
26	3	B2	SHGM-66-0026B2	2028-06-30
5	4	B1	SHGM-66-0005B1	2028-06-30
155	4	B1	SHGM-66-0155B1	2028-06-30
5	4	B2	SHGM-66-0005B2	2028-06-30
26	4	B2	SHGM-66-0026B2	2028-06-30
\.


--
-- Data for Name: ucak; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ucak (id, kuyruk_no, model_id, uretim_yili, toplam_ucus_saati, son_acheck_saati, son_bakim_tarihi, durum, son_ccheck_saati) FROM stdin;
3	TC-AKC	2	2022	6100.0	5600.0	2026-11-20	Aktif	0.0
6	TC-AKF	1	2021	9800.0	9500.0	2026-11-25	Aktif	7500.0
7	TC-AKG	3	2017	26500.0	25900.0	2026-10-11	Aktif	22500.0
20	TC-AKL	1	2024	1900.0	1400.0	2026-12-01	Aktif	0.0
22	TC-AKH	2	2023	3200.0	2700.0	2026-11-15	Aktif	0.0
23	TC-AKM	3	2014	45200.0	44400.0	2026-09-12	HizmetDisi	45000.0
24	TC-AKJ	3	2016	21800.0	21200.0	2026-10-20	Aktif	15000.0
25	TC-AKK	4	2019	11300.0	10650.0	2026-10-05	Aktif	7500.0
5	TC-AKE	3	2012	41800.0	41060.0	2026-12-13	Aktif	37500.0
2	TC-AKB	3	2015	32100.0	32100.0	2026-12-15	Aktif	30000.0
4	TC-AKD	4	2018	15400.0	15100.0	2026-08-22	Aktif	15000.0
21	TC-AKI	1	2022	5403.1	4900.0	2026-11-02	Aktif	0.0
1	TC-AKA	1	2019	14200.0	13650.0	2026-10-31	Aktif	7500.0
\.


--
-- Data for Name: ucak_marka; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ucak_marka (id, ad) FROM stdin;
1	Airbus
2	Boeing
3	ATR
\.


--
-- Data for Name: ucak_model; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.ucak_model (id, marka_id, ad, business_koltuk, ekonomi_koltuk, menzil_km, min_kabin_memuru) FROM stdin;
1	1	A320neo	12	168	6300	4
2	1	A321neo	12	204	7400	5
3	2	737-800	12	174	5400	4
4	3	42-600	0	48	1300	1
\.


--
-- Data for Name: vardiya; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.vardiya (id, calisan_id, tarih, tur, gorev_yeri) FROM stdin;
1	5	2026-12-20	Aksam	
2	25	2026-12-20	Gece	
3	26	2026-12-20	Sabah	
4	153	2026-12-20	Aksam	
5	154	2026-12-20	Gece	
6	156	2026-12-20	Aksam	
7	157	2026-12-20	Gece	
8	158	2026-12-20	Sabah	
9	5	2026-12-21	Gece	
10	26	2026-12-21	Aksam	
11	153	2026-12-21	Gece	
12	155	2026-12-21	Aksam	
13	158	2026-12-21	Aksam	
14	25	2026-12-22	Sabah	
15	26	2026-12-22	Aksam	
16	153	2026-12-22	Gece	
17	154	2026-12-22	Sabah	
18	155	2026-12-22	Aksam	
19	156	2026-12-22	Gece	
20	158	2026-12-22	Aksam	
21	5	2026-12-23	Gece	
22	26	2026-12-23	Aksam	
23	153	2026-12-23	Gece	
24	154	2026-12-23	Sabah	
25	155	2026-12-23	Aksam	
26	156	2026-12-23	Gece	
27	157	2026-12-23	Sabah	
28	5	2026-12-24	Gece	
29	25	2026-12-24	Sabah	
30	153	2026-12-24	Gece	
31	154	2026-12-24	Sabah	
32	155	2026-12-24	Aksam	
33	156	2026-12-24	Gece	
34	157	2026-12-24	Sabah	
35	158	2026-12-24	Aksam	
36	5	2026-12-25	Gece	
37	25	2026-12-25	Sabah	
38	26	2026-12-25	Aksam	
39	154	2026-12-25	Sabah	
40	155	2026-12-25	Aksam	
41	156	2026-12-25	Gece	
42	157	2026-12-25	Sabah	
43	158	2026-12-25	Aksam	
44	5	2026-12-26	Gece	
45	25	2026-12-26	Sabah	
46	26	2026-12-26	Aksam	
47	153	2026-12-26	Gece	
48	155	2026-12-26	Aksam	
49	156	2026-12-26	Gece	
50	157	2026-12-26	Sabah	
51	158	2026-12-26	Aksam	
52	5	2026-12-27	Gece	
53	25	2026-12-27	Sabah	
54	26	2026-12-27	Aksam	
55	153	2026-12-27	Gece	
56	154	2026-12-27	Sabah	
57	156	2026-12-27	Gece	
58	157	2026-12-27	Sabah	
59	158	2026-12-27	Aksam	
60	6	2026-12-20	Aksam	
61	10	2026-12-20	Gece	
62	11	2026-12-20	Sabah	
63	137	2026-12-20	Aksam	
64	138	2026-12-20	Gece	
65	140	2026-12-20	Aksam	
66	141	2026-12-20	Gece	
67	142	2026-12-20	Sabah	
68	143	2026-12-20	Aksam	
69	144	2026-12-20	Gece	
70	145	2026-12-20	Sabah	
72	148	2026-12-20	Sabah	
73	6	2026-12-21	Gece	
74	11	2026-12-21	Aksam	
75	137	2026-12-21	Gece	
76	139	2026-12-21	Aksam	
77	142	2026-12-21	Aksam	
78	143	2026-12-21	Gece	
79	145	2026-12-21	Aksam	
80	146	2026-12-21	Gece	
81	148	2026-12-21	Aksam	
82	10	2026-12-22	Sabah	
83	11	2026-12-22	Aksam	
84	137	2026-12-22	Gece	
85	138	2026-12-22	Sabah	
86	139	2026-12-22	Aksam	
87	140	2026-12-22	Gece	
88	142	2026-12-22	Aksam	
89	143	2026-12-22	Gece	
90	144	2026-12-22	Sabah	
91	145	2026-12-22	Aksam	
92	146	2026-12-22	Gece	
93	147	2026-12-22	Sabah	
94	6	2026-12-23	Gece	
95	11	2026-12-23	Aksam	
96	137	2026-12-23	Gece	
97	138	2026-12-23	Sabah	
98	139	2026-12-23	Aksam	
99	140	2026-12-23	Gece	
100	141	2026-12-23	Sabah	
101	143	2026-12-23	Gece	
102	144	2026-12-23	Sabah	
103	145	2026-12-23	Aksam	
104	146	2026-12-23	Gece	
105	147	2026-12-23	Sabah	
106	148	2026-12-23	Aksam	
107	6	2026-12-24	Gece	
108	10	2026-12-24	Sabah	
109	137	2026-12-24	Gece	
110	138	2026-12-24	Sabah	
111	139	2026-12-24	Aksam	
112	140	2026-12-24	Gece	
113	141	2026-12-24	Sabah	
114	142	2026-12-24	Aksam	
115	144	2026-12-24	Sabah	
116	145	2026-12-24	Aksam	
117	146	2026-12-24	Gece	
118	147	2026-12-24	Sabah	
119	148	2026-12-24	Aksam	
120	6	2026-12-25	Gece	
121	10	2026-12-25	Sabah	
122	11	2026-12-25	Aksam	
123	138	2026-12-25	Sabah	
124	139	2026-12-25	Aksam	
125	140	2026-12-25	Gece	
126	141	2026-12-25	Sabah	
127	142	2026-12-25	Aksam	
128	143	2026-12-25	Gece	
129	145	2026-12-25	Aksam	
130	146	2026-12-25	Gece	
131	147	2026-12-25	Sabah	
132	148	2026-12-25	Aksam	
133	6	2026-12-26	Gece	
134	10	2026-12-26	Sabah	
135	11	2026-12-26	Aksam	
136	137	2026-12-26	Gece	
137	139	2026-12-26	Aksam	
138	140	2026-12-26	Gece	
139	141	2026-12-26	Sabah	
140	142	2026-12-26	Aksam	
141	143	2026-12-26	Gece	
142	144	2026-12-26	Sabah	
143	146	2026-12-26	Gece	
144	147	2026-12-26	Sabah	
145	148	2026-12-26	Aksam	
146	6	2026-12-27	Gece	
147	10	2026-12-27	Sabah	
148	11	2026-12-27	Aksam	
149	137	2026-12-27	Gece	
150	138	2026-12-27	Sabah	
151	140	2026-12-27	Gece	
152	141	2026-12-27	Sabah	
153	142	2026-12-27	Aksam	
154	143	2026-12-27	Gece	
155	144	2026-12-27	Sabah	
156	145	2026-12-27	Aksam	
157	147	2026-12-27	Sabah	
158	148	2026-12-27	Aksam	
159	7	2026-12-20	Aksam	
160	9	2026-12-20	Gece	
161	149	2026-12-20	Sabah	
162	150	2026-12-20	Aksam	
163	151	2026-12-20	Gece	
164	7	2026-12-21	Gece	
165	149	2026-12-21	Aksam	
166	150	2026-12-21	Gece	
167	152	2026-12-21	Aksam	
168	9	2026-12-22	Sabah	
169	149	2026-12-22	Aksam	
170	150	2026-12-22	Gece	
171	151	2026-12-22	Sabah	
172	152	2026-12-22	Aksam	
173	7	2026-12-23	Gece	
174	149	2026-12-23	Aksam	
175	150	2026-12-23	Gece	
176	151	2026-12-23	Sabah	
177	152	2026-12-23	Aksam	
178	7	2026-12-24	Gece	
179	9	2026-12-24	Sabah	
180	150	2026-12-24	Gece	
181	151	2026-12-24	Sabah	
182	152	2026-12-24	Aksam	
183	7	2026-12-25	Gece	
184	9	2026-12-25	Sabah	
185	149	2026-12-25	Aksam	
186	151	2026-12-25	Sabah	
187	152	2026-12-25	Aksam	
188	7	2026-12-26	Gece	
189	9	2026-12-26	Sabah	
190	149	2026-12-26	Aksam	
191	150	2026-12-26	Gece	
192	152	2026-12-26	Aksam	
193	7	2026-12-27	Gece	
194	9	2026-12-27	Sabah	
195	149	2026-12-27	Aksam	
196	150	2026-12-27	Gece	
197	151	2026-12-27	Sabah	
\.


--
-- Data for Name: yolcu; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.yolcu (id, tc, ad_soyad, telefon, kara_liste) FROM stdin;
2	\\xf6c3ef3fe6b2830fbbd614cebce2c715	Elif Arslan	\\x92947405781d5fbbed6b7ded0053442a	f
6225	\\x67fb7697a5a3630fcf1cbfe16b8c8ebc	Ece Yılmaz	\\x6e101b8a19877b911a4548e8481b0c49	f
4	\\x9a8f4336114bc5c9a8aa88269ad2514c	Kara Liste Örneği	\\xf464a5da7abb3014e63d21596c061f89	t
5	\\xf00cf9530f50bc1645df2ed5a5f7fe76	Kerem Kurt	\\x21d513a2729e6d7b458a9959e6743f51	f
6226	\\xac051f53b31dc8e2cd02c88b6742ff24	Emre Yılmaz	\\x891792830cec3261f53973598d990673	f
6009	\\x899dd2dea531c9d5486395944d50491e	Nazan Bayram	\\xb418ae484cf14552304c2f96cbef00e1	f
6010	\\x155f01b4974f1b429ff58008900120cf	Orhan Çınar	\\x97d36cbc8c16cba540f0b732ee69bcad	f
6011	\\xf5dc26fa52a0d2d17cd62affa2f3ebe4	Berna Duman	\\xd9b782a21a1a1dca35bbb23750a81356	f
6012	\\xb265add8d41ccfb34d8f6f1da4fca58f	Kaya Erkan	\\xb8cc98af8c1af4fcbf4a0275dd3ac106	f
6013	\\xb17ac1b3ade7f2f59cb658457a04f71a	Tülin Fidan	\\xdb9f27f24817fd03159a4ba7066d008f	f
6227	\\xb1c8d2b94e0b214596349724a237c5ef	Selin Yılmaz	\\x10ca8e6a9ed27046d7b319b4e04e3f38	f
6228	\\x11dbd2b7101a8b29221504d7c64a06c5	Burak Yılmaz	\\xc9031517e53ed6ec75d0b2ace3725079	f
6229	\\x31c177da1d3c850cacbc100f08c0928f	Deniz Yılmaz	\\x959869aa6df73e38162d54d8555cf9fb	f
6230	\\x8745db54564e3e1e0b4fad141af81413	Ali Kaya	\\x82aa8e924f31995f5882d1704f55dc79	f
6231	\\x1164866aecf1946421604c5009c452dc	Ayşe Kaya	\\x5537f061ad7d5f794d0322396ad31526	f
6232	\\x6ee60917e0a8e32b8d85a6a95670ea0a	Mehmet Kaya	\\x135ad34df15a954ac0929c5985693c5f	f
6233	\\x7f90d680997093dd86393d286d838c15	Zeynep Kaya	\\x0b7ca5fb294fe7f2989b3100e304cbe0	f
6234	\\x61f9a4bfb919743ede6f58287d329d54	Mustafa Kaya	\\xa631dc6b8b236fbf91f1969e5d84b67b	f
6235	\\x060ddffcc4c06cdf816f44c3218f95ff	Elif Kaya	\\x4faa762e49a275838e97796d93282bb0	f
6236	\\x512983cb387799439f09f7faaf8171ac	Ahmet Kaya	\\x72fe3af2eacfc0df9f8fbae3032e14b6	f
6237	\\x8f45aa918c4654070f23f1dd99ca58ff	Fatma Kaya	\\xe87085e41e812ae934ae92fc86266d22	f
6238	\\x2e5b67d485ce68272daa12873a4722a6	Can Kaya	\\x346fc33f0c7be7654afb579027b41b4b	f
6239	\\x43fe93586b76520c6d63dcd9be8e5250	Ece Kaya	\\xea21b0d935d1d1900a8b55953e9ad65d	f
6240	\\x7d03712bc2ca8792de605adbfe7b5640	Emre Kaya	\\x09de67e3cb5db1eceb39c8b3a3014024	f
6241	\\x5e6e7879d8af6249d20c83f3771ee642	Selin Kaya	\\xec8c1a02e1344362e68df5ebbd899160	f
6242	\\x45c4643983a88973c0053f67c4d577f7	Burak Kaya	\\xc1794f943246c60f706cda65493161da	f
6243	\\xfe71d73176a0358e273781a43f98bf7c	Deniz Kaya	\\xafb17c2882bfd693db8f98784c9702e1	f
29	\\x4536a55f3435460a163f87eabdd9711e	Hasan Bulut	\\xb62795e0d0eb80bcb79ea1163f318ab1	f
30	\\x48cb518c334adf95883acb3cdc3bc903	Deniz Demir	\\xf697445f7216bb550eb511b790aad75a	f
6244	\\xf27a7ede0dfc70745d8cf60a24c88274	Ali Demir	\\x5011a16e0efe6ff6a2592d89ee84f137	f
6245	\\xb96b483d1f6fb400f1efec796c429454	Ayşe Demir	\\xfeb4d0a49d6f7ddeef9f539c03d51fa8	f
6246	\\x38f375a780759eee8d9014fc20d289f2	Mehmet Demir	\\x044802887d133217618d0cccf1916a02	f
6247	\\xa78f350ddf94634ecc7d437a1383df93	Zeynep Demir	\\x98c0d2546a2c4be1a5e9e8d2c7197441	f
6248	\\x015574d5ea1cf201f53615988e6b3919	Mustafa Demir	\\x70d7225aa9f6d6dc1597ad732484a789	f
6249	\\x6adf91ad7f2da9e5b46ec0f47a20e5bc	Elif Demir	\\xb3716dcf26ae8890271033ee93ca30f2	f
6033	\\xcf5192bfc9ea4f5dacad1e05f2f80ffe	Tülin Bayram	\\x855079191c551355126b4130bb350103	f
6034	\\x18af33aa6ac30309885ddcb74d4e3f37	Rıza Çınar	\\x7c0bbc5454ec9c123ff629d014d59c09	f
6035	\\x84f72a962bf829777b0d59aaf72c8f44	Melek Duman	\\xd9cf7453607fdae0979b72772b2571c7	f
6036	\\xcd82aeae21cd3357959262f0e9b49e4d	Cengiz Erkan	\\xaf6c8ca8728b5953886b44bfdc96c93e	f
6037	\\x6a65ec10194b480de2d235fa0fb63694	Aylin Fidan	\\x43cbe01f4f65fb177fa9f5db6d7a9b8c	f
6250	\\x42760c0b863c3486951b74cf81d6c4ed	Ahmet Demir	\\x204154c23b7e1f6459cb54233d8441e4	f
6251	\\xc5b928e92faa9fddbd65e2a8646a4895	Fatma Demir	\\xcb795f2800f88e6471f79002ae86d5ad	f
6252	\\x2a4df00b587f227b02e67524d120e047	Can Demir	\\xdad2a08d0572b029b1f583379d97942c	f
6253	\\xca510d4428553f1afdb10e6ffb8c31b8	Ece Demir	\\x950189fb5e84ea1bb93e13ea4acc6ea5	f
6254	\\x6f6a7d1d6cb4b7490562c834a4de7492	Emre Demir	\\x4a0b0bda04a4c496f824a183c1040054	f
6255	\\x8b5031f23041b1ad6085d95b08c1d6b5	Selin Demir	\\x0d9554fd3466e004206ae1bf81d3fb31	f
6256	\\x266538028801a646c04e6458a6fbac0c	Burak Demir	\\xd4a57bbf89be8ac3d5f3e746e54c1ff9	f
6257	\\x6a715edba90f0b3731154ce684dbc643	Deniz Demir	\\x69af788a2f1c9e1f14fc847da5c8f1a9	f
6258	\\xe2701a07e1a76c4a1bdf960aa09de92f	Ali Şahin	\\xe50cb18902e60e0f683057c3bc9878e6	f
6259	\\xe97a77c0dbe9f6b3836ed66b065aa74a	Ayşe Şahin	\\xb4e077794a6e57c8b263c18cef420d6a	f
6260	\\xf79973c6dd7c935a378f711edd03bc35	Mehmet Şahin	\\x296ef63922cb04a2a985e268dc81f5de	f
53	\\xc5900c5ea4cbdf295d78e26d141aa166	Melis Sarı	\\x40e79ed540ff089c72ec5f697391e3c1	f
54	\\xc306fc3abf76bb3ee632b5e2de1a8795	Emre Doğan	\\xc229c960e18f7d71c24da658df1103e1	f
6261	\\x26e160fbf2d6c021046c70f6b7e0e2ff	Zeynep Şahin	\\x9339da55824fe52cc2d157d78a88918f	f
6262	\\x5450a3c93a202946f4097d75598dcdb2	Mustafa Şahin	\\xe67707be191c24868c6fdeceaa30583b	f
57	\\xbeccccbeac908e6b2c0f2b4d797aa41b	Yusuf Erdoğan	\\x16750efd0d10614d99a026223d9cb8f9	f
58	\\x151c8ead197adc4ac071a717b59ed670	Zeynep Tunç	\\x952227e458ea4476de5b2b919bfe83d8	f
6263	\\xb5b023a4dcbf470799b2bf4b15ad8828	Elif Şahin	\\x1e6ea77dfd0d02d2c52b9842bc4662a9	f
6264	\\xf07a5f375833a419a8504caaab037c54	Ahmet Şahin	\\xe763772c1d260ce3cabe6a19802ed72c	f
6265	\\xc92f81f55fdafa4a4563991c52c6dce8	Fatma Şahin	\\xdaf1cae0f500a9190882283d362781cd	f
6266	\\x29f844060ecf6926b861957244d574a9	Can Şahin	\\x9bd77322bd19c984ed101380b8600430	f
6267	\\xa65fd24005dc17e57b64bf0a35a4a208	Ece Şahin	\\xa2d60d3b9ee56b0a565e32570a5e1082	f
6268	\\x3c9fb6d345d59eb292b7242c5e2360b0	Emre Şahin	\\x9f0d0b42d68830c7ecd7ecbe0113916c	f
6269	\\x223faa114d787e6c669451b50713becb	Selin Şahin	\\x85d0820dc07d8051b78572f720daa6f3	f
6270	\\xcfa187a2b7734f0659236a0eb78a7f9e	Burak Şahin	\\x4187da9ebf6b155ae05df2a65180bbda	f
6271	\\x7dea7c59890fddc6667f3a252d45414b	Deniz Şahin	\\x588536fa61cd18beaa664633bd3c12c2	f
6272	\\x3e366b005644bb723237daf6b6b214a1	Ali Çelik	\\x47c59d4e7b5510e16f82be5a02e7f139	f
6273	\\x26c04adc1f1ed4c2f1e1cd51aa92e107	Ayşe Çelik	\\x6b445ce778d62485f5c99795c6b9a1dc	f
6274	\\x5620451a67ff6153208bf45f1a4c617e	Mehmet Çelik	\\x9867a6a369228e4f1d143dc4d66c936b	f
6275	\\x9ce9c55e983fbe5eed2056e2f73ff6e7	Zeynep Çelik	\\x956880099c5e3f695e65a0466c8364f1	f
6276	\\x9c0af4d4b0bca83f30d37e85db723c56	Mustafa Çelik	\\x5aed3e33cfae6ff004d23e10e7922ed4	f
6277	\\xdf828c3aea7d3390f4ac1d1e7dff7900	Elif Çelik	\\xd4b28a682823523df787f3eed1739df6	f
6278	\\x9f022a1f51e3a2d4c68eae9f0ff13c32	Ahmet Çelik	\\xa2edfaa11384ae0bb0e130f8e0866840	f
6279	\\xfa5589d91bd93fb28506d6744d92178d	Fatma Çelik	\\xa3046fc88a54d29183b1de724a954964	f
6280	\\x1739c116c3b929c36168227fdaa732ff	Can Çelik	\\xfe3a2a7194e1c101595376abf3efcb50	f
6281	\\x9f77a024318c8c47b6b7acec7a03e8a0	Ece Çelik	\\x51b0685a44d1884295cb4a921e533e8b	f
6282	\\x8b80a9403ed64ed961e17c450ae6acc4	Emre Çelik	\\x0f54af4bd4f5ad73fccf9ee85dfbd5e3	f
79	\\x8993729d0da5a9714a5902232957d0ee	Serkan Toprak	\\xe7598c7cc4665289f3237a35c4c2198e	f
6283	\\x968a18dc00a9f6c0c6d1edc96f8a8d28	Selin Çelik	\\x1d6c732a3533d80a3b60bd51e7adc4cc	f
81	\\x8e61749b9e51d8908ae54e23a3dbb3c6	Mehmet Uçar	\\x5ee08a6b921b15afb3b2bbd82154036a	f
82	\\xf534bc13d01fcd2d1401fc424e2562fe	Onur Öztürk	\\x40c529e3409a60c8f76d2a8413bd2b81	f
83	\\xe77b30549a65ddb59bfd401680d34be4	Büşra Aksoy	\\x0f8c16525965d164bb142b003e66ceaa	f
6284	\\x52b9d4dee93df8b2f8bc997103435b83	Burak Çelik	\\x7c221f0ddc9ac5b866ac5cc0d5e3684c	f
6285	\\xc0f5bfcc19acea5cfaca2251fbe278ec	Deniz Çelik	\\xf47acda2f1dd6eef4cb156e011e3bb61	f
6286	\\xc41a5a4e16576492b7b68247b2c4f692	Ali Yıldız	\\x2580441585aaaf140750cfdf8c923bda	f
6287	\\x386206fda59056f8216ea6589a604372	Ayşe Yıldız	\\xd8ff97e9b460958fa020fcaddbb40d4f	f
6288	\\x598806ba258e5d4f9e85b495874bf4e3	Mehmet Yıldız	\\x195345040a9628dc0e5eea55c1eda042	f
6289	\\x9e6e21ae5579639663c9ae5e11f60cad	Zeynep Yıldız	\\x456a30d182cfa8d0c958168df98dfc40	f
6290	\\xd134a648a6c7257ebac0dbffbcdf8158	Mustafa Yıldız	\\x804552bc4e412e2b15240fe95a2356a0	f
6291	\\x7c93c9c3c875d1d3c4c1901e1a0b2d40	Elif Yıldız	\\x0714c6939ce44e2ad7e740441fc1f3df	f
6292	\\xeaa7612edeb6a679cc7d18e6d3bd72fd	Ahmet Yıldız	\\x60af18f2886a410dbaa9204d08566509	f
6293	\\x1de5ea1a48eb8a737850a376e3bde21e	Fatma Yıldız	\\xd2d156146f194e5d5cb5559fa996f470	f
6294	\\xf29cf387ad3ecec59fb5d3622548d808	Can Yıldız	\\xa9290d6386f9b432ed37f542e1a259a2	f
6295	\\xa632a01bd98b37951f23d9134a719db9	Ece Yıldız	\\x2149d41a459d645662a9e868735be823	f
6296	\\xf4fc21d3fab4dd3e50d62a905021f167	Emre Yıldız	\\x50e2ba8747cc8c7795b6c43e254eed0c	f
6297	\\xaf9011d09c00bcc94955cb45706e775a	Selin Yıldız	\\x110ba251a557f22f4b31eff40a7a2203	f
6298	\\xb60b5648eaa6c290f0938de5cbb531a6	Burak Yıldız	\\xf33d9d82efbfbd1d64175e2cb155c94c	f
6299	\\x25180d74d91fea1a25aeeea7af2fb9d6	Deniz Yıldız	\\x2888b92ae320ac057e90869eb5f3c43c	f
6300	\\xe2eb52e0531e074bfa56dbda4f07f377	Ali Aydın	\\x431cd204b586935d6f1700b4eb5c7870	f
6301	\\x10d4b4e3c8854f4a07c3a962f9d104e1	Ayşe Aydın	\\x04f2d4d549d2ca654854e3cd418b2fe0	f
6302	\\x8ba848cd9646401c10a01e34dc538883	Mehmet Aydın	\\x5e1a6663c9e9328760dc394a571bf740	f
6303	\\xd22080ccd462f14ed5ab8b4955093e06	Zeynep Aydın	\\x051e8888fb65d48d672ab0706dc12fb8	f
6304	\\x107beb5ee2234da1a5a4d932efa49fef	Mustafa Aydın	\\x002daafc5e3a716e518782e7f26beee9	f
6305	\\x33eaed076421b82b1e00db1882ff48dc	Elif Aydın	\\x8b71f16009cddcc35321ffff96c48685	f
106	\\x272d81d53cf6360ffb761edb098d35d1	İbrahim Koç	\\xeae9a1a715bb85aa5047cb63ed59802f	f
107	\\x0c76249e323ac5f8911d8befeb00c0c4	Kaan Bozkurt	\\x0204a20e29c83516eaae7467b2d06251	f
6306	\\x095aa1dd58a3b5ecbacbf896ef0baf84	Ahmet Aydın	\\x9d4f1622d78f88f22b55dae958676a1a	f
6307	\\x41eaced00381deb77f2cfd87117a110b	Fatma Aydın	\\xfd8b8fdf18951b6a472e8be968a77390	f
6308	\\x4dcb4a182714e4de8e51ed6186d9709c	Can Aydın	\\x3ba6071b087cb38bac669fc1fe0c96b4	f
110	\\x839abcba6cadfcc834466a33a9bee1c9	Deniz Çelik	\\xa9a30a90ebf5d420a600cfbd327bfe59	f
6309	\\xee94aba2a0df059c423eead1a1ae340c	Ece Aydın	\\x0ebd3fe1e18f538b7bec1049fb0d206a	f
6310	\\xa24582215fae470c34c664c981431e3a	Emre Aydın	\\x4ea5fcc908b86ba6548f73be5a414347	f
6311	\\x49e7d21d50673bc47eb7994ba3cefb57	Selin Aydın	\\x2d24699510bfc7ecaf546ec8545c3c06	f
6312	\\x9cf72e92eb7b895e48ac6d77fc3fc48d	Burak Aydın	\\x7080fca5ffcfa76ec0d3f638a7735598	f
6313	\\x8e75bed9618cae031d9e4dd8f4ad4491	Deniz Aydın	\\x094d36a6cedca8867b20147423f39eae	f
6314	\\x17040fc19a66a400f0bebd4e229f8dcd	Ali Öztürk	\\xddfae8c696116781d4c6b5a80fba9df5	f
6315	\\x821db2863c5eec0ab53a48d2fa8e90af	Ayşe Öztürk	\\x707dfc4d73b1173426340e4b6ae6e601	f
6316	\\xc608eb8efe15668b2c129fc6f049a43a	Mehmet Öztürk	\\x7e1eb98130714999a770eb7a9c3afddc	f
6317	\\x83d35c6eefa98321dedb349a4f9d665f	Selim Gezer	\\xda64fa1068606f9e49694d14c8dec98b	f
6318	\\x81a2adabf5274150d6fc40f9b86f69d5	Nazan Hızlı	\\xacb657c8f6f67e38919f38e65122320f	f
6319	\\xea1d540370f65fe7022431d5265b4cd0	Orhan Aktaş	\\xe815f31e4ebd99591b48431125addee3	f
6320	\\x6804277baf594a5d707b01018376a29c	Berna Bayram	\\x20d3bf4c927086930b2a2c2acd1c585c	f
6321	\\x0dbb3718f8025bb5c9adea17c66d7f9b	Kaya Çınar	\\x28e065359676de06942108d8ae515704	f
134	\\xfd7cafeaf343d1c45f51e5c3045ebd0d	Emre Aslan	\\x91102f527cc091320f7e139a1ea13d41	f
135	\\xa2ebafeebed0a5e30d203d30f892e5df	Elif Uçar	\\x540cedad02414cb4ea1174f894b66ed7	f
158	\\xe0b030f18de0555b5c50a166ba48fe66	Mustafa Özer	\\xe37b0625d6dd0acefb133f05ff41216f	f
159	\\xd325264877f2681165af77d524076e94	Serkan Keskin	\\xe1ab8dc3a9fc653d3231bc16271a7623	f
162	\\x54f92ac8fdda54620dd3099479e9032a	Onur Özdemir	\\xef02c15cc7bb3bc5e984d7657e4d1cae	f
163	\\x6fa9417930adcc0df14eab38b073a5f7	Büşra Tekin	\\x5c6cd8793912f20d86edb87a4ce5e101	f
184	\\xb209535a22374252e6dfc5765b1ef644	Ayşe Aksoy	\\x44e510a4793568aa76a0d81683ee72c9	f
186	\\xce8417076f1dce8121c44bdecf2ab4a4	İbrahim Özkan	\\x501f4112f1eb3e1c153fb1aafac9a209	f
187	\\x44d4ae6a5ebca8a4fb49c116b71ea307	Kaan Avcı	\\xe4bc4202c1e28012640afaf54a0ebd2b	f
188	\\x99cec63c7043f6a9858963045b980331	Pelin Kılıç	\\xee836009a3e35ab495c5a702963ae062	f
211	\\x6569c792cfb31c03f0b4b42651b287fd	Burak Çelik	\\x50beb4d81e4e5dbff7695807280d7e75	f
212	\\x3f09f5c1ecac03c4eb2c29928e0c63ba	Emine Özer	\\x29e0c7bad0ad133cb55fbacfcc12bc22	f
215	\\xa569905ce71254dcd06383bf6487af26	Elif Güler	\\xd675768f287ce570e7a22213ad7c8158	f
6105	\\x166de7298e54102d42e3b17020d39802	Deniz Çelik	\\x24fb69366bc77b8d8a53d67e481863b6	f
6106	\\xa647b79b82b3b470c90aa63f54609552	Ali Yıldız	\\x3e0cccc126635570bc5adcae2845358b	f
6107	\\x376bf6168ba30963fbd18920bf1a0278	Ayşe Yıldız	\\xe29c7ebd9b31dc4cd2d93d2864d86a86	f
6108	\\xd916829ab85ca6155f21d7df8c475299	Mehmet Yıldız	\\x567673a58cfeb5ab4cd66a59991614f9	f
6109	\\x9b37be80876a864e12d8d4b8fea7ed23	Zeynep Yıldız	\\x20227701d3132e6ff40adab7447dd589	f
6110	\\x4aacf5439aa4f8bae328588eeac64f70	Mustafa Yıldız	\\x4972a113e87a78276ec7f28d74d314ec	f
6111	\\x5399f99a0a80b0ea71133a1af65333aa	Elif Yıldız	\\x0a39981deeea4815b10b24a55b811fa6	f
6112	\\x9ed16e5d3f23b2868df9d583b7f8fd15	Ahmet Yıldız	\\x14facbd79188d298fb61238203b15a86	f
6113	\\xfa2b9139110fe9b77ea056fb44d0e42f	Fatma Yıldız	\\xedaf7930b2806562223a04d296ea413b	f
6114	\\x3c2eb41c40b4c9dfaead3b54b2817ccd	Can Yıldız	\\xb00ea5f1b9846a8d965d3bd1742887d2	f
6115	\\x6fa7bc8f7d5e92c5908d0e7b6da3b708	Ece Yıldız	\\x443313af4f0813d306845c898915993b	f
6116	\\x5b90066830dd04203a7660917cb4d266	Emre Yıldız	\\xfaf986fe0cd303548a8448b34b87a6c3	f
6117	\\x61b36451537e86a6652f7219be5dbb96	Selin Yıldız	\\x4690333aff87ab5846833f6fba6ff88c	f
6118	\\x5525060f7bb30fb59c7ecca24e12a7f2	Burak Yıldız	\\x8f959413a013595b205dadf3496b65e0	f
6119	\\xbce8b7de89c59d8e4d3e9056c50bd491	Deniz Yıldız	\\x80b1538d7fac1c982b8e4787c2651e49	f
6120	\\x3ca0a2298296f5cac2f324f69f14ad8c	Ali Aydın	\\x362324a3111c0c250e1804ab493ac21a	f
6121	\\x1dba334bdb018463c5a4d3d8fafee86b	Ayşe Aydın	\\xe7ebe0cd8768c95ee213f202808d0d1a	f
239	\\xfe2c40d6739129211b8c6b446e8e55bb	Serkan Yılmaz	\\xe30a31756b0df133909b3b6079486200	f
240	\\x6e70cf7e5b3ef8df9e02bc24c646afd1	Selin Kurt	\\x015f9a4b8d5829c7a13d51403549e161	f
6122	\\x8dcdf5b68fd2c7b8dc447913b3c3f84a	Mehmet Aydın	\\x6bbbf7352def252aabca5d4afb721b39	f
6123	\\x1ddaecf92aeb0305411d67be382a6e1f	Zeynep Aydın	\\xc88cb2595f4b459871abee311217419f	f
6124	\\x1b8c476ae166f400e1c8fc03219c8345	Mustafa Aydın	\\x28b5361c3e2291dc0ddbe0ec46aee8c5	f
6125	\\x2983e7510040ae426ed543f6df9d60b7	Elif Aydın	\\x7e7ad27fd068e3cb599a7c460d91effb	f
6126	\\x17d65a05c70b5674f6f046f138e4afef	Ahmet Aydın	\\x871fdd444a8470e11043d3177c108b1e	f
6127	\\xc162b524b85844bae1ef608d12480f13	Fatma Aydın	\\x0e98dea00fa0024630f8a187e3be6880	f
6128	\\x9de08909fa467a9987d18d1d24aa180f	Can Aydın	\\xf8fe637dea43d0cd3278882e59c6e84a	f
6129	\\x5bcdd4766da14c9b3616eb765e15aae7	Ece Aydın	\\xc966db6034cbf0ef5f8c4bd6624bd4c3	f
6130	\\xd24c63cab326c96d6d86b94cce46b7d0	Emre Aydın	\\x3ea7b9c115b014bffa479c7ea72efa1c	f
6131	\\xf96eaa03b51bac0101ab454652beea45	Selin Aydın	\\x38701f6b98ca4d9456bc4644541cf70b	f
6132	\\x99aaa5d7fad7d33bd7330e4c79d3b7dc	Burak Aydın	\\x3c5b68a67fd1ea450507c3dd15742316	f
6133	\\x4ca9402adfd70c52e9b74bcf27c63cdb	Deniz Aydın	\\xee7a66834b8c16a7792bac98fffa096b	f
6134	\\x6572101fa1906752af6b501b0bf17a5b	Ali Öztürk	\\x5df35aa915145b9684a2d59e46dcbe05	f
6135	\\x4cde393cd50f66765f477f393f8b9c5d	Ayşe Öztürk	\\x8ceeab78b6aa27ef70b7cd252f5940d1	f
6136	\\x4162d89f5039b8ab989d16f073ad41d4	Mehmet Öztürk	\\xa66c160ced1b5f12e8b27a9d5f7a793a	f
6137	\\x566be0440887a5ef8003fb03e4bb2402	Zeynep Öztürk	\\x2a9ff5e6f7652ca95112ada3bef7f409	f
6138	\\xe04ed5a7271a27b62a745ac6ead88137	Mustafa Öztürk	\\x5ea3b2212380598e18dd85704f0024d0	f
6139	\\xc23f3c958111decaba346ef6f6ba5e1b	Elif Öztürk	\\xc5a10048d3f350adad30ddd41383217b	f
6140	\\xb0278d63060107d20b98c6a92f70f3b5	Ahmet Öztürk	\\xfc78014ad058bffc4025de3092c5cb32	f
6141	\\x91366f68989ef273c19d58e69209c312	Fatma Öztürk	\\x9b1353d5148fac6a9fa365db0f5ac499	f
6142	\\x7bb506ca18670b6afc9452a89557be71	Can Öztürk	\\xe972a7c18ec4857ea81611f6324ff60f	f
263	\\xf48b201c24bdc0cb5f4c438aea0fbc66	Murat Özdemir	\\xf35dfea54ee08662c7386da32d952795	f
264	\\x11c2c45420b0c8b8a9d57e9f7aa2ca52	Ayşe Tekin	\\x1f4f54a91695a49f14e4077165ee87ab	f
267	\\xd7672285878cc2796769820fec591438	Kaan Ateş	\\xf33b2c69cb3ed45d9c35333f3eb5ea1c	f
6143	\\x60e03128ef9971d985e476616c223f91	Ece Öztürk	\\xb0276aaeafa69efd398262fa12ff9258	f
6144	\\x64f8b848ee0525cca18806d8f7494b86	Emre Öztürk	\\x71bd707e913ea8d682a74489457b99d8	f
6145	\\x0e1165a05d531a188d33999811a6a322	Selin Öztürk	\\x82701de7367d5e82ff7ce707c1001f68	f
6146	\\x8c069b06b969664168bb35b3c2f8f2b8	Burak Öztürk	\\xf72f43522112e3eea10df082aa5d5a39	f
6147	\\xcd9465c36c1474a29cc329dd67586e01	Deniz Öztürk	\\x8006476096cf5d3534b2f062e35dab81	f
6148	\\xa7a146184d54ba37eb452522fb938513	Ali Arslan	\\xd06d9f5b95eb65aa4515a439f567bbc8	f
6149	\\x8a20ed5c9655af7f29484dffd1f37672	Ayşe Arslan	\\x374b4e0c3361957addbac508ba107b27	f
6150	\\x6382633262e9edd36c9e60499c6bb462	Mehmet Arslan	\\x7081655fac8753129198dff2b67b6a00	f
6151	\\x840eeed9f93cc64561db0ee218568ffc	Zeynep Arslan	\\x48fb00ba278f9aceafc5ee9feb1d9008	f
6152	\\x9d754e7be5f25a509d75426aabc656fb	Mustafa Arslan	\\xc823cebe0faef00189faa7f0943a96eb	f
6153	\\x05ba5641aac43b0c5e122855fb414bcb	Elif Arslan	\\x4be444122131226c79b87a6ac0e00aeb	f
6155	\\x44ea2035b15f99da98bbc63b25bb9d2b	Fatma Arslan	\\xfe969ddea36e57c3b130bb702a1e1162	f
6156	\\x7f9e55d41f0cc6d3b5d45a0165aae578	Can Arslan	\\xa7bc276bb7bdc95d16faa50fd269f9af	f
6157	\\xc8f2d18b97f56d05b421b9ae7a5c204e	Ece Arslan	\\xba5f1b901c56c8a3fe1dcf288711452d	f
6158	\\x35940705863b50753363901320b50066	Emre Arslan	\\xaa4a2e77e2ee6e83d5023a3c04860393	f
6159	\\x42bb0ed52f62315d1aa238fd283aa184	Selin Arslan	\\xbb1e485de048654a8de7c51afb312780	f
6160	\\xdf0fd346477e985d5a381966cbf70673	Burak Arslan	\\x7d5094dc995ce3302b6bbb4b2edd43eb	f
6161	\\xa5568771831564a05ad410081872047a	Deniz Arslan	\\x53061dacd7cd17a5b7b9e8e7f21c5b70	f
6162	\\x76503accd8a0d32edbcdddc6ac73c2be	Ali Doğan	\\x70b9e61932642d9966a09687edfbf134	f
6163	\\xd72406734ae4b2371c7070ff54f9072b	Ayşe Doğan	\\xfef420270791bb5453d0ae1f661a9d99	f
289	\\x2ddb7b2419d0b659c83319f5762937d1	Merve Kılıç	\\x19c3ef6c23ed9cb9c25726e3380d8577	f
291	\\x0c2393de8d18f547bacf59633e48f62a	Burak Yıldırım	\\xdbdeda3dee69be0c1e69779ddcac0563	f
6164	\\x2dd893baad0f47322ffbb40213e4f2ce	Mehmet Doğan	\\x20c20609541c0ea7597b80507b324095	f
6165	\\xcbb81a4aae6795e19454a01c3260185c	Zeynep Doğan	\\xf2f0026ee919c0216265c39ad6661106	f
6166	\\xeed8cbd284eb8d65bc4e6343f5af8f74	Mustafa Doğan	\\x212fcbf22ae1789d8c725554a759edc4	f
6167	\\x4ec2c5f3f85575eba55d75b4ec1b46df	Elif Doğan	\\x1496c292c67048b17a942c9148624eed	f
6168	\\x6b65b45a6c00d0bf1c89350cd96abd7a	Ahmet Doğan	\\x7238769f222bf9790faba2dc05e603de	f
6169	\\xe63edcbffc8662631091c3cc824f98da	Fatma Doğan	\\xe85a66a3575f0247d1f95bad5e06ca48	f
6170	\\x07cf91fdb5a018e32656a68f1de9b697	Can Doğan	\\xe029ce8136ab0d91a111a2e992473a88	f
6171	\\x3a7abd3602ffc03cde0fe714776adc98	Ece Doğan	\\x1c00aa841ea69d47fd80c606d6f0b501	f
6172	\\xe1efbe32d38ecd181cf5e90145679af2	Emre Doğan	\\x667a61ccca174deb73606a7b6e31a44c	f
6173	\\x6bcd44fb5880b2aa21ecd73a9f11830c	Selin Doğan	\\xa1be07a925a34e0d335c61693e8c95dc	f
6174	\\xd07111e098a2e43327c41bcf54edd458	Burak Doğan	\\x215dd4b8451ec1d672a7a75f3f710f83	f
6175	\\xbe833cc5cf9a60d7a2bdad7e2a4d2cb6	Deniz Doğan	\\xb625fc66d87f11135ee0b063d0eae2a2	f
6176	\\x847537a46c5303297aa4498953673966	Ali Koç	\\xd34f1c4868db4bfa7493190afeb3ac2b	f
6177	\\x7731534f1741bab94aa53869636391df	Ayşe Koç	\\xb7c3f170b79e7f6f21ee88819fbca0b8	f
6178	\\x6c6e2e232ea1514a83c1f7903b36278d	Mehmet Koç	\\xd88a7d39e38c588d8fbdd74b79c77e5a	f
6179	\\x2ca0da6e152fdb043fda1e5c51efd3e1	Zeynep Koç	\\xcb196aee4f16cd277fcfbb98361c8be4	f
6180	\\x44a1a030540df23f40567c5a951c7980	Mustafa Koç	\\xfe19cbfa4398843af756949825335cd7	f
6181	\\xdb80fdfc767d1aab026c478172caaa9c	Elif Koç	\\xc0a0eff702245f6ac132f70c4923d3ce	f
6182	\\x27b37626da9484f4415bf5671c91b1b5	Ahmet Koç	\\x0c859de4594b22e5b1533b5d9a80fd36	f
6183	\\x0bb9b47bf6108ac3e595e6e3bc5ff3cb	Fatma Koç	\\x3865517c11bc1afbffcca170c9b741f6	f
316	\\x54d0505a3cc4d6c0dd90d0628c64dcc3	Tolga Kaplan	\\x03f8adb294928531079b39a4753c63d2	f
317	\\x2e691279e04ff7b06bd4c31bc89405fa	Ebru Aydın	\\x93953333e2c754086f26c7e1d660714f	f
6184	\\xde3ac66047496b8b0a89c2a3bd7c395e	Can Koç	\\x240fc7e58d328463bdd98a58ef9522cc	f
6185	\\x0a1c55a8e3b4b660c77b9cc01dcd5e51	Ece Koç	\\xa784b4df3cdf42c492278d6faa4804ec	f
6186	\\x26bf27c4412e837b9cc5bbe3ec177bb1	Emre Koç	\\x6cda1d4d01ee774cab23e273aefcfff1	f
6187	\\xfca58c846b9ae9b388fee9d3a58af58c	Selin Koç	\\x0d434c4ab072040042f0499004700080	f
6188	\\xd5c8303f1cb61730c48ced75bc018164	Burak Koç	\\xf71698f8be2b1006f53bb2bda9da06e4	f
6189	\\xbed2078efe4cace33d7859452ed3fa28	Deniz Koç	\\xbed7806a75e4e0b6d0e3b2b63169b723	f
6190	\\xaa1f988ba6920a25bea08db1a491a42a	Ali Kurt	\\x51c95d718da8ebf4e21e3913290870b5	f
6191	\\x8ce3e2cca37c004ef3321f43bcd8ae1e	Ayşe Kurt	\\x0e7c255483312e64d07241bafe2d9a55	f
6192	\\xba1ace93ed04cfbce0bf9fc5d5e567c2	Mehmet Kurt	\\xa496da57e3776968ea34be2d690a3f3d	f
6193	\\xa9d5cb30a9052cb8b3ba12fbed73a69a	Zeynep Kurt	\\xbe4225114e361dcf469ac82812faba11	f
6194	\\xff85309be221dd1c536b86cc101f7dbe	Mustafa Kurt	\\xdddc767da89afda5eedeb30de588e718	f
6195	\\xddd6f2e147c6b3973eef24a1b7ff2544	Elif Kurt	\\xa2b65d69862548ae8ac8f7e728bb8a59	f
6196	\\xc85377c20a9b8e767ed362bd53c46e83	Ahmet Kurt	\\x50387fb18995203a8ad415c3bbe7c141	f
6197	\\xdec1b44d31a97c2f8d3342908853b2c7	Fatma Kurt	\\x8c5ab398ef3a9ed488f19582f22004e1	f
6198	\\x48f908881b309e56e278203681cdaa3a	Can Kurt	\\xb7061cf8588998663495b7c311dd6531	f
6199	\\x2cb174a8b68dcab0b1012e1edf895d73	Ece Kurt	\\x893f267f2a370cac8ee267c71f7cb3e3	f
6200	\\x644c025c9092a7c56e17a0eaf3569a5a	Emre Kurt	\\x23f8807b91361b9dc58fb830cfd7c8e6	f
6201	\\x97c7ddeaaae234b5b88f5e7057fb58d0	Selin Kurt	\\x9776bc05f8d4571979b5b3608f9941cd	f
6202	\\x88dec97733b94e13557e4b258f34a7ef	Burak Kurt	\\xaf344ea0a313205ea71e668a3776cb47	f
6203	\\xeeef18716d165006ab0416453a7027c7	Deniz Kurt	\\x8b2a2d2289d6eb8f2bd9b70e473a66a6	f
6204	\\xb2ffd5805ba131594a063ee9d931807f	Ali Yılmaz	\\x30e61f2c1ab5869fa9d8a9d89fc62c57	f
6205	\\x48a28dcbf2d9092882ebcf9c409387e2	Ayşe Yılmaz	\\x0ef790a9ed2589c8a9e5194ec9bffa5f	f
6206	\\x36e31b336576601eb0dd30508f8f6d3e	Mehmet Yılmaz	\\x8a15c0cc080589c24d72ec57c2828bb3	f
6207	\\x02a16cd5d7dc4c547d927b5e50807d10	Zeynep Yılmaz	\\x3ec7ee892187eeaa2aef29964b94f581	f
6208	\\xdb43a371c80ef9229f3666c0b8e3e864	Mustafa Yılmaz	\\x79265e51df37be7caf49417b7f1fb82a	f
6209	\\xcb99448b6598f9812c587a6879423c66	Elif Yılmaz	\\xee7c9969dcdecce3459c9901be7b71dc	f
6210	\\x20eeae9202be1b67569dab04dbd0d784	Ahmet Yılmaz	\\x3eede1ee4802c19df78eb747de121ced	f
6211	\\xb7a4a588c567e0424441524b372f7fba	Fatma Yılmaz	\\xcb634b3895549efb296046abbc2df6f0	f
6212	\\x60ede0d8ab867a6d6782c38dd1327457	Can Yılmaz	\\x6e68980466178727f21d12689e3d1faa	f
6213	\\xeea1703c21707f1dcfa28f948e2c59f2	Ece Yılmaz	\\x06890d9421ef9bb0f93f2acd4ccf79b3	f
6214	\\x02f3891aa099eec652c7d6993504b908	Emre Yılmaz	\\x6d24b625ae4629ff2c8f5f598b74deba	f
6215	\\x2a72b95384c5ba6b304b6b8c07faf34f	Selin Yılmaz	\\x631754177da1ea818f84a89a722f6c2a	f
6216	\\x5a90276325114210f3d1099e749bc0e3	Burak Yılmaz	\\x37f3b50314a7c130836f04f09fe17950	f
6217	\\xca51d613bf81ece456b5d1c04acb8680	Deniz Yılmaz	\\xc9d20b7093c72510c0e250bdc3538373	f
6218	\\xcff0c3a740ca92b2b1110107679ec4ef	Ali Kaya	\\x736bc142499766f22e714c0ffe5e0975	f
341	\\xafd1d84eb1989fc06ec0722a9ebb6967	Fatma Kurt	\\x5df612b463878664853992a6435068bc	f
6154	\\xf9a1ee7eda110d4ed7b8e0d9e0ef07ea	Ahmet Arslan	\\xc04f830985e05322b4f1435aa041fd85	f
6219	\\x74f7f5540b280e379cc0f087e1bece2c	Ayşe Kaya	\\x77b700202f0ee3ac0f364d2a1dff60fc	f
6220	\\x0aa336758f75be5fa90605637f998725	Mehmet Kaya	\\xa530ddcd67254ea913cf29b897431089	f
6221	\\x3d949a0deea143a0f70490904a1d0fc0	Zeynep Kaya	\\x756b97b1c3db20d68b45085203cddf92	f
6222	\\x1f461f1792ef83c6956acf6e7efa7341	Mustafa Kaya	\\xcdd8c4723a85bd65e1596f5e167adac0	f
6223	\\x05f7402bb7320b0f589a6e601f77ff08	Elif Kaya	\\x82ddfe1377abd186a46257a824efc0a2	f
6224	\\x043c960ed5a87b4f5a9418de84ee6d7c	Ahmet Kaya	\\x0964928f6976deb192da7bcffe13ac6d	f
368	\\x85bc5700dd10282b01fa8919287e5af8	Can Ateş	\\xc3b6c84abde4c0aade39cbb7eefc5227	f
369	\\x305bc110910856def5720e42ad48e298	Merve Çetin	\\xf50960952cecb4b9a9e07694c24293e0	f
394	\\x344da1f988b6e3732ab6f08c92ace5f2	Gizem Tunç	\\x8aeb470f707dccfbf693000643109c97	f
396	\\x60411b21ccba5405b827446841ac5bbb	Tolga Bozkurt	\\xf5f76eebed02d57491b63a3b6d6cc566	f
421	\\x077a34e29f21a51f7a918efcd124e744	Fatma Şimşek	\\xfaecfd3fa6ae8581507217d6e9ccbece	f
422	\\x7f057efd3592f668940871abfcca480d	Ceren Toprak	\\x17961b4c54acad100e2d339300c1eb4d	f
6322	\\x8589155405eb300ed7f3e03267e178f0	kadir	\\x4aadfd9cd1eed396c245b67d33ee6ac7	f
473	\\x036cfe2263a72376cce25af213a877e7	Barış Aksoy	\\x39889c2a7867dd1c8c383ee49c8ca89e	f
474	\\x5eff84ca474b5db9a5488b703a2a72a4	Gizem Kaya	\\x2bf0d8d701b627d88c29e58e565185d6	f
499	\\x806218f35dad325fc9ef1cbe1348a8ae	Gamze Ünal	\\x173fd1575362a2900411c9804d55d7d4	f
526	\\x0e4eaead6696e2ee886cbd573c885950	Esra Öztürk	\\x589e43a18b1daf982ca1319a6800fa3e	f
527	\\x75f8e847e04a0ad8310cb4cf4b2546e2	Sibel Aksoy	\\x69c6e2aa816ec96f91d9c566f43f8147	f
6323	\\x9c14ecbf7f2227eab2aa21e4ca45350d	mehdi	\\xd097358d32bfed7f64940f3776d52d5a	f
578	\\xe1de7aeb4fbb9adde1f39b387bdc1ee6	Zeynep Kılıç	\\xdbee01fcc87a9f6f31837ef743e344b0	f
579	\\x43b904d71931d629f59762397c0051ad	Gamze Acar	\\x8eeb89d89a5960d783c1500294ad658c	f
604	\\x132afd44383bbf59b53c04d89917d173	Ahmet Kara	\\x9e201254531cb29c9bd58fdd5058d6a3	f
631	\\x01e293e9e872d78763a7188edb58b021	Derya Sarı	\\xc3578b00dd6e3cad07f47ff3497d814b	f
656	\\xfc16f783a70a1a90943b77e6e4ae356a	İpek Polat	\\x6b8eb260355fb879a5e00879140eef57	f
6324	\\x68eb00245211c66e66b51ffe9778baab	Emre Öztürk	\\xfcccd4cb52277a65fb7894ac6d60247c	f
6325	\\x1022e74ade4d1f9515c1cb27d7ea5674	Selin Öztürk	\\x3895f7aa7cdd7af5aff9b5c748977a66	f
6326	\\x9f938e81ab451912dd0ad51f08236894	Burak Öztürk	\\x2d0c1856fbffe5d3c8a35f41a4b5b826	f
6327	\\x4695525c7ed0d022d81633d38b18b260	Deniz Öztürk	\\x7bd6964790ddc3e58bd6064caebccc79	f
6328	\\x8cfe3f4607b94d607a1ff5ed4421376d	Ali Arslan	\\x8558bb893ec20cd2ef5f3acdfcc0eb40	f
6329	\\xb7c28f2950434bd40d8c820262b7c898	Ayşe Arslan	\\x40922b6f76ec609ae3192852eb9b811d	f
6330	\\xe4e870685015a8cbc50fab20453d4e13	Mehmet Arslan	\\x89c2ddcedd4a0daac6baa46cb45889f2	f
6331	\\xd0378d7aaa0de5910525d3b580329dbd	Zeynep Arslan	\\x62a70cbd378b908cfe3e188c9bc31f36	f
6332	\\x024bcb54f2b74cfcfaec43e766a0ceb8	Mustafa Arslan	\\x9c7934c5a0c60ac511eef0f73d52fec0	f
6333	\\x2b0d37af179ce1c5fd410287ea3b0893	Elif Arslan	\\xcc2324d8d73174b56c9ad14e6f597944	f
6334	\\xab223cf95f5fd9f3e57d441a69533ef2	Ahmet Arslan	\\x6216b06eb9eba0508ee7165cd32b780a	f
6335	\\x39825bc33edbb3fd7a73ac313b3cf9f6	Fatma Arslan	\\x34954ca5dd7fea60fdf8d7aa04111700	f
6336	\\x421340bfb6b6a2753b14af6665fef61a	Can Arslan	\\x9f134d0a22f06c04c158730366acc7ac	f
6337	\\x036f3288a29827c12e19c04cab7f33e2	Ece Arslan	\\xcb341972613f4e46a9950888764acd05	f
6338	\\x10768931eb59e429b856394fb47aca75	Emre Arslan	\\x4147cfd6d0e683ac84bfceb2e8a35e66	f
6339	\\x982bdcd1e216d42958393116689fa495	Selin Arslan	\\x924175e569aefde172ce2b9033c96ffe	f
6340	\\x72466530b3d251a5575cabc89a8953cd	Burak Arslan	\\x40198c566a7a0adef48fc40a588e063d	f
6341	\\xe77bac9fbb46a128360f2494c55dd7f3	Deniz Arslan	\\xb130a9b5b558cbec81597e73939bc32c	f
6342	\\x08ffe11aa8df42d0fcd17dafc9cfdbf9	Ali Doğan	\\xa2351c2c7a33efd24ce9c2f930b011fb	f
6343	\\xd0f6c0e3f5f915499258b2fcb1a68a52	Ayşe Doğan	\\x254292cc78a4763e7e638680af2f3797	f
6344	\\x6f90fad5c05be16d086230c68feae8f2	Mehmet Doğan	\\x23ed4a99e05534df91644b795229f38c	f
6345	\\x9b3b2b49c4c1518a8519416b96fb849e	Zeynep Doğan	\\xa685e5aaffb37f52a5d78203270c29f6	f
6346	\\x26055bceff65fb1a70b5c003f87413e6	Mustafa Doğan	\\x0108217fc934b08e7d52d7212549088c	f
6347	\\xcd29b4245dad13891008266ef641e99c	Elif Doğan	\\xf313a1c72c469a0408b7bd3cf92cb9f3	f
6348	\\x4cb92a25d20f4350a651a3dfeca1af9b	Ahmet Doğan	\\x5ce7245786634058f2135a75be14cf8c	f
6349	\\x45537c63899038c76959621f53b9b678	Fatma Doğan	\\x106889a667866c100cf4d89511f1a10a	f
683	\\xe943c2fc51c7ac645449b1863ad2ae63	Büşra Tunç	\\x903c242543aa5a9a12e1f1ea57e78805	f
6350	\\x39b0d22e068e6b9e8c032a6e2c06dc4c	Can Doğan	\\x2cef94e1e03a48db5a8bfdacb11f044b	f
6351	\\x93739385a8050aeda88848824632542c	Ece Doğan	\\x8aae6252f8756082132cca0d77470c27	f
6352	\\x0e5cdac70130955f209583948d5c525e	Emre Doğan	\\x2e4e512d4ac4b962f8365aab5512e7d7	f
6353	\\x3233c7c9c2b471e81e7ab81c35e05548	Selin Doğan	\\x75da2b2a9087229acc00ff30a171d785	f
6354	\\xc7068f1e79601f3cbcb2b345818a649c	Burak Doğan	\\x3894372f3e45a1efc735f9e7c2e84162	f
6355	\\x0b410fe629e475e6ca60a1f9fa8b48ca	Deniz Doğan	\\x971945e2893b13068bde62f0ebefa07a	f
6356	\\x2ce10a78ceaf3fad8153141a4dc3f85f	Ali Koç	\\x1c98024b04dc49246803e55e1dd6c464	f
6357	\\x3ca5c6643144fb4a52bac237acac245d	Ayşe Koç	\\xa80093678cf4c30a14b4ebc1dbc8e69c	f
6358	\\x880eb8f35935b9048a147751a60295d5	Mehmet Koç	\\x87a0ea40237c43625a8b92c4d8b62a28	f
6359	\\x7d583bfd2f97e7335dfd89ff43e0ed73	Zeynep Koç	\\x9ec1157f888b69c9bbbbda6ca30b83ff	f
6360	\\xc97f25ffd8fb65c7022a9c79a897d7bb	Mustafa Koç	\\x0e326b5954431c578ed244be9003a4bb	f
6361	\\xad55b547055eeec532eb92ef2deec7e3	Elif Koç	\\x6c54eaf9a5f73a6bba1754073b03f6ce	f
6362	\\x2635278de9d5bee524081a7ea73d5602	Ahmet Koç	\\xbff1ca04bc36381a3732e678ac2598d0	f
6363	\\x8ab2ba7a60ef9976f676d3ec7275b001	Fatma Koç	\\xd666a36a56f8ba2c95b5c7746fb59691	f
6364	\\x4ea2254beaf9ca67e6c9a0b98852fe99	Can Koç	\\x33286ed30ec67929767bac472f826683	f
6365	\\xbe061fdc25163ebe2233a30372a2ebb2	Ece Koç	\\x4391710a5b3af4b6795f63de861e237a	f
6366	\\xa3b3c51ee7c94410981a4cbd9c0ae130	Emre Koç	\\xa44094aeba8c9966970266b718f89936	f
6367	\\x5695e0a45c36ecf894ef78345d095f38	Selin Koç	\\x5f171b2190ee7e29c6df4247b8725fb3	f
6368	\\x2f1cfe5864bed89676d96bf65cf22e43	Burak Koç	\\xd36b229c1bac034a7a4f34d6f2bfbf96	f
6369	\\x8c3c3104914a765845c52fa31d70d76f	Deniz Koç	\\x163b360b56018258b9b2f78038767ecd	f
6370	\\x606d2b8dcbe99b3fe32e347711d2a38e	Ali Kurt	\\xd13de9637388b0f1867dddf5c4d3cd42	f
6371	\\x7d14765970b8fafa8240ecb3e42c19f5	Ayşe Kurt	\\xab9c1b005d40a737f9b779df0404bbce	f
6372	\\x3577c0fdf6ced7b54a1db291e4aa6afe	Mehmet Kurt	\\x8bba00c968f8dd2e54cfa6b25565d62b	f
6373	\\x926bbe708dec2e9f4c8dfa31eb8c3aa6	Zeynep Kurt	\\xbde87e0c2e7134c3e5dea0aee039301d	f
6374	\\x04d2b11d18fd8fbf2df39338f8336fb7	Mustafa Kurt	\\xe03adf6989a03af6baa4bdcd291494c0	f
6375	\\x90f915232b5cd2549044a3fd3fce9981	Elif Kurt	\\x5462cda8ea0d651ce8d5800c9364fe5f	f
6376	\\x783ee06ebca5f153a3aa56bb6a69cc1f	Ahmet Kurt	\\x09d7283525e32c23f03e2cbaf1b2dfe4	f
6377	\\x9e6f715d374c702a15a69efde3d2ee70	Fatma Kurt	\\x1c16b68d46b07bc4bbec6cb023149a15	f
6378	\\xaccccb8b1d8ff36aeb1ecbdd2c16d7f8	Can Kurt	\\x4dd3cd6ac11bbe49a9c886f114a07c0f	f
6379	\\x84039b531b8e40e870ce053516308fe7	Ece Kurt	\\x189be3a0fdb4faaa05502ac5286225e5	f
6380	\\xc3f957748b18a63f3a8a89aca6ad34bb	Emre Kurt	\\x51397196b9eea943f9c0ee0f3dc77b14	f
6381	\\xbd67ca9ea75941b4021fdd926ddacd31	Selin Kurt	\\x917c2cc24b66b7d6be8d18c838cd5d6b	f
6382	\\x84bc7ee11ed53ed5f37341fd7ab08aea	Burak Kurt	\\xd156f8439cd02b10a1c37afad87887df	f
6383	\\x4071d4faceac720788de10553f4945e4	Deniz Kurt	\\x96df3f4643346f6db55a5356906198f8	f
6384	\\x37243f8b2b5627a72ba717ca9c5e7492	Ali Yılmaz	\\x845aae1c74b9bd4fdea2d46c8438521b	f
6385	\\x71f4395178df3408eed9384c8fd89e31	Ayşe Yılmaz	\\xf32aa1015e9be2129c2c65187cc20f38	f
6386	\\x56f31f1662c2c25c5038ba7c10f131d2	Mehmet Yılmaz	\\xa4f15120d2511709acf07c5a10cc63b5	f
6387	\\x09961e1f389eb4b51c6bf5084afef8ec	Zeynep Yılmaz	\\x54cbf44b7a5923de8b989d334f39a2dc	f
6388	\\x0fe018059f4495fee20042f67c16fa09	Mustafa Yılmaz	\\xe9c910a34ca586b8a9a95be8d581fcca	f
6389	\\x05b10f4d25ac248f04cb3511f2085d9d	Elif Yılmaz	\\xbfb123fe173f5fe06b30ecb7ca3fc920	f
6390	\\x11542d1b39be5cbba61b69a530274139	Ahmet Yılmaz	\\x7475ac78bb0bddb2872e9dd20487b2dd	f
6391	\\x8600d6cb8949242f5b96ed95eaf553ba	Fatma Yılmaz	\\x3a3a3f0b7af5793fcac7a108f12b821f	f
6392	\\xd6295cf2ddd4c808d27c60f81a83c4d1	Can Yılmaz	\\xa087dba057f7ca6fa4789ac6fcca14dd	f
6393	\\x81517ed2af65e404e88b68eb26b84d46	Ece Yılmaz	\\xcf8abe31d20aa5aa77f26cca17e57689	f
6394	\\x232d67eba93c46c9d74630943870f18c	Emre Yılmaz	\\xda400bafadd080c2fe29514570afc6d0	f
6395	\\x00429c5436cad3fd2fa1926630b6bb32	Selin Yılmaz	\\x3e5c6e69bf97b9512046ee4331ff669c	f
6396	\\x2d9e10c44ffc4d2f0c1908eec846c954	Burak Yılmaz	\\xba13952f06c73f67cb057b22b4323458	f
6397	\\x1fc2a6bf65d98a98f8b3a41161f14857	Deniz Yılmaz	\\x7985d7fe96ad93a48f5edf591e06640b	f
6398	\\xcc29d39d4dc9e9055ab976430b80faa5	Ali Kaya	\\x8728c7e0991ed59efa900498ae5a7d0f	f
6399	\\x3f1a1974951e32fec2494003ac266879	Ayşe Kaya	\\x08803b5eb9079f7fa370656ba90db1bb	f
6400	\\xeed79aafa254e30d1f22792622d51f2d	Mehmet Kaya	\\x4f396e06fb0c88b760e6935994a1dfd8	f
6401	\\x7dd4692d05f0d8f2fd8209123c070658	Zeynep Kaya	\\xca56060be03ecbda5f77e16fc7a58232	f
6402	\\x4bea395876e9e71273a88e79257faab7	Mustafa Kaya	\\xab613b3434475d2d7b806906e055a6c0	f
6403	\\x607c4a07a0640066924117d3636bf368	Elif Kaya	\\x05a3ac7231600ea9324a28afb2fbe685	f
6404	\\x4988b93be32c760fd5178cfb67a38739	Ahmet Kaya	\\xea957269fe71b43c8c6edf8ee0600236	f
6405	\\x58b93052a3c493772404390a65048288	Fatma Kaya	\\x9718bb3455385724d5e706fc97728fa1	f
6406	\\xe0a5314c477b3d6e040bafa7e272a60d	Can Kaya	\\x3734e9f80bd91cb46ccf0f80fbdd70f4	f
6407	\\xb15b2fa0859d29b54cb2a2b7ac128c1f	Ece Kaya	\\x367539144bd39fbebe2dcd0e2c0e1605	f
6408	\\x48e7a8208116121833566947da74016d	Emre Kaya	\\xec492142f04c18dfb99b1ed16307ce4f	f
6409	\\x229443f161df3a14e84af604bbb7537c	Selin Kaya	\\xc5e98a68f47c02e82d5209f003ce25ca	f
6410	\\x5fb878737d0bedd877b8600cde6840c4	Burak Kaya	\\x9c71a1580558cf0d4324356c5c2f7c7b	f
6411	\\x31e3811152dd56f87df34d0d1e699df0	Deniz Kaya	\\x87060347222f0be2225f894417514a4d	f
6412	\\x1eda5ff097e0fa0e01b45321a006d306	Ali Demir	\\x4701878d83a741f103dfc9220e0ed15e	f
6413	\\x23cd1774d714d04d2504cb76f7b4d84c	Ayşe Demir	\\x4ce56db3b9b752cb3a8682c63c08cc08	f
6414	\\xe5f5e2f81df9cad3927a1d4c6cf319d5	Mehmet Demir	\\xdd9dfcbeba26f1715d64c9e7f08b723c	f
6415	\\xef894e0eb2452471b19546221f498bf4	Tülin Duman	\\x71aa351269bad9927b35e70d1f61e34f	f
6416	\\x913c8131fdbdd2df6398f305cb9e2faf	Rıza Erkan	\\x672b8e4e64d058ec3a02f6d53209e3db	f
6417	\\x3ffe125b3e33df5e50193478b4baec22	Melek Fidan	\\x61b767c422c3fedb774f66bfd0b20746	f
6418	\\x905bb66a42b601da5626babdf5592c93	Cengiz Gezer	\\x4c705ae1a90e861133da08904ea6cf3a	f
6419	\\x84d40368d6c16d96027e328664f05786	Aylin Hızlı	\\xe77af5ace0504c4c0c52bb1a2115510a	f
6420	\\x82c195f08df9305608c671b847806193	Selim Aktaş	\\x325ceb9dd23b4966c83316a7994af6ff	f
6421	\\xf4202a63a54c2588d61d9e6f4e1941c4	Nazan Bayram	\\x5d0a5c24a5c8f79058128d32d1efe177	f
6422	\\xc081b36c0daf5f316041c7eae4e9a700	Orhan Çınar	\\xb919f4e7da02a586fd53b5031f8b7499	f
6423	\\xc254df8a1bcfd287997a52181285bfbb	Berna Duman	\\xf17ee5ac48883682201ded0813742ba0	f
6424	\\xfcbfec9fed97bb882fda063cf0286a7e	Kaya Erkan	\\xd8b511be00abc006df46b3de028a1488	f
6425	\\x08a69cc6d362749392622e9a8adb847e	Deniz Demir	\\x8770a1693616d95ff869c7d2b4fe81cf	f
6426	\\xd590eb77c2407630ad2461d17261768d	Ali Şahin	\\x5227208f3f3084b24434c9f1db3853ec	f
6427	\\xe966b075e94d2e96148ba2d607546b2a	Ayşe Şahin	\\x141fef324d168e06ec58300bc6fdd443	f
6428	\\x5f1eb7566ec96aaeffb1728829a39e65	Mehmet Şahin	\\x30e96b2178b90171adc7b8677d20ddd4	f
6429	\\x54f5514676283ce3d6035629d6bbfa94	Zeynep Şahin	\\xa5d3498698ee1a04e7d9c3abcc622063	f
6430	\\xf990fd660d5bf682ba1b99f5568201d8	Mustafa Şahin	\\x32c9a7114f8ef103d0e577dd46e550a5	f
6431	\\xf85f5be234f35f7e4736a69b6c7c3ce0	Elif Şahin	\\x046a993152e8e439944d921210ab66d6	f
6432	\\x7385693d01b358183677a12607d2c5e5	Ahmet Şahin	\\x94be3edd0f148f49d7ea0fb094de0072	f
6433	\\xbd26d525116913d7673459551112b384	Fatma Şahin	\\x63f01413e4f29b39e1baa1b13fa6d950	f
6434	\\x73e74e21d343e2561fed5110e43c6441	Can Şahin	\\x62575e06baff96430401dd7a9f7a46d5	f
6435	\\xaa716d47a698dff1e5118328575274e4	Ece Şahin	\\x6b25a7d95c2b2750af67db306102521a	f
6436	\\x9ddc92cac641f14a670719d89ce765b1	Emre Şahin	\\x2ed9406953d6319306aa4a036fd5d860	f
6437	\\x3a0e87689f070c261694899e0296b1b1	Selin Şahin	\\x9b58e76746757a999a76f6e72a1eb6f0	f
6438	\\x1aa907d1fb99e3e4d8c0d39d3d26877b	Burak Şahin	\\xa5b8e83b98d92b2ab080b831709a07fc	f
6439	\\x126d8eed6beaa88e24d01224157b5bb1	Deniz Şahin	\\x0a930f3617311a5ad123845bf654cae5	f
6440	\\x35646029e9d8ebffd76dbb9a505dfa88	Ali Çelik	\\x784d3d20a9060492780e44be42ef9f2b	f
6441	\\x4514653777bc0eb4d1ece309bb43d69a	Ayşe Çelik	\\xa2bd9a4bb396e0afd26d76b86edc9fcc	f
6442	\\x2f144cb61168c26058b531af3583525e	Mehmet Çelik	\\xe926161995a122b6c41bdd578c5c5cde	f
6443	\\xa12d514334e05a88f83d76167129f8d1	Zeynep Çelik	\\x0c1f5d7e2e43f9e2e927f7862a189955	f
6444	\\x2345792ad33f09de8f20b71a634c9095	Mustafa Çelik	\\x910f9a03368cf355f1e8838333543f6a	f
6445	\\x3dabf0d5513f91394d11b85b73d78f1e	Elif Çelik	\\x6e223c256f527420034076e9e6af415b	f
6446	\\x04e13138a5a855b990c5d55714ee5e83	Ahmet Çelik	\\x8434b9b6b5318c42edd943a72cbefdf8	f
6447	\\xf8c97c75968afc54ce405851ed46e7ee	Fatma Çelik	\\x9392d0444fa68b6b29e0bfa2f036def6	f
6448	\\x1d3f655f4a56090c396eb0679ae67f2d	Can Çelik	\\x4d46965b6c86b2b6d3f1624d864d1371	f
6449	\\x8d54c1ca75834808990f78d6550657f4	Ece Çelik	\\x3cc0f1ffe2f7a1c468bb872a0b4e19d4	f
6450	\\xe2b49f7ee523f4cbd7689052ab14876d	Emre Çelik	\\xbcce4e6ebeee0c924d512f75f8802eb0	f
6451	\\xcae9fb1af92c4aba83d353f58d2f5bd1	Selin Çelik	\\xd5ea7a8fb887cf322ba1cc692608d071	f
6452	\\x4bf7fd63382900ae51dbd432654fce8f	Burak Çelik	\\xefb7eff12094b6d30f479801320f7db2	f
6453	\\x855261b38441d256daf0f9c4ce58ca55	Deniz Çelik	\\xc9529059fbac4ef49ea48e506fa10d68	f
6454	\\xa502c2434c193687d81662c2ccdb1d6b	Ali Yıldız	\\x97d166aa05f7e6fdcc5f8c4c475c1372	f
6455	\\xb2ae9eedfbd1287b456236782e7de0a8	Ayşe Yıldız	\\x27880e7bbe2646445f26c162837215c7	f
6456	\\xca84f2de940b96925c5cdfb16160da99	Mehmet Yıldız	\\x044a72fa61e4847be60eba6a7d58bed6	f
6457	\\x9dfcc80ed4bf034ec71b4f96c6034224	Zeynep Yıldız	\\xe804cd009fbf06490ca645f0af994422	f
6458	\\x11f5f8870d42e0eace34cdbc79baaa08	Mustafa Yıldız	\\xcbf62f113a40a869e72db1efe65bad7a	f
6459	\\xb726025454c18334122eedcbb4b19d68	Elif Yıldız	\\xd5bc24d7666817653e0f1b70629db899	f
6460	\\x5e1c8d37a385be3fc1e783cf35895720	Ahmet Yıldız	\\x09c7d123e2346fe52fa3062def09a67a	f
6461	\\x4d80a20d0591da583a43bface262a3ce	Fatma Yıldız	\\x3609dc987ee37afeb0f3a425a13f4fc2	f
6462	\\xb29c9b165dc0d6e9da8a1240d5328fdf	Can Yıldız	\\x43a55232b7b4b561d1be2a17833da2f9	f
6463	\\xeaa11826b3294eeef924e503ba093acd	Ece Yıldız	\\xace0a933c195de299d221c6e6171d3c3	f
6464	\\x1cd6cf7e3f08d6036ac28014cfedec02	Emre Yıldız	\\xf1d4047aa59e676e7e7625eedf223116	f
6465	\\x1806ed1eab645535b30d4d1a3edc5869	Selin Yıldız	\\xa7a4679b49e4a9278504a482910389df	f
6466	\\x49ccb06a78890a9c0e4498f161158ee4	Burak Yıldız	\\x1551297e93a0e7bb8d22676b0cf3a695	f
6467	\\x8064a9a3d930d92c105e8ddf91a281b3	Deniz Yıldız	\\x437c944d7e552a0de7856553138c36e0	f
6468	\\x2ca24963fbc9130e71d05fe605dfd41d	Ali Aydın	\\x2943e7f9aeace6097631ac1b8bfa978b	f
6469	\\xf5db8b79cdddc901859aeda0cf3f2b2c	Ayşe Aydın	\\x72dea3bbf231af2764ecdc7dbf634510	f
6470	\\xe3ba2ce5aaf8e75a758f697ae3a1c8fc	Mehmet Aydın	\\x104cd6b613724001e93d7b2b86a6d41a	f
6471	\\x1a7a3ed618e96d0b917c288d2849da89	Zeynep Aydın	\\x594bc0835d066b7cef43bf3e67e42c9c	f
6472	\\xe26f4339b6f532dfc4ce5c1b0a9e6627	Mustafa Aydın	\\x428e8039b91ae167cc21ec869c55b783	f
6473	\\x4b296a2c670fa78edb3ddcd75bd35bed	Elif Aydın	\\xcd1c552885e2101e103537c01f4b5eb2	f
6474	\\x1003ac05311d77d4fdafd8af1a7bdaa1	Ahmet Aydın	\\x9ddf4d5f87f0f8ff0fa00c5a0f505944	f
6475	\\x94dd525b6bac0155e11006ff21838d79	Fatma Aydın	\\x6f604d02ac2c0f16d029fd103b4caf94	f
6476	\\x468c3620ff671ab65c92af96496ebc7f	Can Aydın	\\x3b12928c324e75ed43248ec35f27f0d0	f
6477	\\xc91e487a5ad82afc130aa69ce58c4c8e	Ece Aydın	\\x8033af8a258e53a24c5fee229f92c398	f
6478	\\x042e454f6bd9acad5273b508d4a8dcf2	Emre Aydın	\\x1297dc6eba19e592ac49548e5f87e748	f
6479	\\x716fc7be93bed9b1b20cd259eb8d1403	Selin Aydın	\\xd30d89c21f9fd18ba7b83871e95b4a81	f
6480	\\xd34bb0d5d1152111d565d3d76f6ed167	Burak Aydın	\\x58ea4bd47189358611a4a76836595f7c	f
6481	\\xd04ac6ab6712bab7a2ebbc8cc4583ce1	Deniz Aydın	\\x346719b6074aa1a7d72143d471fd488e	f
6482	\\xb6f7f8c4f0a70db38ee7e42fb51a08ad	Ali Öztürk	\\xbb389ded2c0374522fd1e0254e2139b6	f
6483	\\x38dce760860e5939c9bd089d76863634	Ayşe Öztürk	\\x01f71c1151b0f8d090c6d402064abe25	f
6484	\\xc1da6ac67043c46a0fb87d3369a66f5e	Mehmet Öztürk	\\xc4353ab72b0ad7c441087cf654cead68	f
6485	\\x248097b5c584221f606f6121dedc1110	Zeynep Öztürk	\\xc87b2524c023adfe065cf0db241ee25a	f
6486	\\xe9651a122798f904b889ab6a2c9c6aa1	Mustafa Öztürk	\\x70a7e5ae8de5c86b8bac19224488da40	f
6487	\\x1519d30f0058b4b445fbbb47c558d65c	Elif Öztürk	\\x0d349551035edfc686b656b055a8517d	f
6488	\\x0941ff8b39a8c2771d9bd158b311908b	Ahmet Öztürk	\\x570cbadf41b1db94041fd444b83f6b19	f
6489	\\x9525bb407d9b58c3bd9e0f7677035eef	Fatma Öztürk	\\x0870da34f40ca3b5d64937cc5a5241ba	f
6490	\\x7cb3c9a540d9daf8c6243a725f0a3a51	Can Öztürk	\\x2d9cdcff6563d551c239531d2aba27c7	f
6491	\\x40097bb0d9384d32cdc0e7059930e410	Ece Öztürk	\\x9b89935f937b2b911e260ca78b9aa3e8	f
6492	\\x9ce2e236a2c30fad1466218df898c0fa	Emre Öztürk	\\x39c5c734a16ef6ce44de2818edfb36e7	f
6493	\\xdc31943ca37c153c04230da2196a55ae	Selin Öztürk	\\xe48a10a25f5810fb9cbda0a620c05010	f
6494	\\x25fcd04860d4c904d08a2003b2788e23	Burak Öztürk	\\x4d0c341e8f9496839489f518ab9e0f12	f
6495	\\x2120925fabd779d85c1da9702be6a9f0	Deniz Öztürk	\\x6811b2177d0bd2fd630b89a1b3f80ec0	f
6496	\\x348b589876c50360b9f55a7d9f7caa5d	Ali Arslan	\\xcc5d96ed2eb3b63eb2df602a0096c3b4	f
6497	\\x4c58ecbb7d94098b71b50c177add24ae	Ayşe Arslan	\\x19f80b198a59e0a9febd0902b9091366	f
6498	\\xf240390690a87001b4e0bea7e7f13781	Mehmet Arslan	\\x372c4302da696fd115f62be5845eab2c	f
6499	\\x70e6f28c41867191e366fc9f8c7529a4	Zeynep Arslan	\\x5084c671ff911e09ab12a8c5c83aea0e	f
6500	\\xc74f54ef6f6338796c1212fb9b475ed6	Mustafa Arslan	\\x06f1aa0d28cd98be3cec11e4cb41a15d	f
6501	\\x22857276f55d2e86fc9f447863d4e7c4	Elif Arslan	\\xa2eb2ea351ae16b0b1f8d8f9a5decc5b	f
6503	\\x9d0f4588082031894230e705c6b03ea4	Fatma Arslan	\\x104e90553fda060e20961edeed22eb7d	f
6504	\\x93beac38e1a5d0c5309b8030d6ffa4b4	Can Arslan	\\xe1cf6ec59ff3e386a5d6bd827d4ad235	f
6505	\\xf79c1eaafd6e6bc87a197fe0a2a80cc5	Ece Arslan	\\x8fa18b9a740586428642c65ca6f3fc4e	f
6506	\\x12a4534c36753d273b14986179e8cab2	Emre Arslan	\\x6820b15bb65b00efa28635042a735138	f
6507	\\x295f3617a581554140ad24d37bed7ad3	Selin Arslan	\\xbd3a134f4242099800739aa65e1e3b87	f
6508	\\xad7657b40f1729a9ace4b6995d39f487	Burak Arslan	\\x86c6a02044d6541647e3e49b77e87be1	f
6509	\\xd481f4928044cb02d52bd150f6bc0985	Deniz Arslan	\\xb875659c93861edbe18d13d04f6cc977	f
6510	\\x399dd53f78195b43a513b3563c349cdc	Ali Doğan	\\x425f8bd7decd9efea75a61144af521ca	f
6511	\\xe89328860c2c3785da43d6cfcb72f7ce	Ayşe Doğan	\\x3baf5c8542ef9c27034fbe1e8a286ca8	f
6512	\\x6d983c4a9ce870329de0ead9c0f3dd1c	Mehmet Doğan	\\x6093342301722565a0883e7f1ed2c88f	f
6513	\\xd1ca6cbe206d8fd21560fda9529a68ab	Zeynep Doğan	\\x33520ffe890590ee611b303ee6165e52	f
6514	\\x0d8d7d2d4ef77fde23a4f26a6cd398ee	Mustafa Doğan	\\x4d7e5c66dc52ec55281ef47580ad3f70	f
6515	\\xc6ccd7f0c82518752c2d8593c0f6116f	Elif Doğan	\\x4fe1230050d598cbaf6978e2f4d508db	f
6516	\\xfc86247979c25ffbdf14b0374cc6833c	Tülin Fidan	\\x3356316a3b23ed8527de8267f508bd84	f
6517	\\x7091b48f4572ad5cd627325dca13c5d2	Rıza Gezer	\\x69a1533d0df2519b903ee9be799d171a	f
6518	\\x4ce2c1a1525740b7f8bd2b8c0925d325	Melek Hızlı	\\xdadd891cd79a4b4ba6b9bc992ab9de6d	f
6519	\\x436a72377624dabf3ffc4a30cc8f5c06	Cengiz Aktaş	\\xa9de0cde9b75053b9e3897b4ab84be69	f
6520	\\x589452bfdf4ad6ac6ae3bacdb013fda5	Aylin Bayram	\\x0a773f64bc7564a93d675dfabcb6a751	f
6521	\\x26aa04c142e48c7646cbf47df0d227d5	Selim Çınar	\\x02b18fd6bcb4b44e336487550892c5be	f
6522	\\x900fb2a2392edc2a7390ad2a8eb2bae7	Nazan Duman	\\x31a633fba0a411926600a5dd4b26a5b6	f
6523	\\xf0ba2cd1c3bd2c3700d4edf08204945a	Orhan Erkan	\\xe0b9256a3036bc4927c06a7766d6fadb	f
6524	\\xfe2155e956ceb67edf548cf530dcc408	Berna Fidan	\\xfc856944e0cf521ae26fb479e0d53969	f
6525	\\xd53f94d8e9a2bb66df12f50b703314a7	Kaya Gezer	\\xceea7fc630911a481d612cb071568120	f
6526	\\xb3c0d258b9fedbd02728262797d0f689	Mehmet Koç	\\xc6226dfe1f8533a06f04798014fb9394	f
6527	\\x2f767716822f141a26010c480657ed4f	Zeynep Koç	\\xda41f00cd6b5e546f1087682e9f0a362	f
6528	\\x84781a5acfcd7597a20ca42ddf7b17a0	Mustafa Koç	\\x25c7dbcc4848f88544c7015aebcfd71d	f
6529	\\xee26cb100501d89c338ea2f38f6cecdb	Elif Koç	\\x8b9d2e36cd4aa9f6ca506fd7466c1407	f
6530	\\xe316f93f7a328e924aa1bd1d416fc4d4	Ahmet Koç	\\x95ad1bcd651b9a8be2bacae2dd97e9b8	f
6531	\\x7878ab0ab2017006d7996505e0cb8086	Fatma Koç	\\xeb07048383520ccac4edf3f9580d7304	f
6532	\\x1e19eaad50ac5b7e2afd570e7ee2673f	Can Koç	\\x592a5676516f33a8245cd60b70be9d62	f
6533	\\xf846d6b33233fc66bb42fae489b1e836	Ece Koç	\\x4831786231636007c67cacdb49ec1839	f
6534	\\x54ccca7d17d4c15267c0cc44af2730e6	Emre Koç	\\xfdb4027cd973c36ca4ddb00b04757752	f
6535	\\x328fe4b1e68259299931af22d178c4a9	Selin Koç	\\x6881a82398eb8b9d3ced925273b7a5f5	f
6536	\\xd2ccfc174931d6021b4f2e192bfb1938	Burak Koç	\\xc878bf8b249813adc4fd314ce993b7ea	f
6537	\\x9cf1eb6280d39c941c631696eb732441	Deniz Koç	\\x633da0e8bf5a9c68b2bc37e1e9b26628	f
6538	\\x204a97d004378967fb8d782330491f9f	Ali Kurt	\\xdd7c9e72aa4171327ae95a1e3282ab5f	f
6539	\\x89859c0c6770f980f6f437402d6f9ddd	Ayşe Kurt	\\xed217025d7661c33383a5a9014a3b7a5	f
6540	\\xa54ab8509a960066a257bfbc3b514b52	Mehmet Kurt	\\x54f097c8540b3a4e8bd3f184ff370e8a	f
6541	\\x0381769c271fdd4c108c7f94257d6e08	Zeynep Kurt	\\x1e71597d44a97abc25bb1d51fafd1fc6	f
6542	\\x09f88d72bcbe183132ac74d3df8af6cb	Mustafa Kurt	\\x9a6f6851417fff8a91fd629e5d541403	f
6543	\\xf4d84d85ffc14c9527b2cc32ac13afde	Elif Kurt	\\x6d07cb9dfd32270806c0805a2c63f908	f
6544	\\x052d67553dc492b2e55225cc46e429f1	Ahmet Kurt	\\xfb80c01d13e558a447a830c556fbe404	f
6545	\\x01dc2eeb26882252ac26486c097febc6	Fatma Kurt	\\xa6a32abe4a36cecca121c03319aa8732	f
6546	\\x97219ddd8f5b8969435b2bd255d94051	Can Kurt	\\xc5faa8371a4106bda7021491ad15fe15	f
6547	\\x75ed2ac7478674e0e2696a4e7a9b0809	Ece Kurt	\\x9c3310d1824adffa2fb7a88c8677d9cf	f
6548	\\xf46aab7a0886a4057dd0951fb82378ce	Emre Kurt	\\x75fb7ab172f36f818c738c6275c71dfb	f
6549	\\x695ffa28cc48bd67031b3dd9cc09118b	Selin Kurt	\\x87c9227ac03fb834c76e180049c6fccc	f
6550	\\x5e076c1309b547a8c08f616af2d6bb3f	Burak Kurt	\\x4d0f38b3578a0c7e5b3f27d2278ff829	f
6551	\\x24b3b8fa2f8658c1938fbebfb8b1d520	Deniz Kurt	\\x25f3feb8f26235e8f4302b80966ec60f	f
6552	\\xb288d68888b7bc83d167388a1d9534c6	Ali Yılmaz	\\x3f7b073626681d9c4e1d6282921fb305	f
6553	\\xeb86b8c8aa985c209f47149f42d06fec	Ayşe Yılmaz	\\x1412f5761fffc31d571fe1e94370c22c	f
6554	\\x4f747183c250ea24972e7a8727fdbcf8	Mehmet Yılmaz	\\x8d0ac283258e7fe8506f291de92ad8df	f
6555	\\x7b1e5214f2dee8ce202db3625d5ba6d3	Zeynep Yılmaz	\\x2c87df9247cffe657d2b89395ff1b6a3	f
6556	\\xe0f7502fc173bca5f6024ffc0c4b9b63	Mustafa Yılmaz	\\x8cd993b008eff52eb39aa4a63c500962	f
6557	\\x7ee6db88e3871b45217dacb55c151625	Elif Yılmaz	\\x184b77f076d5d4a2f363c9626f13a704	f
6558	\\x1364249803cc7becbc10ddfaf18bf5dc	Ahmet Yılmaz	\\x16581c3e73044569ef471105322f86e2	f
6559	\\xb563193926c8dac4d7251d7780e2745e	Fatma Yılmaz	\\x351d2599b09f1fbee2ad5a0dad6343e3	f
6560	\\x1c97ea96a2498ed2b262ea3e014fad59	Can Yılmaz	\\x5e94a239bf3b776624d9f1e45a3f950c	f
6561	\\x3183f409afa50004ba1d82790e73bd09	Ece Yılmaz	\\x66157df80acc5a479bd022bc21563214	f
6562	\\xc5c0522fc08dedb01acd22f74f33271e	Emre Yılmaz	\\x975a9a303e7823fb98133ef35ee44334	f
6563	\\x1690d439dde12760d6cdae231f8232ef	Selin Yılmaz	\\xaf968e1c25bbe7dad5fd05e644cc6a15	f
6564	\\x71f2f2dc117d1825b4b4c1e165f7ffc4	Burak Yılmaz	\\x14a62f96c7155c63ab53283c8990a17d	f
6565	\\x2c3223033e38d5ab0de8b73c184ee46a	Deniz Yılmaz	\\x21b3b164cbe421211e0f3ed48f01456f	f
6566	\\xacc18a63ccf4fbf298f59d2a6ee69fed	Ali Kaya	\\xdc8646e78480d6262be2ac0b3af875e8	f
6567	\\x3f1edf56c96b747b13d69c21c6479aaf	Ayşe Kaya	\\xd5eb3e8956027a0cc8dcc0f16e9ba59a	f
6568	\\x48325272707a73c4d25d0b16c5a7717b	Mehmet Kaya	\\x645571b6a8e70ac9bdabe31d6346f808	f
6569	\\xe70dfee50e2fc66bd7f797ccb19f37f5	Zeynep Kaya	\\xba9f6bd03320ec785ff00b8f6362a680	f
6570	\\x3d98ecd012b0cd4f09a8a68d2a434e97	Mustafa Kaya	\\xb0679976e57a7a84d22c6d72ac081d60	f
6571	\\xe232ebaa17a6c77576328009d1d571fe	Elif Kaya	\\x39a8abe7970ade0e10ebbe23c4f18bcf	f
6572	\\xdfccfd95969e62c2b38b0b9302570a20	Ahmet Kaya	\\x6e4932a770ec876445c63ca47af27ac2	f
6573	\\x5e98707dba9ca70b2185ff278a21c469	Fatma Kaya	\\xceeb19062fbf5f01a9fd45fdcea67fa6	f
6574	\\xf9981dc7a36f42a624465880f82e6238	Can Kaya	\\x330f3ed3bb787a438b4b7536249779ef	f
6575	\\xccc96cc202bf62bfb5b61700802be7e3	Ece Kaya	\\xb91cbe6688bc54c55d3d59c4c65b746b	f
6576	\\x34ac2eefa2b5f0711fd0b339b58561c5	Emre Kaya	\\xd573c4ae2d4ec32f432a032d185b2d72	f
6577	\\xf87a680146ddd4a7c2193167c88be34b	Selin Kaya	\\xebae8ef6f551284727396f4bce591dba	f
6578	\\xbdd291f467882e8d3f0871e202527428	Burak Kaya	\\x6226af0ed074cd9fecb20d0a66ec1778	f
6579	\\x923fc4a28d1e2f5929702a5aa6c4303a	Deniz Kaya	\\xf484aa9909b6870a44d51f8476309496	f
6580	\\xcc42ae78f5393327e62b604b6ebc645d	Ali Demir	\\x8f5850fb2a40d18731f5f49bbf378560	f
6581	\\x03953b27db769a055714c2f8c0fa179a	Ayşe Demir	\\xc904bdebff8304b453699817411ca627	f
6582	\\x0bd77ad786717efab1a10406dd38e495	Mehmet Demir	\\x9ef2af47db700413007912e2b1c6a0f2	f
6583	\\x62a9f5d208a686e3132c3fcfd7acc0c1	Zeynep Demir	\\xa964832689de3958d49d67acc8411638	f
6584	\\x79ea07d66770d2c409c051fb2dd508a9	Mustafa Demir	\\x6873b3d4ae656b717d987f80e7f73201	f
6585	\\x95d17c850cae9f0eeb34e07407f526eb	Elif Demir	\\xb5c68fe12e5d67c062053ea867eb611a	f
6586	\\x871d2378e85213212516bffb8ff96144	Ahmet Demir	\\xb5563c6db8f2869a79c1488f333098ee	f
6587	\\xd82d38560ba3fb74793c31d42cb5a44b	Fatma Demir	\\x9ca8d3696fcc3684d94fd3f1327b6cec	f
6588	\\xe5152333f1fe3b7dd434319ccf68cddb	Can Demir	\\x304434404d15092637673bb40524f1b6	f
6589	\\x01f64109373b46ea9dc33efcb5e28940	Ece Demir	\\x591029dc07875825a4da5d0835922467	f
6590	\\x1b51ea7df7f13fe7ad9a8dd9d125fbed	Emre Demir	\\x75d0d9dbe93dc1306daf8907895831bd	f
6591	\\xb029bbee4ca45180db35db4f2f63df75	Selin Demir	\\x26c7b9c9b1145c7dc8df84ccd1bb5a38	f
6592	\\xf7c28fcfee24e8f01c4a8e13fe6bd3bf	Burak Demir	\\x309aef6b185ed679a791b38698221eb7	f
6593	\\x153485704f128d33e49306a36f2e6018	Deniz Demir	\\x0c4c447fe455c4db1925097feec1641b	f
6594	\\x0ee7449f301d0b029332bc4c93869ec3	Ali Şahin	\\x9c8ba0465dfe209e01dccc1b0bc95a37	f
6595	\\xf0fa0fbdfe75e48c0c02df3f1be834cf	Ayşe Şahin	\\xb01e2581e18dd2e0515001c20c21e187	f
6596	\\x5d1b2ca746c7dbe80b2febc50cc5ca81	Mehmet Şahin	\\x02255aea8099a893b930e43fc1d07757	f
6597	\\x712a934c6e55182842100792f6221b17	Zeynep Şahin	\\x2f34097e5c2d0acfb3dd7612dfaf9073	f
6598	\\x3276debbd32e3a4c22b7ea4f988aa42f	Mustafa Şahin	\\xc95234c1f18d457edfb6e04bdc27d7cd	f
6599	\\xb69f0ee26ce22d7b930e30fcd51ac79c	Elif Şahin	\\x4297a23e1de4f25147f741ff41e4c519	f
6600	\\x1e94b3dfaec701e76da474f8f3e60f7f	Ahmet Şahin	\\x03dd10f610295805af3d27c1a9f6c851	f
6601	\\x9bc4bb5cfdb7b93d4192d3cc98c6e851	Fatma Şahin	\\x2fc775422ea20a167289af16643cf5d5	f
6602	\\x8c85869d8870edca8c3194f2948f6fbe	Can Şahin	\\x930ad456232d3c3837b525e88e483a91	f
6603	\\x6881d02da642613f0a09af38c0e026f6	Ece Şahin	\\xbd0ecb9e4e8b3a93bc28b67181b1fe03	f
6604	\\x2028fbee8e7345808299cc4126f98045	Emre Şahin	\\x7a49648f7f26031fed039dc0575b7045	f
6605	\\xc9212f6fa7178f35d992c606d1926246	Selin Şahin	\\xc37ee2eedb3eb838de95fbdba18440a4	f
6606	\\x044cc1bdbb5982e34018858f7cffbde6	Burak Şahin	\\xc2cc68e059faef2c1bd178de5024b698	f
6607	\\xb5cf08d0cf3a84e55478109e2ba0c609	Deniz Şahin	\\x90e85d0bc30848bdeab1d49183fee6a3	f
6608	\\x6df75bbff24c5039a5fd088930e5279a	Ali Çelik	\\x24a547f3540b8eaf86be2975255ba420	f
6609	\\xb8d71df12254a8e8e255dc2b872e97b5	Ayşe Çelik	\\x14a06b560774068d638355d36bf51ed9	f
6610	\\x90f1bc25f5c91bfc4f8f16984835df81	Mehmet Çelik	\\xd5284eb78f7693828e77fa934361159c	f
6611	\\x8b781e9c971919ff061ac7423127d860	Zeynep Çelik	\\xe8253434664e6c07f7597093ce67e34b	f
6612	\\x0fb059397b69eda98d81e8fe1f9cd031	Mustafa Çelik	\\xa99219c64a212c18b77654576d43dcdc	f
6613	\\x6e6be000c49c979a4662b2897423ec58	Elif Çelik	\\xca05ddde81fd61eaf49d33db81ae1f35	f
6614	\\xa296f9ab78a4051d5d3a8b9a6fa9ad94	Ahmet Çelik	\\x1b882a88c3d96245b13826592270cc2d	f
6615	\\x22f3b407336f92f8de68da9412da7550	Fatma Çelik	\\x798dde50b5d6864d5d94b06738c753ee	f
6616	\\x5ff464d266a84db09349461337d7a71b	Can Çelik	\\xfd09b9fafe40e02b8fecccc7da97500b	f
6617	\\x49c138b95707536f895cb33997d63743	Ece Çelik	\\x4835cbef1890d6e9cfbf06f79544af38	f
6618	\\xf2dee51c8bd90861baac5349211d4847	Tülin Hızlı	\\x59d309dffe7b9874d67fceec6cb8b6a7	f
6619	\\xb33d3cf549b9c7efdbc7ea4c4c10e6df	Rıza Aktaş	\\x5e16b6db5f293961abd37c4a03a5c5da	f
6620	\\xe97f4d74a300597c21e13959b379bf0a	Melek Bayram	\\x9d07f29c5538eeb37af8156ecd368ee9	f
6621	\\x326b6ebbdbc17dbc97aab91ae4672960	Cengiz Çınar	\\x15bc265c0617ce5103519fbb71c62ed0	f
6622	\\xa23c86d9bbf533ef04261d166b12a4ce	Aylin Duman	\\xb0089f1e2073a867029c046ce3b8b023	f
6623	\\xfff2f15739f7f4a7ad162b6d44b9432c	Selim Erkan	\\x30db3a9740aa84cbc5859942aec843dd	f
6624	\\x1c69f02d559bf5d7ce103114927d071a	Nazan Fidan	\\xf55ab6612a890c01c75f26b32199f1d5	f
6625	\\x55e94f6bce4d22fc74e40ccec91f121e	Orhan Gezer	\\x734fb52e22c40e8ef04a32ca1c09293b	f
6626	\\x0796612544af92e12dc7708ab25f3386	Berna Hızlı	\\xff4ba915de1c17f80dd42e1d0e394bb3	f
6627	\\xab74354ab7b14e1f760d716201b02d7a	Kaya Aktaş	\\x1a11e8d0ba6347e3f66fe0cac3e9340c	f
6628	\\x7892ea8f53eb4a9e7332087c685a9524	Tülin Bayram	\\x95422286651b7a512b31d67ee40b40f1	f
6629	\\x0147ac8c0a217969287b9742dab4e121	Rıza Çınar	\\x498d65f92815e2654c8c2895beee9ac9	f
6630	\\x9cddaa7dcc2a1cfa69d9742e9c7b48ab	Melek Duman	\\x7105ff66013454896d4fd95df764e5f9	f
6631	\\x1b872a8c2092e9771aa8212f510320f3	Cengiz Erkan	\\xa07e200d80a1b5fa836dcead646fe5e7	f
6632	\\x57e26ac756f32fe09be5e6654ec691b7	Aylin Fidan	\\x2f1b7a422eccde17525f86ed8ad87b64	f
1	\\xd1dafefae9b20f3faa4de0e1967c7af0	kadir onat	\\xd09e862374993ad7334a3b31a0b54cab	f
6502	\\x7956a26cde0a169103830a55fb3f7e25	Ahmet Arslan	\\x7e9358157fd41a31e7374ccafc0e0ca9	f
6634	\\xf40a67b86eb5abb8d26444d4f0a7d7ef	DENİZ KAYA	\\xe89d6519606c2cb1555ce6c91a269171	f
6635	\\x760a11b1054f1f438333f3bc70208541	fdafasf12345678978	\\xd737dde88f418c97af9f89a226abeadc	f
1590	\\xfd0cba2b31df78996c0889ad3cf48cb7	Deniz Kaya	\\xc2fc99c5ba91edc88a6ccaaa140b5aa9	f
6636	\\x70323aa45e12c43e68acd8c969e54775	Deniz Kaya	\\x63e52352b01acf5238fab7b7b452c957	f
6637	\\x708df46490aa09ab55bcd47778385890	kadir kaya	\\x40d97e7c0b205080768a079d1a3a0154	f
\.


--
-- Data for Name: yolcu_talebi; Type: TABLE DATA; Schema: public; Owner: -
--

COPY public.yolcu_talebi (id, bilet_id, tur, aciklama, durum, olusturma, olusturan) FROM stdin;
1	82155	Evcil hayvan	-uskumruköydeki aslan	Karsilandi	2026-12-20 14:36:46.268701	satis
2	82155	Tekerlekli sandalye		Reddedildi	2026-12-20 14:36:58.988164	ayse
3	82155	Evcil hayvan		Reddedildi	2026-12-20 14:38:45.287021	mehmet
4	82212	Tekerlekli sandalye	Kapıdan koltuğa kadar yardım	Karsilandi	2026-12-20 15:32:19.938722	ayse
5	82235	Özel yemek	Glutensiz menü	Karsilandi	2026-12-20 15:32:19.938722	ayse
6	82158	Refakatsiz çocuk	9 yaşında, Ankara'da dedesi karşılayacak	Bekliyor	2026-12-20 15:32:19.938722	ayse
7	82206	Evcil hayvan	Kabinde kedi, 5 kg	Bekliyor	2026-12-20 15:32:19.938722	ayse
8	82194	Görme/işitme engelli	Görme engelli, refakatçi yok	Karsilandi	2026-12-20 15:32:19.938722	ayse
9	82162	Medikal ekipman	Taşınabilir oksijen cihazı	Karsilandi	2026-12-20 15:32:19.938722	ayse
10	82420	Tekerlekli sandalye	Kapıdan koltuğa kadar yardım	Bekliyor	2026-12-20 15:32:19.938722	ayse
11	82468	Özel yemek	Glutensiz menü	Bekliyor	2026-12-20 15:32:19.938722	ayse
12	82386	Refakatsiz çocuk	9 yaşında, Ankara'da dedesi karşılayacak	Bekliyor	2026-12-20 15:32:19.938722	ayse
13	82434	Evcil hayvan	Kabinde kedi, 5 kg	Bekliyor	2026-12-20 15:32:19.938722	ayse
14	82414	Görme/işitme engelli	Görme engelli, refakatçi yok	Karsilandi	2026-12-20 15:32:19.938722	ayse
15	82402	Medikal ekipman	Taşınabilir oksijen cihazı	Karsilandi	2026-12-20 15:32:19.938722	ayse
16	82100	Tekerlekli sandalye	Kapıdan koltuğa kadar yardım	Bekliyor	2026-12-20 15:32:19.938722	ayse
17	82138	Özel yemek	Glutensiz menü	Bekliyor	2026-12-20 15:32:19.938722	ayse
18	82066	Refakatsiz çocuk	9 yaşında, Ankara'da dedesi karşılayacak	Bekliyor	2026-12-20 15:32:19.938722	ayse
19	82114	Evcil hayvan	Kabinde kedi, 5 kg	Bekliyor	2026-12-20 15:32:19.938722	ayse
20	82094	Görme/işitme engelli	Görme engelli, refakatçi yok	Karsilandi	2026-12-20 15:32:19.938722	ayse
21	82082	Medikal ekipman	Taşınabilir oksijen cihazı	Karsilandi	2026-12-20 15:32:19.938722	ayse
22	82500	Evcil hayvan		Reddedildi	2026-12-20 16:06:03.973732	satis
23	82502	Özel yemek	-ketojenik diyet yemeği	Karsilandi	2026-12-20 20:23:06.470896	satis
\.


--
-- Name: ariza_kaydi_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.ariza_kaydi_id_seq', 4, true);


--
-- Name: bagaj_etiket_sira; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.bagaj_etiket_sira', 124803, true);


--
-- Name: bagaj_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.bagaj_id_seq', 24803, true);


--
-- Name: bakim_kaydi_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.bakim_kaydi_id_seq', 7, true);


--
-- Name: bilet_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.bilet_id_seq', 82504, true);


--
-- Name: calisan_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.calisan_id_seq', 516, true);


--
-- Name: departman_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.departman_id_seq', 14, true);


--
-- Name: gelir_onay_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.gelir_onay_id_seq', 3, true);


--
-- Name: havalimani_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.havalimani_id_seq', 29, true);


--
-- Name: iocc_olay_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.iocc_olay_id_seq', 28, true);


--
-- Name: izin_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.izin_id_seq', 18, true);


--
-- Name: kullanici_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.kullanici_id_seq', 19, true);


--
-- Name: pnr_sira; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.pnr_sira', 82504, true);


--
-- Name: sefer_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.sefer_id_seq', 3660, true);


--
-- Name: sefer_programi_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.sefer_programi_id_seq', 78, true);


--
-- Name: sezon_tarifesi_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.sezon_tarifesi_id_seq', 6, true);


--
-- Name: standby_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.standby_id_seq', 2417, true);


--
-- Name: ucak_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.ucak_id_seq', 25, true);


--
-- Name: ucak_marka_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.ucak_marka_id_seq', 3, true);


--
-- Name: ucak_model_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.ucak_model_id_seq', 4, true);


--
-- Name: vardiya_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.vardiya_id_seq', 197, true);


--
-- Name: yolcu_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.yolcu_id_seq', 6637, true);


--
-- Name: yolcu_talebi_id_seq; Type: SEQUENCE SET; Schema: public; Owner: -
--

SELECT pg_catalog.setval('public.yolcu_talebi_id_seq', 23, true);


--
-- Name: ariza_kaydi ariza_kaydi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ariza_kaydi
    ADD CONSTRAINT ariza_kaydi_pkey PRIMARY KEY (id);


--
-- Name: bagaj bagaj_bilet_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bagaj
    ADD CONSTRAINT bagaj_bilet_id_key UNIQUE (bilet_id);


--
-- Name: bagaj bagaj_etiket_no_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bagaj
    ADD CONSTRAINT bagaj_etiket_no_key UNIQUE (etiket_no);


--
-- Name: bagaj bagaj_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bagaj
    ADD CONSTRAINT bagaj_pkey PRIMARY KEY (id);


--
-- Name: bakim_araligi bakim_araligi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bakim_araligi
    ADD CONSTRAINT bakim_araligi_pkey PRIMARY KEY (tur);


--
-- Name: bakim_kaydi bakim_kaydi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bakim_kaydi
    ADD CONSTRAINT bakim_kaydi_pkey PRIMARY KEY (id);


--
-- Name: bilet bilet_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bilet
    ADD CONSTRAINT bilet_pkey PRIMARY KEY (id);


--
-- Name: bilet bilet_pnr_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bilet
    ADD CONSTRAINT bilet_pnr_key UNIQUE (pnr);


--
-- Name: calisan calisan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calisan
    ADD CONSTRAINT calisan_pkey PRIMARY KEY (id);


--
-- Name: departman departman_kod_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.departman
    ADD CONSTRAINT departman_kod_key UNIQUE (kod);


--
-- Name: departman departman_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.departman
    ADD CONSTRAINT departman_pkey PRIMARY KEY (id);


--
-- Name: ekip_checkin ekip_checkin_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ekip_checkin
    ADD CONSTRAINT ekip_checkin_pkey PRIMARY KEY (calisan_id, gun);


--
-- Name: gelir_onay gelir_onay_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gelir_onay
    ADD CONSTRAINT gelir_onay_pkey PRIMARY KEY (id);


--
-- Name: hat_talebi hat_talebi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hat_talebi
    ADD CONSTRAINT hat_talebi_pkey PRIMARY KEY (program_id);


--
-- Name: havalimani havalimani_kod_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.havalimani
    ADD CONSTRAINT havalimani_kod_key UNIQUE (kod);


--
-- Name: havalimani havalimani_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.havalimani
    ADD CONSTRAINT havalimani_pkey PRIMARY KEY (id);


--
-- Name: iocc_olay iocc_olay_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.iocc_olay
    ADD CONSTRAINT iocc_olay_pkey PRIMARY KEY (id);


--
-- Name: izin izin_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.izin
    ADD CONSTRAINT izin_pkey PRIMARY KEY (id);


--
-- Name: kabin_memuru kabin_memuru_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kabin_memuru
    ADD CONSTRAINT kabin_memuru_pkey PRIMARY KEY (calisan_id);


--
-- Name: kapi kapi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kapi
    ADD CONSTRAINT kapi_pkey PRIMARY KEY (havalimani_id, kod);


--
-- Name: kullanici kullanici_calisan_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kullanici
    ADD CONSTRAINT kullanici_calisan_id_key UNIQUE (calisan_id);


--
-- Name: kullanici kullanici_kullanici_adi_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kullanici
    ADD CONSTRAINT kullanici_kullanici_adi_key UNIQUE (kullanici_adi);


--
-- Name: kullanici kullanici_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kullanici
    ADD CONSTRAINT kullanici_pkey PRIMARY KEY (id);


--
-- Name: otel otel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.otel
    ADD CONSTRAINT otel_pkey PRIMARY KEY (havalimani_id);


--
-- Name: pilot pilot_lisans_no_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pilot
    ADD CONSTRAINT pilot_lisans_no_key UNIQUE (lisans_no);


--
-- Name: pilot pilot_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pilot
    ADD CONSTRAINT pilot_pkey PRIMARY KEY (calisan_id);


--
-- Name: pilot_tip_yetkisi pilot_tip_yetkisi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pilot_tip_yetkisi
    ADD CONSTRAINT pilot_tip_yetkisi_pkey PRIMARY KEY (pilot_id, model_id);


--
-- Name: rotar_maliyet rotar_maliyet_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rotar_maliyet
    ADD CONSTRAINT rotar_maliyet_pkey PRIMARY KEY (kalem);


--
-- Name: sefer_ekibi sefer_ekibi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_ekibi
    ADD CONSTRAINT sefer_ekibi_pkey PRIMARY KEY (sefer_id, calisan_id);


--
-- Name: sefer sefer_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer
    ADD CONSTRAINT sefer_pkey PRIMARY KEY (id);


--
-- Name: sefer_programi sefer_programi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi
    ADD CONSTRAINT sefer_programi_pkey PRIMARY KEY (id);


--
-- Name: sefer_programi sefer_programi_sefer_no_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi
    ADD CONSTRAINT sefer_programi_sefer_no_key UNIQUE (sefer_no);


--
-- Name: sezon_tarifesi sezon_tarifesi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sezon_tarifesi
    ADD CONSTRAINT sezon_tarifesi_pkey PRIMARY KEY (id);


--
-- Name: standby standby_calisan_id_tarih_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standby
    ADD CONSTRAINT standby_calisan_id_tarih_key UNIQUE (calisan_id, tarih);


--
-- Name: standby standby_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standby
    ADD CONSTRAINT standby_pkey PRIMARY KEY (id);


--
-- Name: teknisyen_yetkisi teknisyen_yetkisi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.teknisyen_yetkisi
    ADD CONSTRAINT teknisyen_yetkisi_pkey PRIMARY KEY (calisan_id, model_id, kategori);


--
-- Name: ucak ucak_kuyruk_no_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak
    ADD CONSTRAINT ucak_kuyruk_no_key UNIQUE (kuyruk_no);


--
-- Name: ucak_marka ucak_marka_ad_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_marka
    ADD CONSTRAINT ucak_marka_ad_key UNIQUE (ad);


--
-- Name: ucak_marka ucak_marka_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_marka
    ADD CONSTRAINT ucak_marka_pkey PRIMARY KEY (id);


--
-- Name: ucak_model ucak_model_marka_id_ad_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_model
    ADD CONSTRAINT ucak_model_marka_id_ad_key UNIQUE (marka_id, ad);


--
-- Name: ucak_model ucak_model_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_model
    ADD CONSTRAINT ucak_model_pkey PRIMARY KEY (id);


--
-- Name: ucak ucak_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak
    ADD CONSTRAINT ucak_pkey PRIMARY KEY (id);


--
-- Name: vardiya vardiya_calisan_id_tarih_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vardiya
    ADD CONSTRAINT vardiya_calisan_id_tarih_key UNIQUE (calisan_id, tarih);


--
-- Name: vardiya vardiya_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vardiya
    ADD CONSTRAINT vardiya_pkey PRIMARY KEY (id);


--
-- Name: yolcu yolcu_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.yolcu
    ADD CONSTRAINT yolcu_pkey PRIMARY KEY (id);


--
-- Name: yolcu_talebi yolcu_talebi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.yolcu_talebi
    ADD CONSTRAINT yolcu_talebi_pkey PRIMARY KEY (id);


--
-- Name: yolcu yolcu_tc_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.yolcu
    ADD CONSTRAINT yolcu_tc_key UNIQUE (tc);


--
-- Name: ix_ariza_ucak; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_ariza_ucak ON public.ariza_kaydi USING btree (ucak_id) WHERE ((durum)::text = 'Acik'::text);


--
-- Name: ix_bilet_sefer; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_bilet_sefer ON public.bilet USING btree (sefer_id);


--
-- Name: ix_izin_calisan; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_izin_calisan ON public.izin USING btree (calisan_id, baslangic);


--
-- Name: ix_sefer_ekibi_calisan; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_sefer_ekibi_calisan ON public.sefer_ekibi USING btree (calisan_id);


--
-- Name: ix_sefer_kalkis; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_sefer_kalkis ON public.sefer USING btree (kalkis_zamani);


--
-- Name: ix_sefer_ucak; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_sefer_ucak ON public.sefer USING btree (ucak_id, kalkis_zamani);


--
-- Name: ix_yolcu_talebi_bilet; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ix_yolcu_talebi_bilet ON public.yolcu_talebi USING btree (bilet_id);


--
-- Name: ux_bakim_acik; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_bakim_acik ON public.bakim_kaydi USING btree (ucak_id) WHERE (bitis IS NULL);


--
-- Name: ux_bilet_koltuk; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_bilet_koltuk ON public.bilet USING btree (sefer_id, koltuk_no) WHERE (((durum)::text = 'Aktif'::text) AND (koltuk_no IS NOT NULL));


--
-- Name: ux_bilet_yolcu_sefer; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_bilet_yolcu_sefer ON public.bilet USING btree (sefer_id, yolcu_id) WHERE ((durum)::text = 'Aktif'::text);


--
-- Name: ux_gelir_onay_bekleyen; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_gelir_onay_bekleyen ON public.gelir_onay USING btree (tur, hedef_id) WHERE ((durum)::text = 'Bekliyor'::text);


--
-- Name: ux_sefer_no_tarih; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ux_sefer_no_tarih ON public.sefer USING btree (sefer_no, ((kalkis_zamani)::date));


--
-- Name: iocc_alarm _RETURN; Type: RULE; Schema: public; Owner: -
--

CREATE OR REPLACE VIEW public.iocc_alarm AS
 SELECT g.rapor_saati AS zaman,
        CASE
            WHEN (now() >= (g.rapor_saati - '00:30:00'::interval)) THEN 'Kritik'::text
            ELSE 'Uyarı'::text
        END AS seviye,
    'Check-in yok'::text AS tur,
    g.ilk_sefer AS sefer_id,
    g.calisan_id,
    format('%s, %s görevi için "göreve hazırım" bildirimi yapmadı (rapor %s)'::text, c.ad_soyad, g.seferler, to_char(g.rapor_saati, 'HH24:MI'::text)) AS mesaj
   FROM ((public.ekip_gorev_gunu g
     JOIN public.calisan c ON ((c.id = g.calisan_id)))
     JOIN public.sefer s ON ((s.id = g.ilk_sefer)))
  WHERE ((g.checkin_zamani IS NULL) AND ((g.gun >= CURRENT_DATE) AND (g.gun <= (CURRENT_DATE + 1))) AND (now() >= (g.rapor_saati - '01:30:00'::interval)) AND ((s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) > now()))
UNION ALL
 SELECT s.kalkis_zamani AS zaman,
    'Kritik'::text AS seviye,
    'Eksik ekip'::text AS tur,
    s.id AS sefer_id,
    NULL::integer AS calisan_id,
    format('%s %s: ekip eksik (kaptan %s, F/O %s, kabin %s/%s)'::text, s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM HH24:MI'::text), count(*) FILTER (WHERE ((se.gorev)::text = 'Kaptan'::text)), count(*) FILTER (WHERE ((se.gorev)::text = 'Birinci Subay'::text)), count(*) FILTER (WHERE ((se.gorev)::text = ANY ((ARRAY['Kabin Amiri'::character varying, 'Kabin Memuru'::character varying])::text[]))), m.min_kabin_memuru) AS mesaj
   FROM (((public.sefer s
     JOIN public.ucak u ON ((u.id = s.ucak_id)))
     JOIN public.ucak_model m ON ((m.id = u.model_id)))
     LEFT JOIN public.sefer_ekibi se ON ((se.sefer_id = s.id)))
  WHERE (((s.durum)::text = 'Planlandi'::text) AND (s.kalkis_zamani > now()) AND (s.kalkis_zamani < (now() + '48:00:00'::interval)))
  GROUP BY s.id, m.min_kabin_memuru
 HAVING ((count(*) FILTER (WHERE ((se.gorev)::text = 'Kaptan'::text)) = 0) OR (count(*) FILTER (WHERE ((se.gorev)::text = 'Birinci Subay'::text)) = 0) OR (count(*) FILTER (WHERE ((se.gorev)::text = ANY ((ARRAY['Kabin Amiri'::character varying, 'Kabin Memuru'::character varying])::text[]))) < m.min_kabin_memuru))
UNION ALL
 SELECT f.gorev_bas AS zaman,
    'Kritik'::text AS seviye,
    'FTL ihlali'::text AS tur,
    ( SELECT se.sefer_id
           FROM (public.sefer_ekibi se
             JOIN public.sefer s ON ((s.id = se.sefer_id)))
          WHERE ((se.calisan_id = f.calisan_id) AND ((s.kalkis_zamani)::date = f.gun))
          ORDER BY s.kalkis_zamani
         LIMIT 1) AS sefer_id,
    f.calisan_id,
    format('%s (%s) %s: %s. Görev süresi %s sa %s dk'::text, f.ad_soyad, f.rutbe, to_char((f.gun)::timestamp with time zone, 'DD.MM'::text), f.ihlal, (f.fdp_dk / 60), (f.fdp_dk % 60)) AS mesaj
   FROM public.ftl_durumu f
  WHERE ((f.ihlal IS NOT NULL) AND ((f.gun >= CURRENT_DATE) AND (f.gun <= (CURRENT_DATE + 2))))
UNION ALL
 SELECT min(s.kalkis_zamani) AS zaman,
    'Kritik'::text AS seviye,
    'Bakım'::text AS tur,
    min(s.id) AS sefer_id,
    NULL::integer AS calisan_id,
    format('%s: %s — 24 saat içinde %s planlı sefer'::text, b.kuyruk_no,
        CASE
            WHEN b.ucusa_engel THEN 'uçuşa engel açık arıza'::text
            WHEN ((b.durum)::text = 'Bakimda'::text) THEN 'uçak bakımda'::text
            ELSE format('A-check süresi doldu (%s sa aşım)'::text, (- b.acheck_kalan))
        END, count(*)) AS mesaj
   FROM (public.bakim_durumu b
     JOIN public.sefer s ON (((s.ucak_id = b.ucak_id) AND ((s.durum)::text = 'Planlandi'::text) AND (s.kalkis_zamani > now()) AND (s.kalkis_zamani < (now() + '24:00:00'::interval)))))
  WHERE (b.ucusa_engel OR (b.acheck_kalan <= (0)::numeric) OR ((b.durum)::text = 'Bakimda'::text))
  GROUP BY b.ucak_id, b.kuyruk_no, b.ucusa_engel, b.durum, b.acheck_kalan
UNION ALL
 SELECT k.bas AS zaman,
    'Uyarı'::text AS seviye,
    'Kapı çakışması'::text AS tur,
    COALESCE(k.kalkis_sefer, k.inis_sefer) AS sefer_id,
    NULL::integer AS calisan_id,
    format('%s kapısında %s itibarıyla çakışma'::text, k.kapi, to_char(k.bas, 'DD.MM HH24:MI'::text)) AS mesaj
   FROM public.kapi_cakismasi k
  WHERE ((k.bas > (now() - '01:00:00'::interval)) AND (k.bas < (now() + '48:00:00'::interval)))
UNION ALL
 SELECT s.kalkis_zamani AS zaman,
        CASE
            WHEN (s.gecikme_dakika >= 180) THEN 'Kritik'::text
            ELSE 'Uyarı'::text
        END AS seviye,
    'Rötar'::text AS tur,
    s.id AS sefer_id,
    NULL::integer AS calisan_id,
    format('%s %s: %s dk rötar %s'::text, s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM HH24:MI'::text), s.gecikme_dakika, COALESCE(NULLIF((('('::text || (s.rotar_aciklama)::text) || ')'::text), '()'::text), ''::text)) AS mesaj
   FROM public.sefer s
  WHERE ((s.gecikme_dakika > 0) AND ((s.durum)::text = 'Planlandi'::text) AND ((s.kalkis_zamani + make_interval(mins => s.gecikme_dakika)) > now()) AND (s.kalkis_zamani < (now() + '24:00:00'::interval)))
UNION ALL
 SELECT s.kalkis_zamani AS zaman,
        CASE
            WHEN (s.kalkis_zamani < (now() + '03:00:00'::interval)) THEN 'Kritik'::text
            ELSE 'Uyarı'::text
        END AS seviye,
    'Özel talep'::text AS tur,
    s.id AS sefer_id,
    NULL::integer AS calisan_id,
    format('%s %s: %s, PNR %s, koltuk %s — %s%s'::text, s.sefer_no, to_char(s.kalkis_zamani, 'DD.MM HH24:MI'::text), y.ad_soyad, b.pnr, COALESCE(b.koltuk_no, 'seçilmedi'::character varying), t.tur, COALESCE(NULLIF(((' ('::text || (t.aciklama)::text) || ')'::text), ' ()'::text), ''::text)) AS mesaj
   FROM (((public.yolcu_talebi t
     JOIN public.bilet b ON (((b.id = t.bilet_id) AND ((b.durum)::text = 'Aktif'::text))))
     JOIN public.sefer s ON ((s.id = b.sefer_id)))
     JOIN public.yolcu y ON ((y.id = b.yolcu_id)))
  WHERE (((t.durum)::text = 'Bekliyor'::text) AND ((s.durum)::text = ANY ((ARRAY['Planlandi'::character varying, 'Boarding'::character varying])::text[])) AND (s.kalkis_zamani > now()) AND (s.kalkis_zamani < (now() + '24:00:00'::interval)));


--
-- Name: ariza_kaydi ariza_kapatma; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ariza_kapatma BEFORE UPDATE ON public.ariza_kaydi FOR EACH ROW EXECUTE FUNCTION public.trg_ariza_kapatma();


--
-- Name: bakim_kaydi bakim_atama; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bakim_atama BEFORE INSERT OR UPDATE OF teknisyen_id, ucak_id, kategori ON public.bakim_kaydi FOR EACH ROW EXECUTE FUNCTION public.trg_bakim_atama();


--
-- Name: bakim_kaydi bakim_kapatma; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bakim_kapatma BEFORE UPDATE ON public.bakim_kaydi FOR EACH ROW EXECUTE FUNCTION public.trg_bakim_kapatma();


--
-- Name: bilet bilet_satis_kontrol; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bilet_satis_kontrol BEFORE INSERT ON public.bilet FOR EACH ROW EXECUTE FUNCTION public.trg_bilet_satis_kontrol();


--
-- Name: sefer_ekibi sefer_ekibi_ftl; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER sefer_ekibi_ftl AFTER INSERT ON public.sefer_ekibi FOR EACH ROW EXECUTE FUNCTION public.trg_sefer_ekibi_ftl();


--
-- Name: ucak ucak_aktif_kontrol; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ucak_aktif_kontrol BEFORE UPDATE OF durum ON public.ucak FOR EACH ROW EXECUTE FUNCTION public.trg_ucak_aktif_kontrol();


--
-- Name: vardiya vardiya_kural; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER vardiya_kural BEFORE INSERT OR UPDATE ON public.vardiya FOR EACH ROW EXECUTE FUNCTION public.trg_vardiya_kural();


--
-- Name: ariza_kaydi ariza_kaydi_bildiren_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ariza_kaydi
    ADD CONSTRAINT ariza_kaydi_bildiren_id_fkey FOREIGN KEY (bildiren_id) REFERENCES public.calisan(id);


--
-- Name: ariza_kaydi ariza_kaydi_kapatan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ariza_kaydi
    ADD CONSTRAINT ariza_kaydi_kapatan_id_fkey FOREIGN KEY (kapatan_id) REFERENCES public.calisan(id);


--
-- Name: ariza_kaydi ariza_kaydi_sefer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ariza_kaydi
    ADD CONSTRAINT ariza_kaydi_sefer_id_fkey FOREIGN KEY (sefer_id) REFERENCES public.sefer(id);


--
-- Name: ariza_kaydi ariza_kaydi_ucak_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ariza_kaydi
    ADD CONSTRAINT ariza_kaydi_ucak_id_fkey FOREIGN KEY (ucak_id) REFERENCES public.ucak(id);


--
-- Name: bagaj bagaj_bilet_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bagaj
    ADD CONSTRAINT bagaj_bilet_id_fkey FOREIGN KEY (bilet_id) REFERENCES public.bilet(id);


--
-- Name: bakim_kaydi bakim_kaydi_kapatan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bakim_kaydi
    ADD CONSTRAINT bakim_kaydi_kapatan_id_fkey FOREIGN KEY (kapatan_id) REFERENCES public.calisan(id);


--
-- Name: bakim_kaydi bakim_kaydi_teknisyen_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bakim_kaydi
    ADD CONSTRAINT bakim_kaydi_teknisyen_id_fkey FOREIGN KEY (teknisyen_id) REFERENCES public.calisan(id);


--
-- Name: bakim_kaydi bakim_kaydi_ucak_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bakim_kaydi
    ADD CONSTRAINT bakim_kaydi_ucak_id_fkey FOREIGN KEY (ucak_id) REFERENCES public.ucak(id);


--
-- Name: bilet bilet_sefer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bilet
    ADD CONSTRAINT bilet_sefer_id_fkey FOREIGN KEY (sefer_id) REFERENCES public.sefer(id);


--
-- Name: bilet bilet_yolcu_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bilet
    ADD CONSTRAINT bilet_yolcu_id_fkey FOREIGN KEY (yolcu_id) REFERENCES public.yolcu(id);


--
-- Name: calisan calisan_departman_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calisan
    ADD CONSTRAINT calisan_departman_id_fkey FOREIGN KEY (departman_id) REFERENCES public.departman(id);


--
-- Name: calisan calisan_us_havalimani_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.calisan
    ADD CONSTRAINT calisan_us_havalimani_id_fkey FOREIGN KEY (us_havalimani_id) REFERENCES public.havalimani(id);


--
-- Name: ekip_checkin ekip_checkin_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ekip_checkin
    ADD CONSTRAINT ekip_checkin_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: departman fk_departman_sef; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.departman
    ADD CONSTRAINT fk_departman_sef FOREIGN KEY (sef_id) REFERENCES public.calisan(id);


--
-- Name: gelir_onay gelir_onay_isteyen_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gelir_onay
    ADD CONSTRAINT gelir_onay_isteyen_id_fkey FOREIGN KEY (isteyen_id) REFERENCES public.calisan(id);


--
-- Name: gelir_onay gelir_onay_karar_veren_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.gelir_onay
    ADD CONSTRAINT gelir_onay_karar_veren_id_fkey FOREIGN KEY (karar_veren_id) REFERENCES public.calisan(id);


--
-- Name: hat_talebi hat_talebi_program_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hat_talebi
    ADD CONSTRAINT hat_talebi_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.sefer_programi(id);


--
-- Name: iocc_olay iocc_olay_sefer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.iocc_olay
    ADD CONSTRAINT iocc_olay_sefer_id_fkey FOREIGN KEY (sefer_id) REFERENCES public.sefer(id);


--
-- Name: izin izin_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.izin
    ADD CONSTRAINT izin_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: izin izin_onaylayan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.izin
    ADD CONSTRAINT izin_onaylayan_id_fkey FOREIGN KEY (onaylayan_id) REFERENCES public.calisan(id);


--
-- Name: kabin_memuru kabin_memuru_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kabin_memuru
    ADD CONSTRAINT kabin_memuru_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: kapi kapi_havalimani_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kapi
    ADD CONSTRAINT kapi_havalimani_id_fkey FOREIGN KEY (havalimani_id) REFERENCES public.havalimani(id);


--
-- Name: kullanici kullanici_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.kullanici
    ADD CONSTRAINT kullanici_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: otel otel_havalimani_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.otel
    ADD CONSTRAINT otel_havalimani_id_fkey FOREIGN KEY (havalimani_id) REFERENCES public.havalimani(id);


--
-- Name: pilot pilot_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pilot
    ADD CONSTRAINT pilot_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: pilot_tip_yetkisi pilot_tip_yetkisi_model_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pilot_tip_yetkisi
    ADD CONSTRAINT pilot_tip_yetkisi_model_id_fkey FOREIGN KEY (model_id) REFERENCES public.ucak_model(id);


--
-- Name: pilot_tip_yetkisi pilot_tip_yetkisi_pilot_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pilot_tip_yetkisi
    ADD CONSTRAINT pilot_tip_yetkisi_pilot_id_fkey FOREIGN KEY (pilot_id) REFERENCES public.pilot(calisan_id) ON DELETE CASCADE;


--
-- Name: sefer_ekibi sefer_ekibi_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_ekibi
    ADD CONSTRAINT sefer_ekibi_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: sefer_ekibi sefer_ekibi_sefer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_ekibi
    ADD CONSTRAINT sefer_ekibi_sefer_id_fkey FOREIGN KEY (sefer_id) REFERENCES public.sefer(id);


--
-- Name: sefer sefer_kalkis_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer
    ADD CONSTRAINT sefer_kalkis_id_fkey FOREIGN KEY (kalkis_id) REFERENCES public.havalimani(id);


--
-- Name: sefer sefer_program_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer
    ADD CONSTRAINT sefer_program_id_fkey FOREIGN KEY (program_id) REFERENCES public.sefer_programi(id);


--
-- Name: sefer_programi sefer_programi_kalkis_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi
    ADD CONSTRAINT sefer_programi_kalkis_id_fkey FOREIGN KEY (kalkis_id) REFERENCES public.havalimani(id);


--
-- Name: sefer_programi sefer_programi_model_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi
    ADD CONSTRAINT sefer_programi_model_id_fkey FOREIGN KEY (model_id) REFERENCES public.ucak_model(id);


--
-- Name: sefer_programi sefer_programi_tercih_ucak_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi
    ADD CONSTRAINT sefer_programi_tercih_ucak_id_fkey FOREIGN KEY (tercih_ucak_id) REFERENCES public.ucak(id);


--
-- Name: sefer_programi sefer_programi_varis_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer_programi
    ADD CONSTRAINT sefer_programi_varis_id_fkey FOREIGN KEY (varis_id) REFERENCES public.havalimani(id);


--
-- Name: sefer sefer_ucak_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer
    ADD CONSTRAINT sefer_ucak_id_fkey FOREIGN KEY (ucak_id) REFERENCES public.ucak(id);


--
-- Name: sefer sefer_varis_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sefer
    ADD CONSTRAINT sefer_varis_id_fkey FOREIGN KEY (varis_id) REFERENCES public.havalimani(id);


--
-- Name: standby standby_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standby
    ADD CONSTRAINT standby_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: standby standby_sefer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.standby
    ADD CONSTRAINT standby_sefer_id_fkey FOREIGN KEY (sefer_id) REFERENCES public.sefer(id);


--
-- Name: teknisyen_yetkisi teknisyen_yetkisi_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.teknisyen_yetkisi
    ADD CONSTRAINT teknisyen_yetkisi_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: teknisyen_yetkisi teknisyen_yetkisi_model_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.teknisyen_yetkisi
    ADD CONSTRAINT teknisyen_yetkisi_model_id_fkey FOREIGN KEY (model_id) REFERENCES public.ucak_model(id);


--
-- Name: ucak ucak_model_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak
    ADD CONSTRAINT ucak_model_id_fkey FOREIGN KEY (model_id) REFERENCES public.ucak_model(id);


--
-- Name: ucak_model ucak_model_marka_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ucak_model
    ADD CONSTRAINT ucak_model_marka_id_fkey FOREIGN KEY (marka_id) REFERENCES public.ucak_marka(id);


--
-- Name: vardiya vardiya_calisan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.vardiya
    ADD CONSTRAINT vardiya_calisan_id_fkey FOREIGN KEY (calisan_id) REFERENCES public.calisan(id);


--
-- Name: yolcu_talebi yolcu_talebi_bilet_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.yolcu_talebi
    ADD CONSTRAINT yolcu_talebi_bilet_id_fkey FOREIGN KEY (bilet_id) REFERENCES public.bilet(id);


--
-- PostgreSQL database dump complete
--

\unrestrict HEDT2fZImMGXzPu8sLBG64FBcwGTRKVlq6RM1EuTdwV1mwfg6RIlqyJkWOayfUq

