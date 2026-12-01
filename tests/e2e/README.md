# Brauzer sinovlari (lokal)

`mockapi.js` — lokal Postgres ustida Supabase'ga o'xshash API (REST/RPC, Auth, Storage) — **faqat sinov uchun**.
`e2e.py` — Playwright sinovlari (telefon va desktop): xariddan sertifikatgacha, qulflash, ikki tab, test,
muddat/uzaytirish, admin panel.

```bash
npm i pg && pip install playwright
# Postgres: supabase/tests/README.md dagi tayyorlov + 0001, 0002, 0003 migratsiyalari, admin foydalanuvchi
node mockapi.js &                     # :54321
python3 -m http.server 8080 &         # repo ildizidan
python3 e2e.py
```
Demo videolarni `storage/course-media/lessons/<lesson_id>/demo.mp4` ga nusxalang (`supabase/demo-media`).
