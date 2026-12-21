-- =====================================================================
-- Sunum verisi: yolcu / bileti az ve açıklanabilir tutar.
-- Tutulan günler: bugün, yarın ve sunum günü (23.12.2026, Çarşamba).
--   * musteri hesabının biletleri
--   * tutulan her günün her seferinde 2 bilet: biri check-in yapılmış (koltuk + 15 kg bagaj),
--     diğeri check-in bekliyor
--   * tutulan her gün 10 aktarmalı yolcu: AK402+AK707 (5), AK204+AK703 (3), AK104+AK703 (2)
--   * tutulan her gün 6 özel yolcu talebi
--   * kara listedeki yolcu(lar)
-- Geri kalan biletler, bagajları, talepleri ve biletsiz kalan yolcular silinir.
-- Seferler, ekip planı ve çalışanlar değişmez. Tekrar çalıştırılabilir.
-- TC ve telefon şifreli olduğu için (13-kisisel-veri-sifreleme.sql) anahtar gerekir.
-- =====================================================================
set akem.anahtar = 'AKEM-Jet-2026-kisisel-veri';

-- Verilen gün için sunum biletlerini tamamlar (eksik olanları ekler).
create or replace function sunum_gunu_biletleri(p_gun date) returns int language plpgsql as $$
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

begin;

create temp table tutulan_gun on commit drop as
select g::date as gun from (values (current_date), (current_date + 1), (date '2026-12-23')) v(g);

create temp table tutulan_bilet on commit drop as
select b.id from bilet b where b.satin_alan = 'musteri'
union
select b.id from bilet b join yolcu y on y.id = b.yolcu_id join sefer s on s.id = b.sefer_id
where coz(y.tc) like '7000000%' and s.sefer_no in ('AK402', 'AK707', 'AK204', 'AK104', 'AK703')
  and s.kalkis_zamani::date in (select gun from tutulan_gun)
union
select id from (
    select b.id, row_number() over (partition by b.sefer_id
                                    order by b.check_in_yapildi desc, b.durum = 'Aktif' desc, b.id) as sira
    from bilet b join sefer s on s.id = b.sefer_id join yolcu y on y.id = b.yolcu_id
    where s.kalkis_zamani::date in (select gun from tutulan_gun)
      and coz(y.tc) not like '7000000%' and b.satin_alan is null
) x
where sira <= 2;

delete from yolcu_talebi where bilet_id not in (select id from tutulan_bilet);
delete from bagaj where bilet_id not in (select id from tutulan_bilet);
delete from bilet where id not in (select id from tutulan_bilet);
delete from yolcu y
where not y.kara_liste
  and not exists (select 1 from bilet b where b.yolcu_id = y.id);

select gecmis_seferleri_kapat() as kapatilan_gecmis_sefer;

-- Giriş hesabı olmayan uçucu personel mobil uygulamadan "göreve hazırım" bildirimini yapmış sayılır.
-- Böylece IOCC yalnızca deneme hesaplarını (ahmet.arslan, seda.ay ...) "check-in yok" diye işaretler;
-- yoksa IOCC açılınca bütün ekip nöbetçiyle değiştirilmeye çalışılırdı.
insert into ekip_checkin (calisan_id, gun, zaman)
select g.calisan_id, g.gun, g.rapor_saati - interval '2 hours'
from ekip_gorev_gunu g
where g.gun between current_date and current_date + 3
  and not exists (select 1 from kullanici k where k.calisan_id = g.calisan_id)
on conflict do nothing;
select gun, sunum_gunu_biletleri(gun) as eklenen_bilet from tutulan_gun where gun >= current_date order by gun;

commit;
