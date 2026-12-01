-- =====================================================================
-- 0003: boshlang'ich ma'lumotlar
--  * Bosh sahifadagi 5 yo'nalish ("Tez kunda", qabul yopiq, kontentsiz)
--  * DEMO kurs "Opsionlar asoslari": 2 mavzu × 2 qisqa video + mavzu testlari
--    (test to'lovi bilan xariddan sertifikatgacha yo'lni ko'rish uchun)
-- Videolar Storage'ga alohida yuklanadi: course-media/lessons/<lesson_id>/demo.mp4
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

insert into public.courses (slug, title, subtitle, level, sale_status, sort, content_complete) values
  ('aqsh-aksiyalari-asoslari', 'AQSh aksiyalari asoslari',
   'Fond bozori qanday ishlaydi, broker hisobi, buyurtma turlari va birinchi to''g''ri qadamlar.', 'Boshlang''ich', 'closed', 10, false),
  ('portfel-va-risk', 'Portfel va risk menejmenti',
   'Pozitsiya hajmi, diversifikatsiya va kapitalni saqlash — har qanday tizimning poydevori.', 'O''rta daraja', 'closed', 20, false),
  ('uzoq-muddatli-investitsiya', 'Uzoq muddatli investitsiya',
   'Murakkab foiz, ETF''lar va intizomli investitsiya rejasi — vaqtni o''z tomoningizga ishlating.', 'Barcha darajalar', 'closed', 30, false),
  ('kripto-spot', 'Kripto: spot va xavfsizlik',
   'Leveragesiz, spot yondashuv. Hamyonlar, birjalar va kripto portfelda risk nazorati.', 'O''rta daraja', 'closed', 40, false),
  ('tizim-va-backtest', 'Tizim qurish va backtest',
   'G''oyadan tekshirilgan tizimgacha: qoidalarni yozish, tarixiy sinov va natijani halol baholash.', 'Tizimli daraja', 'closed', 50, false)
on conflict (slug) do nothing;

-- ---------------------------------------------------------------- DEMO
insert into public.courses (id, slug, title, subtitle, description, audience, outcomes, level, price_minor, currency,
                            access_days, sale_status, certificate_enabled, content_complete, renewal_enabled,
                            renewal_price_minor, renewal_days, is_demo, sort)
values ('0d000000-0000-4000-8000-000000000001', 'opsionlar-asoslari', 'Opsionlar asoslari',
  'Opsion nima, call va put qanday ishlaydi — noldan, o''zbek tilida. (DEMO kurs: test to''lovi bilan platformani sinab ko''ring)',
  'Bu demo kurs platforma qanday ishlashini ko''rsatadi: sotib olish, darslarni ketma-ket ochish, mavzu testlari va sertifikat.

Har bir dars — 30 soniyalik test videosi. Haqiqiy pul yechilmaydi: to''lov sahifasi test rejimida ishlaydi.',
  'Opsionlar bilan endi tanishayotganlar
AQSh aksiyalari bilan ishlab, riskni cheklashni xohlaydiganlar
Platformani xariddan sertifikatgacha sinab ko''rmoqchi bo''lganlar',
  'Opsion shartnomasi nima ekanini tushunasiz
Call va put farqini aniq bilasiz
Strike narxi va amal qilish muddati qanday ta''sir qilishini tushunasiz
Mavzu testlaridan o''tib, sertifikat olasiz',
  'Boshlang''ich', 49000000, 'UZS', 30, 'on_sale', true, true, true, 15000000, 30, true, 5)
on conflict (slug) do nothing;

insert into public.modules (id, course_id, title, position, published) values
 ('0d000000-0000-4000-8000-000000000011', '0d000000-0000-4000-8000-000000000001', '1-mavzu: Opsion nima?', 1, true),
 ('0d000000-0000-4000-8000-000000000012', '0d000000-0000-4000-8000-000000000001', '2-mavzu: Call opsioni', 2, true)
on conflict (id) do nothing;

insert into public.lessons (id, module_id, course_id, title, position, duration_sec, video_provider, video_ref, body, is_free_preview, published) values
 ('0d000000-0000-4000-8000-000000000101', '0d000000-0000-4000-8000-000000000011', '0d000000-0000-4000-8000-000000000001',
  'Opsion nima?', 1, 30, 'storage', 'lessons/0d000000-0000-4000-8000-000000000101/demo.mp4',
  'Opsion — ma''lum aktivni (masalan, aksiyani) belgilangan narxda, belgilangan muddatgacha sotib olish yoki sotish HUQUQI. Majburiyat emas.

Opsion xaridori bu huquq uchun mukofot (premium) to''laydi. Maksimal zarar — to''langan premium.', true, true),
 ('0d000000-0000-4000-8000-000000000102', '0d000000-0000-4000-8000-000000000011', '0d000000-0000-4000-8000-000000000001',
  'Call va Put', 2, 30, 'storage', 'lessons/0d000000-0000-4000-8000-000000000102/demo.mp4',
  'Call — sotib olish huquqi. Narx o''sishini kutganda.
Put — sotish huquqi. Narx tushishini kutganda yoki portfelni himoya qilishda.', false, true),
 ('0d000000-0000-4000-8000-000000000103', '0d000000-0000-4000-8000-000000000012', '0d000000-0000-4000-8000-000000000001',
  'Strike va muddat', 1, 30, 'storage', 'lessons/0d000000-0000-4000-8000-000000000103/demo.mp4',
  'Strike — kelishilgan narx. Muddat (expiration) — huquq amal qiladigan oxirgi kun. Muddat yaqinlashgani sari opsionning vaqt qiymati kamayadi.', false, true),
 ('0d000000-0000-4000-8000-000000000104', '0d000000-0000-4000-8000-000000000012', '0d000000-0000-4000-8000-000000000001',
  'Call opsioni qanday ishlaydi?', 2, 30, 'storage', 'lessons/0d000000-0000-4000-8000-000000000104/demo.mp4',
  'Misol: aksiya 100$. Siz strike 105$ bo''lgan call''ni 2$ ga sotib oldingiz. Muddatgacha aksiya 112$ bo''lsa, foyda: 112 − 105 − 2 = 5$. Aksiya 105$ dan past qolsa, zarar — faqat 2$ premium.', false, true)
on conflict (id) do nothing;

insert into public.quizzes (id, module_id, course_id, title, required, pass_percent, published) values
 ('0d000000-0000-4000-8000-000000000201', '0d000000-0000-4000-8000-000000000011', '0d000000-0000-4000-8000-000000000001', '1-mavzu testi', true, 80, true),
 ('0d000000-0000-4000-8000-000000000202', '0d000000-0000-4000-8000-000000000012', '0d000000-0000-4000-8000-000000000001', '2-mavzu testi', true, 80, true)
on conflict (id) do nothing;

insert into public.questions (quiz_id, position, text, options, correct_option, explanation)
select v.quiz_id::uuid, v.pos, v.text, v.options::jsonb, v.correct, v.expl
  from (values
   ('0d000000-0000-4000-8000-000000000201', 1, 'Opsion xaridoriga nima beradi?',
    '[{"id":"a","text":"Aktivni sotib olish yoki sotish huquqi"},{"id":"b","text":"Aktivni albatta sotib olish majburiyati"},{"id":"c","text":"Kafolatlangan daromad"}]', 'a',
    'Opsion — huquq, majburiyat emas. Xaridor uni ishlatmasligi ham mumkin.'),
   ('0d000000-0000-4000-8000-000000000201', 2, 'Opsion xaridorining maksimal zarari qancha?',
    '[{"id":"a","text":"Cheksiz"},{"id":"b","text":"To''langan premium"},{"id":"c","text":"Aksiyaning to''liq narxi"}]', 'b',
    'Xaridor faqat to''lagan premiumini yo''qotishi mumkin.'),
   ('0d000000-0000-4000-8000-000000000201', 3, 'Call opsioni qachon foydali bo''ladi?',
    '[{"id":"a","text":"Narx o''sganda"},{"id":"b","text":"Narx tushganda"},{"id":"c","text":"Narx o''zgarmaganda"}]', 'a',
    'Call — sotib olish huquqi, narx strike''dan yuqori ko''tarilganda qiymat oladi.'),
   ('0d000000-0000-4000-8000-000000000201', 4, 'Put opsioni nima?',
    '[{"id":"a","text":"Sotib olish huquqi"},{"id":"b","text":"Sotish huquqi"},{"id":"c","text":"Dividend olish huquqi"}]', 'b',
    'Put — belgilangan narxda sotish huquqi.'),
   ('0d000000-0000-4000-8000-000000000201', 5, 'Opsion uchun to''lanadigan narx qanday ataladi?',
    '[{"id":"a","text":"Strike"},{"id":"b","text":"Premium"},{"id":"c","text":"Spread"}]', 'b',
    'Premium — opsion huquqi uchun to''lanadigan narx.'),
   ('0d000000-0000-4000-8000-000000000202', 1, 'Strike narxi nima?',
    '[{"id":"a","text":"Opsion bo''yicha kelishilgan narx"},{"id":"b","text":"Bugungi bozor narxi"},{"id":"c","text":"Broker komissiyasi"}]', 'a',
    'Strike — opsion ishlatilganda aktiv sotib olinadigan yoki sotiladigan narx.'),
   ('0d000000-0000-4000-8000-000000000202', 2, 'Muddat yaqinlashgani sari opsionning vaqt qiymati…',
    '[{"id":"a","text":"Oshadi"},{"id":"b","text":"Kamayadi"},{"id":"c","text":"O''zgarmaydi"}]', 'b',
    'Vaqt qiymati muddat tugashiga qarab kamayib boradi (theta).'),
   ('0d000000-0000-4000-8000-000000000202', 3, 'Aksiya 112$, call strike 105$, premium 2$. Muddat oxirida foyda qancha?',
    '[{"id":"a","text":"7$"},{"id":"b","text":"5$"},{"id":"c","text":"12$"}]', 'b',
    '112 − 105 − 2 = 5$.'),
   ('0d000000-0000-4000-8000-000000000202', 4, 'Aksiya muddat oxirida strike''dan past qolsa, call xaridori…',
    '[{"id":"a","text":"Premiumni yo''qotadi"},{"id":"b","text":"Strike farqini to''laydi"},{"id":"c","text":"Foyda oladi"}]', 'a',
    'Opsion qiymatsiz tugaydi, zarar — to''langan premium.'),
   ('0d000000-0000-4000-8000-000000000202', 5, 'Call xaridori qaysi holatda opsionni ishlatadi?',
    '[{"id":"a","text":"Aksiya narxi strike''dan yuqori bo''lsa"},{"id":"b","text":"Aksiya narxi strike''dan past bo''lsa"},{"id":"c","text":"Har doim"}]', 'a',
    'Aksiyani strike narxida arzonroq sotib olish foydali bo''lgandagina ishlatiladi.')
  ) v(quiz_id, pos, text, options, correct, expl)
 where not exists (select 1 from public.questions q where q.quiz_id = v.quiz_id::uuid);
