# Ishga tushirish va ulanishlar

## Hozirgi holat (bajarilgan)

- Supabase loyihasi `ahalikov-uz` (Europe), Google orqali kirish yoqilgan, Google ilovasi Production'da.
- Baza: `0001` → `0002` → `0003` migratsiyalari (SQL Editor'da tartib bilan).
- GitHub Pages yoqilgan (`main` branch). Domen DNS'i hali ulanmagan.

## Birinchi haqiqiy kursni 0 dan sotuvga chiqarish

1. **Admin → Kurslar → + Yangi kurs**: nom va havola (`/kurs/?c=...`).
2. **Sozlamalar va narx**: muqova, qisqa tavsif, "kimlar uchun", "o'quv natijasi", narx (so'mda),
   kirish muddati (bo'sh — doimiy), boshlanish (darhol yoki guruh sanasi), uzaytirish, sertifikat.
3. **Dastur**: mavzu qo'shing → har mavzuga dars (video yuklang — davomiylik o'zi aniqlanadi; PDF,
   subtitr, konspekt) → mavzu testi (savollar, variantlar, to'g'ri javob, izoh; o'tish bali 80%).
   Tayyor elementni "E'lon qilish" bilan chiqaring. Birinchi darsni "bepul tanishuv" qilish mumkin.
4. **E'lon qilish** bo'limi: tekshiruv ro'yxatidagi xatolarni tuzating → "Sotuvda".
   Barcha darslar chiqqach — "Barcha darslar chiqarildi" (shundan keyin sertifikat beriladi).
5. Havolani Telegram/Instagram'ga qo'ying. Qolgani avtomatik: to'lov → kirish → darslar → test → sertifikat.
6. Kuzatish: **Sotuvlar** (tushum, "E'tibor talab qiladi") va kurs ichida **O'quv natijalari**.

> Real to'lov provayderi ulanmaguncha pullik kursda sotib olish tugmasi ko'rinmaydi ("Sotuv tez orada").

## Sizdan kerak bo'ladigan ulanishlar

### 1. Domen (webname.uz)
DNS'ga 4 ta A yozuv: `185.199.108.153`, `185.199.109.153`, `185.199.110.153`, `185.199.111.153`
va `www` → CNAME `azizhalikov.github.io`. Keyin GitHub → Settings → Pages → "Enforce HTTPS".

### 2. Email (tasdiqlash xatlari va bildirishnomalar)
- **Resend** (oyiga 3 000 xat bepul): resend.com → domen `ahalikov.uz` ni qo'shing → DNS'ga ular bergan
  TXT/MX yozuvlarni qo'shing → API key oling.
- **Supabase Auth SMTP** (ro'yxatdan o'tish tasdiqlash xati uchun shart — Supabase'ning o'z pochtasi faqat
  loyiha a'zolariga yuboradi): Authentication → Emails → SMTP Settings → host `smtp.resend.com`,
  port `465`, user `resend`, parol = Resend API key, sender `noreply@ahalikov.uz`.
- **Bildirishnomalar** (to'lov, bitiruv, eslatmalar): `0004_email_pgnet.sql` — baza o'zi har daqiqada
  (pg_cron → `jobs_tick()` → `send_emails_tick()`) pg_net orqali Resend API'ga yuboradi. Edge Function
  kerak emas. Faqat Vault'ga kalit qo'shiladi: Project Settings → Vault → Add new secret,
  nomi `resend_api_key`, qiymati = Resend API key. Yuboruvchi nomi: `app_settings.email_from`.
  (`supabase/functions/email-worker` — muqobil variant, ishlatilmaydi.)
  Ulanmaguncha xatlar navbatda turadi (Admin → Sozlamalar → "Oxirgi xatlar") va ulangach takrorsiz yuboriladi.
  Email ishlamasa ham to'lov va kursga kirish kechikmaydi.

### 3. Real to'lov provayderi (Payme / Click / Uzum)
Kerakli ma'lumotlar: YaTT yoki MChJ, bank hisob raqami, provayder bilan shartnoma → merchant ID va maxfiy
kalit (Supabase Secrets'ga qo'yiladi). Integratsiya yagona yo'l orqali ulanadi: provayder webhook'i →
Edge Function (imzo tekshiruvi) → `process_payment_event(...)` — test provayderi ham aynan shu funksiyani
ishlatadi, shuning uchun takror xabar, summa tekshiruvi, refund va solishtirish allaqachon sinovdan o'tgan.
So'ng Admin → Sozlamalar → To'lov rejimi: **Real**.

#### Paylov (ulangan provayder)
1. Supabase SQL Editor'da `migrations/0023_paylov.sql` ni ishga tushiring.
2. Edge Function: `supabase functions deploy paylov-webhook --no-verify-jwt`
   (Paylov Supabase JWT yubormaydi — himoya Basic Auth orqali).
3. Secrets (Supabase → Edge Functions → Secrets): `PAYLOV_CALLBACK_LOGIN`, `PAYLOV_CALLBACK_PASSWORD`
   — o'zingiz o'ylab topasiz va aynan shularni Paylov kabinetiga callback login/paroli sifatida kiritasiz.
4. Paylov kabinetida callback manzili: `https://notnclejeygtfdvfjtql.supabase.co/functions/v1/paylov-webhook`
5. Admin → Sozlamalar → **Paylov merchant ID** (UUID) → Saqlash → To'lov rejimi: **Real**.
Paylov'ga `account.order_id` = buyurtma raqami, summa tiyinda (`amount_in_tiyin=True`) yuboriladi.
Paylov API kaliti / partner tokeni repoga yoki chatga yozilmaydi — faqat Supabase Secrets'da.

### 4. Preview manzil (ixtiyoriy, domen ulanguncha)
Cloudflare Pages → "Connect to Git" → `azizhalikov/ahalikov-uz` → build buyrug'i yo'q, chiqish papkasi `/`.
Beriladigan `*.pages.dev` manzilni Supabase → Authentication → URL Configuration → Redirect URLs'ga qo'shing.

### 5. Kuchliroq video himoyasi (ixtiyoriy)
Bunny Stream (token auth + domen cheklovi) yoki Kinescope (DRM). Darsda `video_provider = bunny`
rejimi tayyor; playback-token Edge Function provayder tanlangach yoziladi.

## Fon vazifalari
`0002` migratsiyasi pg_cron'da `ahalikov-jobs` vazifasini yaratadi (har daqiqada `jobs_tick()`):
kutilayotgan to'lovlarni provayder bilan solishtirish, kurs ochilishi / muddat tugashi / faolsizlik
eslatmalari. Holati: Admin → Sotuvlar → "Fon vazifalari holati". Qo'lda: "Holatlarni qayta tekshirish".
