-- ahalikov.uz — 0014: "Kimlar uchun?" bo'limi — uchala kurs uchun
-- Format: "> ..." — kirish matni; "Sarlavha — izoh" — karta.

update public.courses set audience = '> Option haqida eshitgansiz, lekin qayerdan boshlashni bilmaysizmi? Bu kurs aynan siz uchun — noldan, oddiy tilda va bepul.
Noldan boshlayotganlar — Call, Put yoki strike so''zlari hali notanish bo''lsa ham, har bir tushuncha hayotiy misollar bilan tushuntiriladi.
Aksiya yoki kriptoda savdo qilganlar — Option riskni bitimdan oldin cheklash imkonini qanday berishini va oddiy savdodan nimasi bilan farq qilishini ko''rasiz.
Option''ni sinab ko''rib, tushunmay qolganlar — Option narxi, IV va greklar nima uchun shunday o''zgarishini tizimli tushunib olasiz.
Keyingi bosqichga tayyorlanayotganlar — Poydevorni bepul qurib, Option Start kursiga tayyor holda o''tasiz.'
 where slug = 'optionlar-boshlovchilar-uchun';

update public.courses set audience = '> Option asoslarini bilasiz — endi real hisobda, aniq qoidalar bilan savdo qilish vaqti.
Bepul kursni tugatganlar — Bilimni amaliyotga o''tkazasiz: hisob ochasiz, option ruxsatini olasiz va birinchi strategiyalaringizni quriysiz.
Real hisobda option savdosini boshlamoqchi bo''lganlar — Broker tanlashdan tortib bitim ochish va yopishgacha bosqichma-bosqich yo''l.
Aksiyalari bor investorlar — Covered Call va Cash-Secured Put bilan portfeldan qo''shimcha daromad olish, Protective Put bilan uni himoyalashni o''rganasiz.
Riskni nazorat qilmoqchi bo''lganlar — Har bir bitimdan oldin maksimal zararni bilasiz va butun portfelni greklar orqali boshqarasiz.'
 where slug = 'option-start';

update public.courses set audience = '> His-tuyg''u bilan emas, qoidalar bilan savdo qilmoqchimisiz? AX — kirish, stop va chiqish oldindan belgilangan statik tizim.
Natijasi barqaror bo''lmagan treyderlar — "Bugun foyda, ertaga zarar" aylanasidan chiqib, har bir bitimni bir xil qoidaga bo''ysundirasiz.
Qaror qabul qilishda ikkilanadiganlar — Qoidalar oldindan tayyor: grafikda nima bo''lishidan qat''i nazar, nima qilishni aniq bilasiz.
Vaqti cheklanganlar — Tizimni avtomatlashtirib, ekran oldida soatlab o''tirmasdan savdo qilishni o''rganasiz.
O''z tizimini qurmoqchi bo''lganlar — AX misolida tizimni backtest qilish, o''zingizga moslash va forward-testda tekshirishni o''rganasiz.'
 where slug = 'ax-tizimi';

select slug, left(audience, 60) from public.courses where slug in ('optionlar-boshlovchilar-uchun','option-start','ax-tizimi');
