# Kirish tizimini ishga tushirish (bir martalik, ~15 daqiqa)

Kod tayyor. Faqat quyidagi qadamlar sizning akkauntingizdan qilinadi.

## 1. Supabase loyihasi
1. https://supabase.com → **Start your project** → GitHub orqali kiring.
2. **New project**: nom `ahalikov-uz`, region **Central EU (Frankfurt)**, kuchli parol (saqlab qo'ying).
3. Loyiha ochilgach: chap menyu **SQL Editor** → `supabase/schema.sql` faylining to'liq matnini joylang → **Run**.
   "Success" chiqishi kerak.

## 2. Google OAuth kaliti
1. https://console.cloud.google.com → yangi loyiha `ahalikov-uz`.
2. **APIs & Services → OAuth consent screen**: External, ilova nomi "Aziz Halikov ta'lim platformasi", email, logo (ixtiyoriy). Saqlang va **Publish app** bosing.
3. **Credentials → Create credentials → OAuth client ID** → turi **Web application**.
   - Authorized JavaScript origins: `https://ahalikov.uz`
   - Authorized redirect URIs: `https://<LOYIHA-REF>.supabase.co/auth/v1/callback`
     (aniq manzilni Supabase → Authentication → Providers → Google sahifasida "Callback URL" deb ko'rsatadi)
4. Chiqqan **Client ID** va **Client secret**ni nusxalang.

## 3. Supabase'da Google'ni yoqish
1. **Authentication → Sign In / Providers → Google** → Enable, Client ID va Secret'ni joylang → Save.
2. **Authentication → URL Configuration**:
   - Site URL: `https://ahalikov.uz`
   - Redirect URLs: `https://ahalikov.uz/**`

## 4. Kalitlarni saytga ulash
**Project Settings → API** (yoki yuqoridagi **Connect** tugmasi):
- `Project URL` va `anon` / `publishable` kalitni Claude'ga yuboring
  (yoki `assets/js/config.js` ga o'zingiz yozing).
- ⚠️ `service_role` / `secret` kalitni HECH KIMGA bermang va saytga qo'ymang.

## 5. O'zingizni admin qilish
Saytga Google orqali bir marta kiring, keyin SQL Editor'da:
```sql
update public.profiles set role = 'admin' where email = 'sizning@gmail.com';
```
Endi `ahalikov.uz/admin/` ochiladi.

---

### Sahifalar
| Manzil | Vazifasi |
|---|---|
| `/kirish/` | Google orqali kirish / ro'yxatdan o'tish |
| `/kabinet/` | Kurslarim, "xabar berish", qayta ta'lim arizasi, profil |
| `/kurs/?c=slug` | Darslar, video, progress |
| `/admin/` | Statistika, foydalanuvchilar (CSV), arizalarni tasdiqlash, kurs berish, kurs va darslarni boshqarish |

Kalitlar qo'yilmaguncha sayt avvalgidek ishlaydi (eski forma), hech narsa buzilmaydi.
