-- ahalikov.uz — 0010: "Optionlar boshlovchilar uchun" bepul kursi (qoralama; darslar admin paneldan qo'shiladi)
insert into public.courses (id, slug, title, subtitle, description, audience, outcomes, level, price_minor, currency,
                            access_days, sale_status, certificate_enabled, content_complete, is_demo, sort)
values ('0f000000-0000-4000-8000-000000000001', 'optionlar-boshlovchilar-uchun', 'Optionlar boshlovchilar uchun',
  'Option nima, Call va Put qanday ishlaydi, narxi nimaga bog''liq — noldan, o''zbek tilida. Bepul kurs.',
  'Bu kurs optionlar dunyosiga birinchi qadam. Aksiyani oddiy sotib olishdan farqli o''laroq, option bilan maksimal riskingizni savdoga kirishdan oldin bilasiz va kapitalingizni samaraliroq ishlatasiz.

Asosiy tushunchalarni real aksiyalar misolida bosqichma-bosqich o''rganasiz. Har bir mavzu oxirida test bor — keyingi mavzu testdan o''tganingizdan keyin ochiladi.',
  'Optionlar haqida eshitgan, lekin qanday ishlashini aniq tushunmaganlar
Aksiya bozorida savdo qilib, riskni oldindan cheklashni xohlaganlar
Keyinchalik option strategiyalarini chuqur o''rganmoqchi bo''lganlar',
  'Option nima va u aksiyadan qanday farq qilishini tushunasiz
Call va Put, strike, premium va muddat (expiry) tushunchalarini bilasiz
ITM, ATM va OTM optionlarni ajrata olasiz
Option narxi nimaga bog''liqligini tushunasiz',
  'Boshlang''ich', 0, 'UZS', null, 'draft', false, false, false, 0)
on conflict (slug) do nothing;
