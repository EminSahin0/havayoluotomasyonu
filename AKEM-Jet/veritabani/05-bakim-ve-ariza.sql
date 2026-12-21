-- =====================================================================
-- Zorunlu bakım takibi, teknisyen lisans yetkileri ve uçak içi arıza kayıtları
--   * B1 lisansı: mekanik (motor, gövde, kabin donanımı) işleri
--   * B2 lisansı: avionik / elektrik işleri
--   * Lisans uçak modeli bazındadır ve bitiş tarihi vardır
--   * Yetkisi olmayan teknisyen bakım ya da arıza kaydını KAPATAMAZ
--     (veritabanı tetikleyicisi reddeder)
-- =====================================================================

create table if not exists teknisyen_yetkisi (
    calisan_id int not null references calisan(id),
    model_id int not null references ucak_model(id),
    kategori varchar(2) not null check (kategori in ('B1', 'B2')),
    lisans_no varchar(20) not null,
    gecerlilik date not null,
    primary key (calisan_id, model_id, kategori)
);

-- Zorunlu bakım aralıkları (uçuş saati)
create table if not exists bakim_araligi (
    tur varchar(10) primary key,
    aralik_saat int not null check (aralik_saat > 0)
);
insert into bakim_araligi values ('A-check', 750), ('C-check', 7500) on conflict do nothing;
alter table ucak add column if not exists son_ccheck_saati numeric(9,1);
update ucak set son_ccheck_saati = greatest(0, toplam_ucus_saati - (toplam_ucus_saati::int % 7500) )
where son_ccheck_saati is null;

alter table bakim_kaydi add column if not exists kategori varchar(2) not null default 'B1'
    check (kategori in ('B1', 'B2'));
alter table bakim_kaydi add column if not exists kapatan_id int references calisan(id);

-- Uçak içi arıza kayıtları (teknik kayıt defteri): ekip bildirir, teknisyen kapatır
create table if not exists ariza_kaydi (
    id serial primary key,
    ucak_id int not null references ucak(id),
    sefer_id int references sefer(id),
    bildiren_id int not null references calisan(id),
    bildirim_zamani timestamp not null default now(),
    bolum varchar(10) not null check (bolum in ('Kabin', 'Kokpit', 'Motor', 'Govde', 'Elektrik')),
    kategori varchar(2) not null check (kategori in ('B1', 'B2')),
    aciklama varchar(300) not null,
    ucusa_engel boolean not null default false,
    durum varchar(8) not null default 'Acik' check (durum in ('Acik', 'Kapandi')),
    kapatan_id int references calisan(id),
    kapanis_zamani timestamp,
    yapilan_islem varchar(300),
    check ((durum = 'Kapandi') = (kapatan_id is not null))
);
create index if not exists ix_ariza_ucak on ariza_kaydi (ucak_id) where durum = 'Acik';

-- Lisans kontrolü: teknisyenin o uçak modeli ve kategori için geçerli yetkisi var mı?
create or replace function teknisyen_yetkili(p_teknisyen int, p_ucak int, p_kategori text)
returns boolean language sql stable as $$
    select exists (
        select 1 from teknisyen_yetkisi t join ucak u on u.model_id = t.model_id
        join calisan c on c.id = t.calisan_id
        where t.calisan_id = p_teknisyen and u.id = p_ucak and t.kategori = p_kategori
          and t.gecerlilik >= current_date and c.durum = 'Aktif')
$$;

create or replace function trg_bakim_kapatma() returns trigger language plpgsql as $$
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
drop trigger if exists bakim_kapatma on bakim_kaydi;
create trigger bakim_kapatma before update on bakim_kaydi for each row execute function trg_bakim_kapatma();

-- Bakım işi de yalnızca lisansı uygun teknisyene verilebilir: kayıt açılırken kontrol edilir
create or replace function trg_bakim_atama() returns trigger language plpgsql as $$
begin
    if new.bitis is null and not teknisyen_yetkili(new.teknisyen_id, new.ucak_id, new.kategori) then
        raise exception 'Yetkisiz atama: % bu uçak modeli için geçerli % lisansına sahip değil.',
            (select ad_soyad from calisan where id = new.teknisyen_id), new.kategori using errcode = 'P0002';
    end if;
    return new;
end $$;
drop trigger if exists bakim_atama on bakim_kaydi;
create trigger bakim_atama before insert or update of teknisyen_id, ucak_id, kategori on bakim_kaydi
    for each row execute function trg_bakim_atama();

create or replace function trg_ariza_kapatma() returns trigger language plpgsql as $$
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
drop trigger if exists ariza_kapatma on ariza_kaydi;
create trigger ariza_kapatma before update on ariza_kaydi for each row execute function trg_ariza_kapatma();

-- Uçak "Aktif" (uçuşa hazır) yapılırken kontrol: açık bakım kaydı, uçuşa engel arıza ya da
-- süresi geçmiş A/C-check varsa reddedilir. Filo ekranından elle durum değiştirme de bu kurala takılır.
create or replace function trg_ucak_aktif_kontrol() returns trigger language plpgsql as $$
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
drop trigger if exists ucak_aktif_kontrol on ucak;
create trigger ucak_aktif_kontrol before update of durum on ucak for each row execute function trg_ucak_aktif_kontrol();

-- Bakım durumu özeti: A-check / C-check kalan saat, açık arıza sayısı
create or replace view bakim_durumu as
select u.id as ucak_id, u.kuyruk_no, m.ad as model, u.durum,
       u.toplam_ucus_saati,
       (select aralik_saat from bakim_araligi where tur = 'A-check') - (u.toplam_ucus_saati - u.son_acheck_saati) as acheck_kalan,
       (select aralik_saat from bakim_araligi where tur = 'C-check') - (u.toplam_ucus_saati - coalesce(u.son_ccheck_saati, 0)) as ccheck_kalan,
       (select count(*) from ariza_kaydi a where a.ucak_id = u.id and a.durum = 'Acik')::int as acik_ariza,
       exists (select 1 from ariza_kaydi a where a.ucak_id = u.id and a.durum = 'Acik' and a.ucusa_engel) as ucusa_engel
from ucak u join ucak_model m on m.id = u.model_id;

-- Örnek lisanslar: Bakım Şefi tüm modellerde B1+B2; Yusuf Tan yalnızca A320neo ve 737-800 B1;
-- Merve Ok (mühendis) tüm modellerde B2; diğer teknisyenler tek modelde B1.
insert into teknisyen_yetkisi (calisan_id, model_id, kategori, lisans_no, gecerlilik)
select c.id, m.id, kat, 'SHGM-66-' || lpad(c.id::text, 4, '0') || kat, '2028-06-30'
from calisan c cross join ucak_model m cross join unnest(array['B1', 'B2']) kat
where (c.ad_soyad = 'Hakan Çelik')
   or (c.ad_soyad = 'Yusuf Tan' and kat = 'B1' and m.ad in ('A320neo', '737-800'))
   or (c.ad_soyad = 'Merve Ok' and kat = 'B2')
   or (c.unvan = 'Uçak Bakım Teknisyeni' and kat = 'B1' and m.id = 1 + c.id % 4)
on conflict do nothing;

-- Örnek uçak içi arıza kayıtları
insert into ariza_kaydi (ucak_id, sefer_id, bildiren_id, bildirim_zamani, bolum, kategori, aciklama, ucusa_engel)
select u.id, null, (select id from calisan where ad_soyad = 'Seda Ay'), now() - interval '1 day', v.bolum, v.kat, v.aciklama, v.engel
from (values ('TC-AKC', 'Kabin', 'B1', '14C koltuğunun yaslanma mekanizması kilitlenmiyor', false),
             ('TC-AKD', 'Elektrik', 'B2', 'Arka galley fırını sigorta attırıyor', false),
             ('TC-AKF', 'Kabin', 'B2', 'Ön tuvalet duman dedektörü test butonu çalışmıyor', true)) v(kuyruk, bolum, kat, aciklama, engel)
join ucak u on u.kuyruk_no = v.kuyruk
where not exists (select 1 from ariza_kaydi);
