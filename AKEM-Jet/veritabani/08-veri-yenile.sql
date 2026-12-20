-- =====================================================================
-- Bugünden itibaren ekip planını FTL kurallarına göre yeniden oluşturur,
-- nöbetçi ekip ayırır ve tüm seferlere kapı atar.
-- (Geçmiş seferlerin ekipleri olduğu gibi kalır.)
-- =====================================================================
delete from sefer_ekibi where sefer_id in (select id from sefer where kalkis_zamani::date >= current_date);
delete from standby where tarih >= current_date and durum = 'Bekliyor';
analyze sefer_ekibi;
select * from ekip_planla(current_date, (select max(kalkis_zamani)::date from sefer));
select standby_planla(current_date, (select max(kalkis_zamani)::date from sefer)) as nobetci;
select * from kapi_ata((select min(kalkis_zamani)::date from sefer), (select max(kalkis_zamani)::date from sefer));
