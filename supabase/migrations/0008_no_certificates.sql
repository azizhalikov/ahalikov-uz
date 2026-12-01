-- ahalikov.uz — 0008: sertifikat berilmaydi (kurs oxirida faqat tabrik va natija)
alter table public.courses alter column certificate_enabled set default false;
update public.courses set certificate_enabled = false where certificate_enabled;

-- Demo kurs matnlaridan "sertifikat" olib tashlandi
update public.courses set
  description = replace(replace(description,
    'sotib olish, darslarni ketma-ket ochish, mavzu testlari va sertifikat.', 'sotib olish, darslarni ketma-ket ochish va mavzu testlari.'),
    'xariddan sertifikatgacha', 'xariddan kursni tugatishgacha'),
  audience = replace(audience, 'xariddan sertifikatgacha', 'xariddan kursni tugatishgacha'),
  outcomes = replace(outcomes, 'Mavzu testlaridan o''tib, sertifikat olasiz', 'Mavzu testlaridan o''tib, kursni yakunlaysiz')
 where concat_ws(' ', description, audience, outcomes) ~* 'sertifikat';

-- Sinov paytida berilgan sertifikatlar (haqiqiy o'quvchi yo'q) — bekor qilinadi; bitiruv yozuvi qoladi
delete from public.certificates;
