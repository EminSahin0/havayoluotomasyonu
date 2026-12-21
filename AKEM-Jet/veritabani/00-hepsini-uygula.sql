-- AKEM Jet operasyon özellikleri: tüm betikleri sırayla tek işlemde uygular.
-- Kullanım: psql -U postgres -d havayolu_ders -f 00-hepsini-uygula.sql
\set ON_ERROR_STOP on
begin;
\i 01-ftl.sql
\i 02-ekip-ve-iocc.sql
\i 03-ek-ekip.sql
\i 04-kapi.sql
\i 05-bakim-ve-ariza.sql
\i 06-yolcu-rotar-gelir.sql
\i 07-rotar-islemleri.sql
\i 09-iocc-alarm.sql
\i 11-son-kurallar.sql
\i 12-onay-ve-uyari.sql
\i 13-kisisel-veri-sifreleme.sql
\i 14-kullanilmayan-tablolar.sql
\i 15-aciklamalar.sql
\i 16-ek-pilotlar.sql
\i 08-veri-yenile.sql
commit;
