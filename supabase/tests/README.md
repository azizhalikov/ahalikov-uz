# Sinovlar

## 1. Baza darajasidagi qabul sinovlari (86 ta)

Haqiqiy Postgres'da, Supabase'ga o'xshash `auth.uid()` va rollar bilan:

```bash
# Postgres 15+ kerak. Bo'sh bazada:
psql -c "create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;"
psql -c "create schema auth; create table auth.users (id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb default '{}');"
psql -c "create function auth.uid() returns uuid language sql stable as \$\$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid \$\$;"
psql -f supabase/migrations/0001_init.sql
psql -f supabase/migrations/0002_platform.sql
psql -f supabase/tests/acceptance.sql      # oxirida: ok | fail
```

Qamrab olingan: takroriy va kechikkan to'lov xabari, summa mosligi, muvaffaqiyatsiz to'lov, bepul kurs,
qulflash (manzil, jadval, video tokeni), oxiriga sakrash va ikki tab, boshqa qurilmada davom,
test (saqlanish, 80% chegara, ikki marta yakunlash, versiyalar), bitiruv va bitta sertifikat,
muddat/uzaytirish/refund, email navbati va qayta urinish, admin import/audit/tekshiruv, tushum.

## 2. Brauzer sinovlari (67 ta)

Playwright + Chrome, telefon (390×844) va desktop ko'rinishida — to'liq yo'l: kurs havolasi →
ro'yxatdan o'tish → email tasdiqlash → test to'lovi → kabinet → video → test → sertifikat (PDF),
hamda admin panel (dars yaratish, video yuklash, test, o'quvchi, import, sotuvlar, sozlamalar).
Ular lokal Supabase emulyatori ustida ishlaydi (build/ papkasi repoga kirmaydi).
