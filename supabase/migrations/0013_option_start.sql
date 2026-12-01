-- ahalikov.uz — 0013: "Option Start" va "AX tizimi" kurslarining o'quv dasturi
-- Mavzu rejasi (modules.summary): darslar hali yuklanmagan mavzularda kurs sahifasida reja sifatida ko'rinadi.

alter table public.modules add column if not exists summary text;

update public.courses set slug = 'option-start', title = 'Option Start', level = 'Amaliy daraja', sort = 1,
  subtitle = 'Ishonchli brokerda hisob ochishdan boshlab strategiyalar, aksiyalar bilan kombinatsiya, greklar va risk menejmentigacha — option savdosini amalda boshlash uchun.',
  outcomes = 'Ishonchli brokerda hisob ochib, option savdosiga ruxsat olasiz
Bozor holatiga mos option strategiyasini tanlay olasiz
Aksiyalaringizga option qo''shib, qo''shimcha daromad va himoya qurasiz
Portfelni greklar orqali nazorat qilasiz
Har bir bitimda riskni oldindan hisoblaysiz',
  audience = '"Optionlar boshlovchilar uchun" bepul kursini tugatganlar yoki option asoslarini biladiganlar
Real hisobda option savdosini boshlamoqchi bo''lganlar
Aksiyalari bor va ulardan qo''shimcha daromad olmoqchi yoki ularni himoyalamoqchi bo''lganlar'
 where slug in ('option-pro', 'option-start');

insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000301', id, '1-mavzu: Ishonchli brokerda hisob ochish va option ruxsatini olish',
  'Ishonchli broker qanday tanlanadi: regulyatsiya, mablag'' himoyasi, komissiyalar
Interactive Brokers misolida hisob ochish — bosqichma-bosqich
Cash va margin hisob farqi
Option savdosiga ruxsat darajalari va arizani to''g''ri to''ldirish
Hisobni to''ldirish va pul yechish
Savdo platformasi: option zanjiri va buyurtma turlari', 1, true
  from public.courses where slug = 'option-start'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000302', id, '2-mavzu: Option strategiyalari va ularning afzalliklari',
  'Long Call va Long Put — qachon o''rinli
Vertikal spredlar: debit va credit spred
Iron Condor va Butterfly
Calendar spred
Strategiyani bozor yo''nalishi va IV holatiga qarab tanlash', 2, true
  from public.courses where slug = 'option-start'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000303', id, '3-mavzu: Optionlarni aksiyalar bilan birga ishlatish',
  'Covered Call — aksiyadan qo''shimcha daromad
Cash-Secured Put — aksiyani arzonroq narxda olish
Wheel strategiyasi
Protective Put va Collar — portfelni himoyalash', 3, true
  from public.courses where slug = 'option-start'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000304', id, '4-mavzu: Portfelni greklar orqali nazorat qilish',
  'Portfel deltasi va beta-weighted delta
Theta — vaqt siz uchun ishlashi
Vega va IV o''zgarishining portfelga ta''siri
Gamma riski — ekspiratsiya yaqinida
Portfelni greklar bo''yicha muvozanatlash', 4, true
  from public.courses where slug = 'option-start'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000305', id, '5-mavzu: Optionda risk menejment',
  'Pozitsiya hajmi va kapitalni taqsimlash
Maksimal zarar va chiqish qoidalari
Pozitsiyani tuzatish va roll qilish
Assignment va muddatidan oldin ijro riski
Hisobotlar va katta yangiliklar oldidan harakat
Savdo jurnali va natijalarni tahlil qilish', 5, true
  from public.courses where slug = 'option-start'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;

-- AX tizimi va tizimni avtomatlashtirish
update public.courses set
  outcomes = 'Statik tizim nima ekanini va uning afzalliklarini tushunasiz
Global razvorotlarda uchragan statik modelni grafikda topa olasiz
AX tizimi qoidalari bo''yicha savdo qilasiz
Tizimni o''zingizga moslab, uni avtomatlashtirasiz'
 where slug = 'ax-tizimi';

insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000401', id, '1-mavzu: Statik tizim nima?',
  'Dinamik va statik savdo farqi
Qoidalari qat''iy tizimning afzalliklari
Nima uchun his-tuyg''ular natijani buzadi
Tizimni baholash: win rate, o''rtacha foyda va zarar, drawdown', 1, true
  from public.courses where slug = 'ax-tizimi'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000402', id, '2-mavzu: So''nggi 8 yilda deyarli barcha global razvorotlarda uchragan statik model',
  'Model tuzilishi va uni grafikda topish
Tarixiy global razvorotlar tahlili
Aksiyalar, kripto, oltin va valyutada modelni qo''llash
Model ishlamaydigan holatlar va ulardan saqlanish', 2, true
  from public.courses where slug = 'ax-tizimi'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000403', id, '3-mavzu: AX tizimi',
  'AX tizimi qoidalari: kirish va chiqish
Praboy va atboy
Stop-loss va take-profit
Instrument va taymfreym tanlash
Backtest natijalarini o''qish', 3, true
  from public.courses where slug = 'ax-tizimi'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;
insert into public.modules (id, course_id, title, summary, position, published)
  select '0f000000-0000-4000-8000-000000000404', id, '4-mavzu: Tizimni ruhiyatingizga moslash va avtomatlashtirish',
  'Savdo uslubingiz va risk chegarangizni aniqlash
Tizim parametrlarini o''zingizga moslash
TradingView alertlari va Pine Script
Bitimlarni avtomatik bajarish
Forward-test va natijalarni kuzatish', 4, true
  from public.courses where slug = 'ax-tizimi'
on conflict (id) do update set title = excluded.title, summary = excluded.summary, position = excluded.position;

create or replace function public.course_page(p_slug text)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  v_c public.courses; v_uid uuid := auth.uid(); v_ent public.entitlements; v_s public.app_settings;
  v_cta text; v_label text; v_pending public.orders; v_had boolean; v_grad boolean;
  v_syllabus json; v_lessons int; v_dur int; v_checkout boolean;
begin
  select * into v_c from public.courses where slug = p_slug;
  if v_c.id is null or (v_c.sale_status = 'draft' and not public.is_admin()) then return null; end if;
  v_s := public.settings();

  select json_agg(json_build_object(
           'id', m.id, 'title', m.title, 'summary', m.summary,
           'items', (select coalesce(json_agg(x order by x->>'k'), '[]'::json) from (
              select json_build_object('k', lpad(l.position::text, 6, '0') || l.created_at::text, 'type', 'lesson', 'id', l.id,
                                       'title', l.title, 'duration_sec', l.duration_sec, 'free', l.is_free_preview) x
                from public.lessons l where l.module_id = m.id and l.published
              union all
              select json_build_object('k', 'zzzzzz', 'type', 'quiz', 'id', z.id, 'title', z.title, 'required', z.required,
                                       'questions', (select count(*) from public.questions qq where qq.quiz_id = z.id and qq.active))
                from public.quizzes z where z.module_id = m.id and z.published
                 and exists (select 1 from public.questions qq where qq.quiz_id = z.id and qq.active)
           ) s)
         ) order by m.position, m.created_at)
    into v_syllabus
    from public.modules m where m.course_id = v_c.id and m.published;

  select count(*), coalesce(sum(duration_sec), 0) into v_lessons, v_dur
    from public.lessons l join public.modules m on m.id = l.module_id
   where l.course_id = v_c.id and l.published and m.published;

  v_checkout := v_c.price_minor > 0 and (
      (v_s.payments_mode = 'test' and (v_c.is_demo or public.is_admin()))
   or (v_s.payments_mode = 'live' and v_s.live_provider is not null));

  if v_uid is null then
    v_cta := case when v_c.sale_status = 'on_sale' then 'login' else 'closed' end;
    v_label := case when v_c.sale_status <> 'on_sale' then 'Qabul yopiq'
                    when v_c.price_minor = 0 then 'Bepul boshlash'
                    else 'Ro''yxatdan o''tish va sotib olish' end;
  else
    v_ent := public.active_entitlement(v_uid, v_c.id);
    v_grad := exists (select 1 from public.graduations g where g.user_id = v_uid and g.course_id = v_c.id);
    if v_ent.id is not null then
      v_cta := 'enter'; v_label := 'Kursga kirish';
    else
      v_had := exists (select 1 from public.entitlements e where e.user_id = v_uid and e.course_id = v_c.id and e.status = 'active');
      select * into v_pending from public.orders o
       where o.user_id = v_uid and o.course_id = v_c.id and o.status = 'pending'
         and o.created_at > now() - interval '2 hours'
       order by o.created_at desc limit 1;
      if v_pending.id is not null then
        v_cta := 'pending'; v_label := 'To''lov tekshirilmoqda';
      elsif v_had and v_c.renewal_enabled then
        v_cta := case when v_checkout then 'renew' else 'unavailable' end;
        v_label := 'Kirishni uzaytirish — ' || public.fmt_money(v_c.renewal_price_minor, v_c.currency);
      elsif v_had then
        v_cta := 'expired'; v_label := 'Kirish muddati tugagan';
      elsif v_c.sale_status <> 'on_sale' then
        v_cta := 'closed'; v_label := 'Yangi qabul yopiq';
      elsif v_c.price_minor = 0 then
        v_cta := 'free'; v_label := 'Kursni boshlash';
      elsif v_checkout then
        v_cta := 'buy'; v_label := 'Sotib olish — ' || public.fmt_money(v_c.price_minor, v_c.currency);
      else
        v_cta := 'unavailable'; v_label := 'Sotuv tez orada ochiladi';
      end if;
    end if;
  end if;

  return json_build_object(
    'id', v_c.id, 'slug', v_c.slug, 'title', v_c.title, 'subtitle', v_c.subtitle, 'description', v_c.description,
    'audience', v_c.audience, 'outcomes', v_c.outcomes, 'cover_url', v_c.cover_url, 'level', v_c.level,
    'price_minor', v_c.price_minor, 'currency', v_c.currency, 'price_text',
      case when v_c.price_minor = 0 then 'Bepul' else public.fmt_money(v_c.price_minor, v_c.currency) end,
    'access_days', v_c.access_days, 'start_mode', v_c.start_mode, 'start_at', v_c.start_at,
    'start_text', case when v_c.start_mode = 'date' then public.fmt_date(v_c.start_at, v_c.timezone) end,
    'timezone', v_c.timezone, 'sale_status', v_c.sale_status, 'certificate_enabled', v_c.certificate_enabled,
    'content_complete', v_c.content_complete, 'is_demo', v_c.is_demo,
    'lessons', v_lessons, 'duration_sec', v_dur, 'syllabus', coalesce(v_syllabus, '[]'::json),
    'cta', v_cta, 'cta_label', v_label, 'pending_order', v_pending.id,
    'access', case when v_ent.id is not null then json_build_object('starts_at', v_ent.starts_at, 'expires_at', v_ent.expires_at,
              'starts_text', public.fmt_date(v_ent.starts_at, v_c.timezone), 'expires_text', public.fmt_date(v_ent.expires_at, v_c.timezone)) end,
    'graduated', coalesce(v_grad, false),
    'support_url', v_s.support_url
  );
end $$;
