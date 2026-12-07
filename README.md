# ahalikov.uz — onlayn kurs platformasi

Aziz Halikovning o'zbek tilidagi ta'lim platformasi: kurs sahifasi → ro'yxatdan o'tish → to'lov →
**avtomatik kirish** → ketma-ket ochiladigan video darslar → mavzu testlari → bitiruv (sertifikat berilmaydi).

## Arxitektura (sodda)

| Qatlam | Nima | Qayerda |
|---|---|---|
| Frontend | Statik HTML + ES modullar (build kerak emas) | GitHub Pages / Cloudflare Pages |
| Baza va biznes-mantiq | Postgres + RLS + RPC funksiyalar | Supabase (`supabase/migrations`) |
| Autentifikatsiya | Email+parol (tasdiqlash, tiklash) va Google | Supabase Auth |
| Xususiy video/PDF | Yopiq bucket, har ochilishda huquq tekshiriladigan qisqa muddatli havola | Supabase Storage (`course-media`) |
| Fon vazifalari | `jobs_tick()` har daqiqada: to'lovlarni solishtirish, eslatmalar | pg_cron (brauzerga bog'liq emas) |
| Email | Navbat (`email_outbox`) + worker | Edge Function `email-worker` + Resend |

**Muhim tamoyil:** to'lov, kirish huquqi, darslarni ochish, progress, test bali va bitiruv — hammasi
**serverda** (Postgres funksiyalari) hal qilinadi. Brauzer faqat so'rov yuboradi; uni chetlab o'tib bo'lmaydi.

## Paketlar va AI Ustoz (prototip, 0024–0025)

| Qism | Nima |
|---|---|
| Paket | `courses.kind = 'package'` + `package_courses`. To'lov yo'li o'zgarmagan; paket huquqi paketdagi har bir kursga «farzand» huquq yozadi (holati va muddati bir xil, trigger orqali). |
| Yo'nalish | `courses.track` = `ax` / `stocks` / `options` / `free`. AI Ustoz ruxsati faol huquqlardan hisoblanadi — alohida saqlanmaydi. |
| Paketga o'tish | `create_order(p_kind => 'upgrade')`: narx `upgrade_price_minor`, muddat — eski paketning qolgan muddati. |
| AI Ustoz | `/ustoz/` — `halikov-ai-ustoz` reposidan yig'iladi (`npm run build:ahalikov` → `scripts/copy-to-ahalikov.sh`). Bilim parchalari faqat bazadan (`ustoz_knowledge`), o'quvchiga ochiq yo'nalishlar bo'yicha. |
| options.uz kodi | `optionsuz_codes` + `app_settings.optionsuz_codes_enabled` (hozir **o'chiq** — MChJ ↔ AZCAPITAL LLC hisob-kitobi hal bo'lguncha). |

Narxlar shartli (3 mln / 6 mln so'm, 12 oy), paketlar `draft` — saytda ko'rinmaydi. Arxitektura:
`halikov-ai-ustoz/docs/arxitektura.md`.

## Sahifalar

| Manzil | Vazifa |
|---|---|
| `/kurs/?c=<slug>` | Ommaviy kurs sahifasi: narx, muddat, boshlanish, dastur, bitta asosiy tugma |
| `/kirish/`, `/parol/` | Ro'yxatdan o'tish / kirish (email+parol, Google), parolni tiklash |
| `/tolov/?order=` | To'lov holati (avtomatik yangilanadi; "tekshirilmoqda"da qayta to'lashga undamaydi) |
| `/tolov/test/` | TEST provayderi (faqat test rejimida, demo kurslar/admin uchun) |
| `/kabinet/` | "Mening kursim": bitta asosiy tugma + progress + yig'iladigan dastur |
| `/oqish/?c=&dars=|test=` | Video pleyer + dastur, mavzu testlari |
| `/profil/` | Ma'lumotlar, eslatmalar, xaridlar tarixi, qayta ta'lim arizasi |
| `/admin/` | Kurslar · O'quvchilar · Sotuvlar (+ Sozlamalar profil menyusida) |
| `/ustoz/` | AI Ustoz (paket bilan ochiladi): Bugun, Darslar, Replay, Jurnal, Hisobim, savol |

## Fayllar

```
supabase/migrations/0001_init.sql      — profillar, qayta ta'lim arizalari
supabase/migrations/0002_platform.sql  — butun platforma (jadval, RLS, RPC, fon vazifalari)
supabase/migrations/0003_seed.sql      — yo'nalishlar + DEMO kurs "Optionlar asoslari"
supabase/tests/acceptance.sql          — 86 ta qabul sinovi (baza darajasida)
supabase/functions/email-worker/       — email yuboruvchi Edge Function
supabase/demo-media/                   — demo kurs uchun 30 soniyalik test videolari
supabase/SOZLASH.md                    — ishga tushirish, domen, email, to'lov provayderi
assets/js/config.js                    — Supabase URL + publishable kalit (ochiq kalit)
```

## Lokal ishga tushirish

```bash
python3 -m http.server 8080          # repo ildizida
# brauzerda: http://localhost:8080/kurs/?c=optionlar-asoslari
```
`assets/js/config.js` dagi Supabase loyihasiga ulanadi. Lokal sinovlar: `supabase/tests/README.md`.

## Xususiy video: nimani himoya qiladi, nimani yo'q

- Video fayl ochiq havolada turmaydi. Har bir ochilishda server o'quvchini, faol kirish huquqini va
  **aynan shu dars ochiqligini** tekshirib, qisqa muddatli imzolangan havola beradi. Muddat tugasa,
  pleyer huquqni qayta tekshirib yangi havola oladi. PDF va subtitrlar ham shu tartibda.
- Video ustida o'quvchining emaili suzib yuradi — ekran yozuvi tarqalsa, kimdan chiqqani ko'rinadi.
- **Chegara:** ekranni yozib olishni (yoki telefon bilan suratga olishni) hech bir veb-tizim 100% to'xtata
  olmaydi. Supabase Storage DRM emas — tajribali foydalanuvchi o'zi ko'rayotgan faylni saqlab olishi mumkin.
  Kuchliroq himoya kerak bo'lsa: Bunny Stream (token + domen cheklovi) yoki Kinescope (Widevine/FairPlay DRM)
  — darslarda `video_provider` maydoni shunga tayyor.

## Zaxira nusxa va tiklash

- Supabase Free: kunlik avtomatik backup yo'q → haftada bir marta qo'lda:
  `pg_dump "$DATABASE_URL" -Fc -f backup-$(date +%F).dump` (ulanish satri: Supabase → Connect → Direct).
- Tiklash: `pg_restore -d "$DATABASE_URL" --clean --if-exists backup-YYYY-MM-DD.dump`.
- Pro tarifda (oyiga $25) kunlik backup va point-in-time tiklash avtomatik.
- Storage fayllari (videolar) alohida: asl nusxalarni o'z diskingizda saqlang.

## Muhitlar

- Production: bitta Supabase loyihasi. Test to'lovi **faqat** `payments_mode = test` bo'lganda va faqat
  `is_demo` kurslar yoki admin uchun ishlaydi — haqiqiy kursni test orqali bepul olib bo'lmaydi.
  Real provayder ulanmaguncha pullik kurslarda to'lov tugmasi ko'rinmaydi.
- Development: alohida bepul Supabase loyihasi oching va migratsiyalarni tartib bilan ishga tushiring;
  `config.js` ni lokal o'zgartiring (repoga yubormang).
- Maxfiy kalitlar (service role, Resend, provayder) faqat Supabase Secrets'da. `.env.example` ga qarang.
