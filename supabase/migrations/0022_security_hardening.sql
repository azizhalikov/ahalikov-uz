-- =====================================================================
-- ahalikov.uz — 0022: xavfsizlikni kuchaytirish (2026-12-02 audit)
--
-- 1) app_settings jadvali internetdagi har kimga ochiq edi: shaxsiy email
--    (support_email), Telegram yordam guruhi ID'si, bot xatolari va h.k.
--    Endi uni faqat admin o'qiydi. O'quvchilarga kerakli qiymatlar
--    (support_url, contact_url) baribir server funksiyalari orqali boradi.
-- 2) Supabase har bir yangi funksiyani avtomatik "anon"ga (kirmagan
--    mehmonga) ham ochib qo'yadi. Mehmonga faqat kurs sahifasi va bir nechta
--    zararsiz yordamchi funksiyalar qoladi; qolganlari faqat kirgan
--    foydalanuvchiga (ichida o'z tekshiruvlari bilan).
-- 3) Kelajakdagi funksiyalar ham mehmonga avtomatik ochilmaydi.
--    Yangi funksiya mehmonga kerak bo'lsa: grant execute ... to anon;
--
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

-- 1) app_settings: faqat admin
drop policy if exists app_settings_read on public.app_settings;
revoke select on public.app_settings from anon;
-- (app_settings_admin siyosati 0002'da: authenticated + is_admin())

-- 2) Mehmon (anon) uchun funksiyalar ro'yxatini qisqartirish
do $$
declare
  r record;
  -- Mehmonga ochiq qoladigan funksiyalar (kurs sahifasi va RLS yordamchilari)
  keep text[] := array['course_page', 'verify_certificate', 'is_admin', 'fmt_money', 'fmt_date', 'html_esc'];
begin
  for r in
    select p.oid, p.oid::regprocedure::text as sig, p.proname
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prokind = 'f'
       and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')  -- kengaytmalarnikini tegmaymiz
       and has_function_privilege('anon', p.oid, 'execute')
       and p.proname <> all (keep)
  loop
    -- kirgan foydalanuvchi oldin ishlata olgan bo'lsa — aniq ruxsat qoldiramiz
    if has_function_privilege('authenticated', r.oid, 'execute') then
      execute format('grant execute on function %s to authenticated', r.sig);
    end if;
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute format('grant execute on function %s to service_role', r.sig);
    end if;
    execute format('revoke execute on function %s from public, anon', r.sig);
  end loop;
end $$;

-- 3) Kelajakdagi funksiyalar: mehmonga avtomatik ochilmasin
alter default privileges revoke execute on functions from public;
alter default privileges in schema public revoke execute on functions from anon;
alter default privileges in schema public grant execute on functions to authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    execute 'alter default privileges in schema public grant execute on functions to service_role';
  end if;
end $$;
