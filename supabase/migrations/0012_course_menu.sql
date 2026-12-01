-- ahalikov.uz — 0012: kurslar menyusi — Bepul kurs, Option Pro, AX tizimi va avtomatlashtirish; qolganlari arxivda
update public.courses set slug = 'option-pro', title = 'Option Pro', level = 'Professional daraja', sort = 1,
  subtitle = 'Riski oldindan cheklangan strategiyalar, greklar bilan pozitsiyani boshqarish va real bitimlar tahlili.',
  outcomes = 'Vertikal spredlar va iron condor qurishni bilasiz
Greklar yordamida pozitsiyani boshqarasiz
Har bir bitimda riskni oldindan hisoblaysiz
Real bitimlarni tahlil qilishni o''rganasiz'
 where slug in ('option-strategiyalari', 'option-pro');

update public.courses set slug = 'ax-tizimi', title = 'AX tizimi va tizimni avtomatlashtirish', level = 'Tizimli daraja', sort = 2,
  subtitle = 'Qoidalari qat''iy AX tizimi bilan ishlash va savdo tizimini avtomatlashtirish.',
  outcomes = 'AX tizimi qoidalarini va amaliyotini bilasiz
Statik va dinamik tizim farqini tushunasiz
Tizimni backtest qilib, uni avtomatlashtirishni o''rganasiz'
 where slug in ('tizim-va-backtest', 'ax-tizimi');

-- Hozircha kerak emas — arxivga (o'chirilmaydi, istalgan vaqt qaytariladi)
update public.courses set sale_status = 'archived'
 where slug in ('portfel-va-risk', 'aqsh-aksiyalari-asoslari', 'uzoq-muddatli-investitsiya', 'kripto-spot');
