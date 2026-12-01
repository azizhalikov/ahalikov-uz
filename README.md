# ahalikov.uz

Aziz Halikov ta'lim platformasi — halol, risk birinchi o'rinda turadigan moliyaviy ta'lim, o'zbek tilida.

## Tuzilma
- `index.html` — bosh sahifa
- `kirish/`, `kabinet/`, `kurs/`, `admin/` — platforma sahifalari
- `assets/js/config.js` — Supabase URL va anon kalit
- `assets/js/*.js`, `assets/css/app.css` — umumiy kod va dizayn
- `assets/vendor/` — supabase-js (CDN'ga bog'liq emas)
- `supabase/schema.sql` — ma'lumotlar bazasi + xavfsizlik (RLS)
- `supabase/SOZLASH.md` — ishga tushirish yo'riqnomasi
- `CNAME` — `ahalikov.uz` domeni

## Keyingi qadamlar
- Telegram bot: telefonni tasdiqlash va bildirishnomalar
- To'lov (Payme / Click) → avtomatik kurs ochilishi
