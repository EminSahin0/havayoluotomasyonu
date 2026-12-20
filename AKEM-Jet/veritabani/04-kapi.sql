-- =====================================================================
-- Kapı (gate) yönetimi: uçakların iniş-kalkış saatlerine göre kapı ataması
--   * A ve B kapıları iç hat, C ve D kapıları dış hat
--   * Uçak bir yere inip 150 dakika içinde aynı yerden kalkıyorsa (turnaround)
--     iniş anından kalkışa kadar aynı kapıyı kullanır
--   * Aksi halde kalkış: kalkış-50 dk .. kalkış+10 dk, iniş: iniş .. iniş+30 dk
--   * Aynı kapıda zaman aralıkları çakışamaz
-- =====================================================================

create table if not exists kapi (
    havalimani_id int not null references havalimani(id),
    kod varchar(5) not null,
    dis_hat boolean not null,
    primary key (havalimani_id, kod)
);

alter table sefer add column if not exists varis_kapi varchar(5);

-- İstanbul aktarma merkezi: 4 x 20 kapı, diğer havalimanları: 8 iç hat + 4 dış hat
insert into kapi (havalimani_id, kod, dis_hat)
select h.id, harf || n, harf in ('C', 'D')
from havalimani h
cross join unnest(array['A', 'B', 'C', 'D']) harf
cross join generate_series(1, 20) n
where (h.kod = 'IST')
   or (harf = 'A' and n <= 8) or (harf = 'C' and n <= 4)
on conflict do nothing;

-- Kapı ihtiyaçları: her biri bir kalkış ve/veya iniş için zaman aralığı
create or replace view kapi_ihtiyaci as
with ucuslar as (
    select s.id, s.ucak_id, s.kalkis_id, s.varis_id, s.durum, s.kapi, s.varis_kapi,
           s.kalkis_zamani + make_interval(mins => s.gecikme_dakika) as kalkis,
           s.kalkis_zamani + make_interval(mins => s.gecikme_dakika + s.sure_dakika) as inis,
           hk.ulke <> 'Türkiye' or hv.ulke <> 'Türkiye' as dis_hat
    from sefer s
    join havalimani hk on hk.id = s.kalkis_id
    join havalimani hv on hv.id = s.varis_id
    where s.durum <> 'Iptal'
), kalkislar as (
    select k.*, (select o.id from ucuslar o
                 where o.ucak_id = k.ucak_id and o.varis_id = k.kalkis_id
                   and o.inis <= k.kalkis and o.inis > k.kalkis - interval '150 minutes'
                 order by o.inis desc limit 1) as onceki
    from ucuslar k
)
select k.kalkis_id as havalimani_id, k.id as kalkis_sefer, o.id as inis_sefer,
       coalesce(o.inis, k.kalkis - interval '50 minutes') as bas,
       k.kalkis + interval '10 minutes' as bit,
       k.dis_hat or coalesce(o.dis_hat, false) as dis_hat,
       k.durum = 'Planlandi' and coalesce(o.durum in ('Planlandi', 'Boarding', 'Kalkti'), true) as degisebilir,
       k.kapi as mevcut
from kalkislar k left join ucuslar o on o.id = k.onceki
union all
select u.varis_id, null, u.id, u.inis, u.inis + interval '30 minutes', u.dis_hat,
       u.durum in ('Planlandi', 'Boarding', 'Kalkti'), u.varis_kapi
from ucuslar u
where not exists (select 1 from kalkislar k where k.onceki = u.id);

-- Verilen tarih aralığında kapıları açgözlü (greedy) algoritmayla yeniden atar.
-- Kalkmış/inmiş seferlerin kapısı değişmez, sadece dolu kabul edilir.
create or replace function kapi_ata(p_ilk date, p_son date)
returns table (atanan int, cakisan int) language plpgsql as $$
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

-- Kapı çakışmaları (IOCC alarmı için)
create or replace view kapi_cakismasi as
select a.havalimani_id, a.mevcut as kapi, a.kalkis_sefer, a.inis_sefer, b.kalkis_sefer as diger_kalkis,
       b.inis_sefer as diger_inis, a.bas
from kapi_ihtiyaci a
join kapi_ihtiyaci b on b.havalimani_id = a.havalimani_id and b.mevcut = a.mevcut
     and (b.bas, coalesce(b.kalkis_sefer, 0), coalesce(b.inis_sefer, 0)) > (a.bas, coalesce(a.kalkis_sefer, 0), coalesce(a.inis_sefer, 0))
     and b.bas < a.bit and a.bas < b.bit;
