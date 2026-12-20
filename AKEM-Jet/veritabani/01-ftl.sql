-- =====================================================================
-- Uçuş Görev Süresi (FTL) takip ve ihlal önleme
-- Basitleştirilmiş EASA ORO.FTL kuralları:
--   * Görev başlangıcı = günün ilk kalkışı - 60 dk (rapor saati)
--   * Görev bitişi    = günün son inişi + 30 dk
--   * Uçuş görev süresi (FDP) en fazla 13 saat
--   * Görevden önce en az 12 saat, önceki görev daha uzunsa o kadar dinlenme
--   * 7 günde en fazla 60 görev saati
--   * 28 günde en fazla 100, 365 günde en fazla 900 uçuş saati
-- Rötar (gecikme_dakika) görev saatlerine eklenir.
-- =====================================================================

create or replace function ekip_gorevleri(
    p_calisan int default null,        -- null: herkes
    p_ek int[] default '{}',           -- varsayımsal olarak eklenecek seferler
    p_haric int[] default '{}',        -- varsayımsal olarak çıkarılacak seferler
    p_rotar_sefer int default null,    -- varsayımsal rötar uygulanacak sefer
    p_rotar_dk int default 0)
returns table (calisan_id int, gun date, gorev_bas timestamp, gorev_bit timestamp, sektor int,
               fdp_dk int, ucus_dk int, dinlenme_dk int, gerekli_dinlenme_dk int,
               gorev_7g_dk int, ucus_28g_dk int, ucus_365g_dk int, ihlal text)
language plpgsql stable as $$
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

-- Bir değişikliğin YENİ bir FTL ihlali doğurup doğurmadığını söyler (null = uygun).
-- Etkilenen günler: değişen seferlerin günleri ve sonraki 27 gün (kümülatif sınırlar için).
create or replace function ftl_kontrol(
    p_calisan int, p_ek int[] default '{}', p_haric int[] default '{}',
    p_rotar_sefer int default null, p_rotar_dk int default 0)
returns text language plpgsql stable as $$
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

-- İhlal önleme: ihlal doğuracak ekip ataması veritabanı seviyesinde reddedilir.
create or replace function trg_sefer_ekibi_ftl() returns trigger language plpgsql as $$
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

drop trigger if exists sefer_ekibi_ftl on sefer_ekibi;
create trigger sefer_ekibi_ftl after insert on sefer_ekibi
    for each row execute function trg_sefer_ekibi_ftl();

-- FTL Takip ekranı için: bugünden itibaren herkesin görev günleri
create or replace view ftl_durumu as
select g.*, c.ad_soyad, coalesce(p.rutbe, k.rutbe) as rutbe
from ekip_gorevleri() g
join calisan c on c.id = g.calisan_id
left join pilot p on p.calisan_id = g.calisan_id
left join kabin_memuru k on k.calisan_id = g.calisan_id;
