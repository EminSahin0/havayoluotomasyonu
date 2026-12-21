-- =====================================================================
-- Kişisel verilerin şifrelenmesi (KVKK): yolcunun T.C. kimlik no ve telefonu
-- veritabanında AES-256 ile şifreli (bytea) tutulur.
--
-- Anahtar veritabanında saklanmaz: program her bağlantıda "akem.anahtar" ayarıyla
-- gönderir (Veritabani.cs, Options=-c akem.anahtar=...). Anahtarsız bağlantı
-- (ör. yedek dosyası ele geçirilirse) yalnızca anlamsız baytları görür.
--
-- Şifreleme deterministiktir (aynı TC hep aynı şifreli değeri verir); böylece
-- UNIQUE kısıtı ve "where tc = tc_sifrele(@tc)" araması çalışmaya devam eder.
--
-- psql'de denemek için:
--   select tc, telefon from yolcu limit 3;                 -- şifreli baytlar
--   set akem.anahtar = 'AKEM-Jet-2026-kisisel-veri';
--   select coz(tc), coz(telefon) from yolcu limit 3;       -- açık hâli
-- =====================================================================

create extension if not exists pgcrypto;

-- Bu betik çalışırken anahtar (yalnızca bu oturum için)
set akem.anahtar = 'AKEM-Jet-2026-kisisel-veri';

-- Oturumdaki anahtardan 32 baytlık AES-256 anahtarı üretir; anahtar yoksa hata verir
create or replace function akem_anahtar() returns bytea language plpgsql stable as $$
declare
    a text := current_setting('akem.anahtar', true);
begin
    if coalesce(a, '') = '' then
        raise exception 'Kişisel veri anahtarı tanımlı değil (set akem.anahtar = ...)' using errcode = 'P0001';
    end if;
    return digest(a, 'sha256');
end $$;

-- Metni şifreler (AES-256-CBC, anahtardan türetilmiş sabit IV)
create or replace function sifrele(p text) returns bytea language sql stable strict as $$
    select encrypt_iv(convert_to(p, 'UTF8'), akem_anahtar(),
                      substring(hmac('akem-iv', akem_anahtar(), 'sha256') from 1 for 16), 'aes-cbc/pad:pkcs')
$$;

-- Şifreyi çözer
create or replace function coz(p bytea) returns text language sql stable strict as $$
    select convert_from(decrypt_iv(p, akem_anahtar(),
                        substring(hmac('akem-iv', akem_anahtar(), 'sha256') from 1 for 16), 'aes-cbc/pad:pkcs'), 'UTF8')
$$;

-- TC'yi şifrelemeden önce biçimini denetler (eski CHECK kısıtının yerine)
create or replace function tc_sifrele(p text) returns bytea language plpgsql stable strict as $$
begin
    if trim(p) !~ '^[1-9][0-9]{10}$' then
        raise exception 'T.C. kimlik no 11 haneli olmalı ve 0 ile başlamamalı' using errcode = 'P0001';
    end if;
    return sifrele(trim(p));
end $$;

-- Mevcut açık verileri bir kez şifreler (tekrar çalıştırılırsa bir şey yapmaz)
do $$
begin
    if (select atttypid from pg_attribute where attrelid = 'yolcu'::regclass and attname = 'tc') <> 'bytea'::regtype then
        alter table yolcu drop constraint if exists yolcu_tc_check;
        alter table yolcu alter column tc type bytea using tc_sifrele(tc),
                          alter column telefon type bytea using sifrele(telefon);
        comment on column yolcu.tc is 'AES-256 ile şifreli T.C. kimlik no; okumak için coz(tc)';
        comment on column yolcu.telefon is 'AES-256 ile şifreli telefon; okumak için coz(telefon)';
    end if;
end $$;
