-- ahalikov.uz — 0005: kurslar qatori option va statik tizimlarga qaratildi
insert into public.courses (slug, title, subtitle, level, sale_status, sort, content_complete) values
  ('option-strategiyalari', 'Option strategiyalari',
   'Maksimal zarari oldindan ma''lum strategiyalar: spreadlar, kombinatsiyalar va pozitsiyani boshqarish.', 'Asosiy yo''nalish', 'closed', 1, false)
on conflict (slug) do update set title = excluded.title, subtitle = excluded.subtitle, level = excluded.level, sort = excluded.sort;

update public.courses set title = 'Statik tizimlar va backtest',
  subtitle = 'Qoidalari qat''iy, tarixiy ma''lumotlarda sinab ko''rilgan va har kim bir xil bajaradigan savdo tizimlari.',
  level = 'Asosiy yo''nalish', sort = 2
 where slug = 'tizim-va-backtest';
update public.courses set sort = 20 where slug = 'portfel-va-risk';
update public.courses set sort = 30,
  subtitle = 'Fond bozori qanday ishlaydi, broker hisobi, buyurtma turlari — optionlarga o''tishdan oldingi poydevor.'
 where slug = 'aqsh-aksiyalari-asoslari';
update public.courses set sort = 40 where slug = 'uzoq-muddatli-investitsiya';
update public.courses set sort = 50 where slug = 'kripto-spot';
