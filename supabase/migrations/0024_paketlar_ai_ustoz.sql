-- =====================================================================
-- ahalikov.uz — 0024: paketlar va AI Ustoz (arxitektura v1.4)
--
-- 1) Paket — bir nechta kursni birga sotadigan mahsulot. U `courses` jadvalida
--    kind = 'package' qatori sifatida turadi, shuning uchun mavjud to'lov yo'li
--    (create_order → Paylov/test → process_payment_event → grant_entitlement,
--    refund, muddat, uzaytirish) o'zgarishsiz ishlaydi.
--    Paketga kirish huquqi berilganda trigger paketdagi HAR BIR kursga
--    "farzand" huquq yozadi (source = 'package', parent_id = paket huquqi).
--    Paket huquqining muddati/holati o'zgarsa, farzandlar ham o'zgaradi.
-- 2) Har bir kursga yo'nalish belgisi: track = ax | stocks | options | free.
--    AI Ustoz ruxsati alohida saqlanmaydi — faol huquqlardan hisoblanadi.
-- 3) Paket 1 → Paket 2 ga o'tish: create_order(p_kind => 'upgrade').
--    Narx — paketdagi upgrade_price_minor, muddat — eski paketning qolgan muddati.
-- 4) AI Ustoz jadvallari: bilim parchalari, jurnal (qarorlar), savdo hisobi,
--    javobsiz savollar navbati, foydalanish jurnali.
-- 5) options.uz kirish kodlari (vaucher) — jadval va funksiyalar tayyor, lekin
--    app_settings.optionsuz_codes_enabled = false (huquqiy masala hal bo'lguncha).
--
-- Narxlar SHARTLI (muallif hali belgilamagan) va paketlar 'draft' holatida
-- yaratiladi — saytda ko'rinmaydi, admin paneldan ochiladi.
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

-- ------------------------------------------------------------------ 1. KURS TURI VA YO'NALISH
alter table public.courses add column if not exists kind text not null default 'course';
alter table public.courses add column if not exists track text;
alter table public.courses add column if not exists upgrade_from uuid references public.courses(id) on delete set null;
alter table public.courses add column if not exists upgrade_price_minor bigint;
alter table public.courses add column if not exists gives_optionsuz boolean not null default false;
do $$ begin
  alter table public.courses add constraint courses_kind_check check (kind in ('course','package'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.courses add constraint courses_track_check check (track is null or track in ('ax','stocks','options','free'));
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.courses add constraint courses_upgrade_check check (
    (upgrade_from is null and upgrade_price_minor is null)
    or (kind = 'package' and upgrade_from is not null and upgrade_price_minor > 0 and upgrade_from <> id));
exception when duplicate_object then null; end $$;

create table if not exists public.package_courses (
  package_id uuid not null references public.courses(id) on delete cascade,
  course_id  uuid not null references public.courses(id) on delete restrict,
  position   int  not null default 0,
  primary key (package_id, course_id)
);
alter table public.package_courses enable row level security;
drop policy if exists package_courses_read on public.package_courses;
create policy package_courses_read on public.package_courses for select to anon, authenticated using (true);
drop policy if exists package_courses_admin on public.package_courses;
create policy package_courses_admin on public.package_courses for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Paket faqat oddiy kurslardan tuziladi (paket ichida paket yo'q)
create or replace function public.package_courses_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.courses where id = new.package_id and kind = 'package') then
    raise exception 'not_a_package';
  end if;
  if not exists (select 1 from public.courses where id = new.course_id and kind = 'course') then
    raise exception 'package_item_must_be_course';
  end if;
  return new;
end $$;
drop trigger if exists package_courses_guard on public.package_courses;
create trigger package_courses_guard before insert or update on public.package_courses
  for each row execute function public.package_courses_guard();

-- Kirish huquqi bor kurs turini o'zgartirib bo'lmaydi (paket ↔ kurs)
create or replace function public.course_kind_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind <> old.kind and exists (select 1 from public.entitlements where course_id = old.id) then
    raise exception 'kind_locked';
  end if;
  return new;
end $$;
drop trigger if exists course_kind_guard on public.courses;
create trigger course_kind_guard before update of kind on public.courses
  for each row execute function public.course_kind_guard();

-- ------------------------------------------------------------------ 2. FARZAND HUQUQLAR
alter table public.entitlements add column if not exists parent_id uuid references public.entitlements(id) on delete cascade;
alter table public.entitlements drop constraint if exists entitlements_source_check;
alter table public.entitlements add constraint entitlements_source_check
  check (source in ('purchase','free','admin','import','gift','package'));
create unique index if not exists entitlements_parent_course_uq
  on public.entitlements(parent_id, course_id) where parent_id is not null;

-- Paket huquqi → paketdagi har bir kurs uchun farzand huquq (holat va muddat bir xil)
create or replace function public.sync_package_children() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.parent_id is not null then return null; end if;
  if not exists (select 1 from public.courses where id = new.course_id and kind = 'package') then return null; end if;
  insert into public.entitlements (user_id, course_id, source, starts_at, expires_at, status,
                                   revoked_at, revoke_reason, granted_by, parent_id)
  select new.user_id, pc.course_id, 'package', new.starts_at, new.expires_at, new.status,
         new.revoked_at, new.revoke_reason, new.granted_by, new.id
    from public.package_courses pc where pc.package_id = new.course_id
  on conflict (parent_id, course_id) where parent_id is not null do update
     set starts_at = excluded.starts_at, expires_at = excluded.expires_at, status = excluded.status,
         revoked_at = excluded.revoked_at, revoke_reason = excluded.revoke_reason;
  return null;
end $$;
drop trigger if exists entitlements_package_sync on public.entitlements;
create trigger entitlements_package_sync after insert or update of starts_at, expires_at, status
  on public.entitlements for each row execute function public.sync_package_children();

-- Paket tarkibi o'zgarsa: yangi kurs — mavjud xaridorlarga ham ochiladi; olib tashlangan — yopiladi
create or replace function public.package_courses_sync() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into public.entitlements (user_id, course_id, source, starts_at, expires_at, status,
                                     revoked_at, revoke_reason, granted_by, parent_id)
    select e.user_id, new.course_id, 'package', e.starts_at, e.expires_at, e.status,
           e.revoked_at, e.revoke_reason, e.granted_by, e.id
      from public.entitlements e where e.course_id = new.package_id and e.parent_id is null
    on conflict (parent_id, course_id) where parent_id is not null do nothing;
    return new;
  else
    update public.entitlements c set status = 'revoked', revoked_at = now(), revoke_reason = 'package_changed'
      from public.entitlements p
     where c.parent_id = p.id and p.course_id = old.package_id and c.course_id = old.course_id and c.status = 'active';
    return old;
  end if;
end $$;
drop trigger if exists package_courses_sync on public.package_courses;
create trigger package_courses_sync after insert or delete on public.package_courses
  for each row execute function public.package_courses_sync();

revoke execute on function public.sync_package_children() from public, anon, authenticated;
revoke execute on function public.package_courses_sync() from public, anon, authenticated;
revoke execute on function public.package_courses_guard() from public, anon, authenticated;
revoke execute on function public.course_kind_guard() from public, anon, authenticated;

-- ------------------------------------------------------------------ 3. BUYURTMA: PAKETGA O'TISH
alter table public.orders add column if not exists upgrade_from_entitlement uuid references public.entitlements(id) on delete set null;

create or replace function public.create_order(p_course uuid, p_kind text default 'purchase')
returns json language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_c public.courses; v_s public.app_settings; v_provider text;
  v_amount bigint; v_days int; v_order public.orders; v_had boolean; v_from public.entitlements;
  v_kind text := p_kind;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if p_kind not in ('purchase','renewal','upgrade') then raise exception 'bad_kind'; end if;
  select * into v_c from public.courses where id = p_course;
  if v_c.id is null then raise exception 'course_not_found'; end if;
  v_s := public.settings();

  if v_s.payments_mode = 'test' and (v_c.is_demo or public.is_admin()) then v_provider := 'test';
  elsif v_s.payments_mode = 'live' and v_s.live_provider is not null then v_provider := v_s.live_provider;
  else raise exception 'checkout_unavailable'; end if;

  perform pg_advisory_xact_lock(hashtext('order:' || v_uid || p_course || p_kind));

  if p_kind = 'purchase' then
    if v_c.sale_status <> 'on_sale' then raise exception 'course_closed'; end if;
    if v_c.price_minor = 0 then raise exception 'course_is_free'; end if;
    if (public.active_entitlement(v_uid, p_course)).id is not null then
      raise exception 'already_enrolled';
    end if;
    v_amount := v_c.price_minor; v_days := v_c.access_days;
  elsif p_kind = 'upgrade' then
    -- Paket 1 → Paket 2: farqini to'laydi, yangi paket eski paketning qolgan muddatigacha ochiladi
    if v_c.kind <> 'package' or v_c.upgrade_from is null then raise exception 'upgrade_unavailable'; end if;
    if v_c.sale_status <> 'on_sale' then raise exception 'course_closed'; end if;
    if (public.active_entitlement(v_uid, p_course)).id is not null then raise exception 'already_enrolled'; end if;
    v_from := public.active_entitlement(v_uid, v_c.upgrade_from);
    if v_from.id is null or v_from.starts_at > now() then raise exception 'upgrade_unavailable'; end if;
    v_amount := v_c.upgrade_price_minor;
    v_days := case when v_from.expires_at is null then null
                   else greatest(1, ceil(extract(epoch from (v_from.expires_at - now())) / 86400))::int end;
    v_kind := 'purchase';   -- to'lov yo'lida oddiy xarid: refund qilinsa huquq qaytariladi
  else
    v_had := exists (select 1 from public.entitlements e where e.user_id = v_uid and e.course_id = p_course and e.status = 'active');
    if not v_had or not v_c.renewal_enabled then raise exception 'renewal_unavailable'; end if;
    v_amount := v_c.renewal_price_minor; v_days := v_c.renewal_days;
  end if;

  -- yaqinda yaratilgan kutilayotgan buyurtma bo'lsa — o'shani qaytaramiz
  select * into v_order from public.orders
   where user_id = v_uid and course_id = p_course and kind = v_kind and status = 'pending'
     and amount_minor = v_amount and currency = v_c.currency and provider = v_provider
     and upgrade_from_entitlement is not distinct from v_from.id
     and created_at > now() - interval '30 minutes'
   order by created_at desc limit 1;
  if v_order.id is null then
    insert into public.orders (user_id, course_id, kind, amount_minor, currency, access_days, provider, upgrade_from_entitlement)
    values (v_uid, p_course, v_kind, v_amount, v_c.currency, v_days, v_provider, v_from.id)
    returning * into v_order;
  end if;
  return json_build_object('id', v_order.id, 'number', public.order_code(v_order.number), 'provider', v_order.provider,
                           'amount_text', public.fmt_money(v_order.amount_minor, v_order.currency), 'status', v_order.status);
end $$;
revoke execute on function public.create_order(uuid, text) from public, anon;
grant execute on function public.create_order(uuid, text) to authenticated;

-- ------------------------------------------------------------------ 4. AI USTOZ RUXSATI
-- O'quvchining faol (boshlangan, muddati o'tmagan) huquqlaridan yo'nalishlar to'plami.
create or replace function public.ustoz_tracks_for(p_uid uuid)
returns text[] language sql stable security definer set search_path = public as $$
  select case
    when p_uid is null then array[]::text[]
    when exists (select 1 from public.profiles where id = p_uid and role = 'admin') then array['ax','free','options','stocks']
    else coalesce((
      select array_agg(distinct c.track order by c.track)
        from public.entitlements e join public.courses c on c.id = e.course_id
       where e.user_id = p_uid and e.status = 'active' and e.starts_at <= now()
         and (e.expires_at is null or e.expires_at > now())
         and c.kind = 'course' and c.track in ('ax','stocks','options')), array[]::text[])
  end;
$$;
revoke execute on function public.ustoz_tracks_for(uuid) from public, anon, authenticated;

-- Kirgan o'quvchi uchun: qaysi yo'nalishlar ochiq va AI Ustoz umuman ochiqmi
create or replace function public.ustoz_status()
returns json language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_tracks text[]; v_name text;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  v_tracks := public.ustoz_tracks_for(v_uid);
  select coalesce(nullif(full_name, ''), email) into v_name from public.profiles where id = v_uid;
  return json_build_object(
    'user_id', v_uid, 'name', v_name, 'is_admin', public.is_admin(),
    'enabled', cardinality(v_tracks) > 0,
    'tracks', to_json(v_tracks),
    -- Bilim bazasidan foydalanish ruxsati: paket yo'nalishlari + bepul material
    'access', to_json(case when cardinality(v_tracks) > 0 then array_append(v_tracks, 'free') else array[]::text[] end),
    'packages', (select coalesce(json_agg(json_build_object(
                    'id', c.id, 'slug', c.slug, 'title', c.title, 'expires_at', e.expires_at) order by c.sort), '[]'::json)
                   from public.entitlements e join public.courses c on c.id = e.course_id
                  where e.user_id = v_uid and c.kind = 'package' and e.parent_id is null and e.status = 'active'
                    and (e.expires_at is null or e.expires_at > now())));
end $$;

-- ------------------------------------------------------------------ 5. AI USTOZ JADVALLARI
-- Bilim parchalari (darslar, konspekt, savol-javob). track bo'yicha filtrlanadi.
create table if not exists public.ustoz_chunks (
  id          text primary key check (id ~ '^[a-z0-9._-]{2,80}$'),
  lesson_ref  text not null,               -- AI Ustoz ichidagi dars ID
  course_id   uuid references public.courses(id) on delete set null,  -- ahalikov.uz kursi (bo'lsa)
  course      text not null,               -- ko'rinadigan nom: AX / Opsion / Asoslar / Platforma / Stocks
  topic       text not null,
  version     text not null default '1',
  track       text not null check (track in ('ax','stocks','options','free')),
  status      text not null default 'draft' check (status in ('draft','review','published')),
  demo        boolean not null default false,
  heading     text not null,
  body        text not null check (char_length(body) between 1 and 20000),
  source      jsonb not null default '{}'::jsonb,
  error_tags  text[] not null default '{}',
  updated_at  timestamptz not null default now()
);
create index if not exists ustoz_chunks_track_idx on public.ustoz_chunks(track, status);

-- Replay qarorlari jurnali. decision_id — mijozda yaratiladi, takror yozilmaydi.
create table if not exists public.ustoz_decisions (
  user_id      uuid not null references public.profiles(id) on delete cascade,
  decision_id  text not null check (char_length(decision_id) between 1 and 100),
  rule_version text,
  entry        jsonb not null,
  created_at   timestamptz not null default now(),
  primary key (user_id, decision_id)
);

-- Savdo hisobi (faqat o'qilgan bitimlar va o'quvchi tanlagan qoidalar). Savdo huquqi yo'q.
create table if not exists public.ustoz_accounts (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  data        jsonb not null default '{"trades":[]}'::jsonb,
  updated_at  timestamptz not null default now()
);

-- Darslarda javobi topilmagan savollar — muallif navbati
create table if not exists public.ustoz_queue (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid references public.profiles(id) on delete set null,
  question   text not null check (char_length(question) between 1 and 2000),
  screen     text,
  status     text not null default 'open' check (status in ('open','answered','dismissed')),
  created_at timestamptz not null default now()
);

-- Foydalanish jurnali (AI server yuklamasini va eng ko'p so'raladigan mavzularni ko'rish uchun)
create table if not exists public.ustoz_usage (
  id         bigserial primary key,
  user_id    uuid references public.profiles(id) on delete set null,
  mode       text not null,
  lesson_ref text,
  created_at timestamptz not null default now()
);
create index if not exists ustoz_usage_user_idx on public.ustoz_usage(user_id, created_at desc);

alter table public.ustoz_chunks    enable row level security;
alter table public.ustoz_decisions enable row level security;
alter table public.ustoz_accounts  enable row level security;
alter table public.ustoz_queue     enable row level security;
alter table public.ustoz_usage     enable row level security;
-- To'g'ridan-to'g'ri o'qish/yozish faqat adminga; o'quvchilar faqat funksiyalar orqali.
do $$ declare t text; begin
  foreach t in array array['ustoz_chunks','ustoz_decisions','ustoz_accounts','ustoz_queue','ustoz_usage'] loop
    execute format('drop policy if exists %I on public.%I', t || '_admin', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t || '_admin', t);
  end loop;
end $$;

-- O'quvchiga ochiq bilim parchalari (faqat nashr etilgan va ruxsat berilgan yo'nalishlar)
create or replace function public.ustoz_knowledge()
returns json language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_tracks text[];
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  v_tracks := public.ustoz_tracks_for(v_uid);
  if cardinality(v_tracks) = 0 then raise exception 'ustoz_locked'; end if;
  v_tracks := array_append(v_tracks, 'free');
  return (select coalesce(json_agg(json_build_object(
            'id', k.id, 'lessonId', k.lesson_ref, 'course', k.course, 'topic', k.topic, 'version', k.version,
            'access', k.track, 'status', k.status, 'demo', k.demo, 'heading', k.heading, 'text', k.body,
            'source', k.source, 'errorTags', k.error_tags) order by k.id), '[]'::json)
            from public.ustoz_chunks k
           where k.status = 'published' and k.track = any (v_tracks));
end $$;

-- Savol berildi: foydalanish yoziladi; manba topilmasa — muallif navbatiga
create or replace function public.ustoz_log_ask(p_question text, p_screen text, p_found boolean, p_lesson_ref text default null)
returns json language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if cardinality(public.ustoz_tracks_for(v_uid)) = 0 then raise exception 'ustoz_locked'; end if;
  if coalesce(btrim(p_question), '') = '' then raise exception 'empty_question'; end if;
  -- bir o'quvchidan daqiqasiga 30 tadan ortiq yozuv qabul qilinmaydi (spamdan himoya)
  if (select count(*) from public.ustoz_usage where user_id = v_uid and created_at > now() - interval '1 minute') >= 30 then
    raise exception 'too_many_requests';
  end if;
  insert into public.ustoz_usage (user_id, mode, lesson_ref)
  values (v_uid, case when p_found then 'search' else 'not-found' end, left(p_lesson_ref, 80));
  if not p_found then
    insert into public.ustoz_queue (user_id, question, screen) values (v_uid, left(p_question, 2000), left(p_screen, 40));
  end if;
  return json_build_object('queued', not p_found);
end $$;

-- Jurnal: idempotent sinxron. Faqat o'z nomidan (entry.decision.userId = auth.uid()).
create or replace function public.ustoz_sync(p_items jsonb)
returns json language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_item jsonb; v_saved int := 0; v_dup int := 0; v_rej int := 0; v_n int;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if not ('ax' = any (public.ustoz_tracks_for(v_uid))) then raise exception 'ustoz_locked'; end if;
  if jsonb_typeof(coalesce(p_items, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_items, '[]'::jsonb)) > 500 then
    raise exception 'bad_items';
  end if;
  for v_item in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    if coalesce(v_item #>> '{decision,id}', '') = '' or v_item #>> '{decision,userId}' is distinct from v_uid::text
       or length(v_item::text) > 20000 then
      v_rej := v_rej + 1; continue;
    end if;
    insert into public.ustoz_decisions (user_id, decision_id, rule_version, entry)
    values (v_uid, v_item #>> '{decision,id}', v_item #>> '{decision,ruleVersion}', v_item)
    on conflict (user_id, decision_id) do nothing;
    get diagnostics v_n = row_count;
    if v_n = 1 then v_saved := v_saved + 1; else v_dup := v_dup + 1; end if;
  end loop;
  return json_build_object('saved', v_saved, 'duplicates', v_dup, 'rejected', v_rej,
    'journal', (select coalesce(json_agg(d.entry order by d.created_at, d.decision_id), '[]'::json)
                  from public.ustoz_decisions d where d.user_id = v_uid));
end $$;

-- Savdo hisobi: o'qish va saqlash (faqat o'ziniki). Hajm cheklangan.
create or replace function public.ustoz_account_get()
returns json language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if not ('ax' = any (public.ustoz_tracks_for(v_uid))) then raise exception 'ustoz_locked'; end if;
  return coalesce((select data::json from public.ustoz_accounts where user_id = v_uid), '{"trades":[]}'::json);
end $$;

create or replace function public.ustoz_account_put(p_data jsonb)
returns json language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if not ('ax' = any (public.ustoz_tracks_for(v_uid))) then raise exception 'ustoz_locked'; end if;
  if jsonb_typeof(p_data) <> 'object' or jsonb_typeof(p_data -> 'trades') <> 'array' then raise exception 'bad_account'; end if;
  if jsonb_array_length(p_data -> 'trades') > 20000 or octet_length(p_data::text) > 8000000 then raise exception 'account_too_large'; end if;
  insert into public.ustoz_accounts (user_id, data, updated_at) values (v_uid, p_data, now())
  on conflict (user_id) do update set data = excluded.data, updated_at = now();
  return json_build_object('ok', true, 'trades', jsonb_array_length(p_data -> 'trades'));
end $$;

-- Admin: navbat va o'quvchilar ko'p qiladigan xatolar
create or replace function public.admin_ustoz_overview()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return json_build_object(
    'queue', (select coalesce(json_agg(json_build_object('id', q.id, 'question', q.question, 'screen', q.screen,
                'at', q.created_at, 'student', p.email) order by q.created_at desc), '[]'::json)
                from public.ustoz_queue q left join public.profiles p on p.id = q.user_id where q.status = 'open'),
    'struggles', (select coalesce(json_object_agg(t, n), '{}'::json) from (
                    select br ->> 'type' t, count(*) n
                      from public.ustoz_decisions d, jsonb_array_elements(d.entry #> '{evaluation,breaches}') br
                     group by 1) x),
    'students', (select count(distinct user_id) from public.ustoz_decisions),
    'asks_7d', (select count(*) from public.ustoz_usage where created_at > now() - interval '7 days'));
end $$;

-- ------------------------------------------------------------------ 6. KABINET: PAKETLAR ALOHIDA
-- Paket qatorlari "kurs" sifatida ko'rsatilmaydi (ularda dars yo'q) — o'rniga paketdagi kurslar chiqadi.
create or replace function public.my_dashboard()
returns json language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_tracks text[];
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  v_tracks := public.ustoz_tracks_for(v_uid);
  return json_build_object(
    'courses', (select coalesce(json_agg(public.course_progress(x.course_id, v_uid) order by x.last_at desc nulls last), '[]'::json)
                from (select e.course_id,
                             greatest(max(e.created_at), (select max(lp.updated_at) from public.lesson_progress lp
                                                           where lp.user_id = v_uid and lp.course_id = e.course_id)) last_at
                        from public.entitlements e
                        join public.courses c on c.id = e.course_id
                       where e.user_id = v_uid and e.status = 'active' and c.kind = 'course'
                       group by e.course_id) x),
    'packages', (select coalesce(json_agg(json_build_object('slug', c.slug, 'title', c.title,
                    'expires_at', e.expires_at, 'active', e.expires_at is null or e.expires_at > now()) order by c.sort), '[]'::json)
                   from public.entitlements e join public.courses c on c.id = e.course_id
                  where e.user_id = v_uid and e.status = 'active' and c.kind = 'package' and e.parent_id is null),
    'ustoz', json_build_object('enabled', cardinality(v_tracks) > 0, 'tracks', to_json(v_tracks)),
    'optionsuz_code', (select json_build_object('code', v.code, 'plan', v.plan, 'months', v.months)
                         from public.optionsuz_codes v where v.assigned_to = v_uid
                          and (public.settings()).optionsuz_codes_enabled
                        order by v.assigned_at desc limit 1),
    'support_url', (public.settings()).support_url);
end $$;

-- Paket sahifasi uchun: tarkibi va (bo'lsa) paketga o'tish taklifi. Mehmonga ham ochiq.
create or replace function public.package_info(p_slug text)
returns json language plpgsql stable security definer set search_path = public as $$
declare v_c public.courses; v_uid uuid := auth.uid(); v_from public.entitlements; v_up json := null; v_f public.courses;
begin
  select * into v_c from public.courses where slug = p_slug;
  if v_c.id is null or v_c.kind <> 'package' or (v_c.sale_status = 'draft' and not public.is_admin()) then return null; end if;
  if v_c.upgrade_from is not null then
    select * into v_f from public.courses where id = v_c.upgrade_from;
    if v_uid is not null then v_from := public.active_entitlement(v_uid, v_c.upgrade_from); end if;
    v_up := json_build_object('from_title', v_f.title, 'from_slug', v_f.slug,
              'price_text', public.fmt_money(v_c.upgrade_price_minor, v_c.currency),
              'available', v_from.id is not null and v_from.starts_at <= now()
                           and (public.active_entitlement(v_uid, v_c.id)).id is null,
              'until', v_from.expires_at);
  end if;
  return json_build_object('kind', 'package',
    'courses', (select coalesce(json_agg(json_build_object('slug', k.slug, 'title', k.title, 'subtitle', k.subtitle,
                  'track', k.track) order by pc.position, k.sort), '[]'::json)
                  from public.package_courses pc join public.courses k on k.id = pc.course_id where pc.package_id = v_c.id),
    'ai_ustoz', exists (select 1 from public.package_courses pc join public.courses k on k.id = pc.course_id
                         where pc.package_id = v_c.id and k.track in ('ax','stocks','options')),
    'gives_optionsuz', v_c.gives_optionsuz,
    'upgrade', v_up);
end $$;
grant execute on function public.package_info(text) to anon, authenticated;

-- ------------------------------------------------------------------ 7. options.uz KIRISH KODLARI (o'chiq)
alter table public.app_settings add column if not exists optionsuz_codes_enabled boolean not null default false;

create table if not exists public.optionsuz_codes (
  code        text primary key check (code ~ '^[A-Z0-9-]{6,40}$'),
  plan        text not null default 'Pro',
  months      int  not null default 12 check (months between 1 and 60),
  batch       text,
  assigned_to uuid references public.profiles(id) on delete set null,
  assigned_entitlement uuid unique references public.entitlements(id) on delete set null,
  assigned_at timestamptz,
  created_at  timestamptz not null default now()
);
alter table public.optionsuz_codes enable row level security;
drop policy if exists optionsuz_codes_admin on public.optionsuz_codes;
create policy optionsuz_codes_admin on public.optionsuz_codes for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- options.uz beradigan paket xarid qilinganda bo'sh koddan bittasi biriktiriladi (faqat yoqilgan bo'lsa)
create or replace function public.assign_optionsuz_code() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_code text;
begin
  if new.parent_id is not null or new.status <> 'active' then return null; end if;
  if not (public.settings()).optionsuz_codes_enabled then return null; end if;
  if not exists (select 1 from public.courses where id = new.course_id and kind = 'package' and gives_optionsuz) then return null; end if;
  if exists (select 1 from public.optionsuz_codes where assigned_entitlement = new.id) then return null; end if;
  select code into v_code from public.optionsuz_codes where assigned_to is null order by created_at, code
     for update skip locked limit 1;
  if v_code is null then
    insert into public.audit_log (action, user_id, course_id, details)
    values ('optionsuz_codes_empty', new.user_id, new.course_id, jsonb_build_object('entitlement', new.id));
    return null;
  end if;
  update public.optionsuz_codes set assigned_to = new.user_id, assigned_entitlement = new.id, assigned_at = now()
   where code = v_code;
  return null;
end $$;
drop trigger if exists entitlements_optionsuz_code on public.entitlements;
create trigger entitlements_optionsuz_code after insert on public.entitlements
  for each row execute function public.assign_optionsuz_code();
revoke execute on function public.assign_optionsuz_code() from public, anon, authenticated;

create or replace function public.admin_optionsuz_import(p_codes text[], p_plan text default 'Pro', p_months int default 12, p_batch text default null)
returns json language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  perform public.require_admin();
  insert into public.optionsuz_codes (code, plan, months, batch)
  select distinct upper(btrim(c)), p_plan, p_months, p_batch from unnest(p_codes) c where coalesce(btrim(c), '') <> ''
  on conflict (code) do nothing;
  get diagnostics v_n = row_count;
  return json_build_object('added', v_n, 'free', (select count(*) from public.optionsuz_codes where assigned_to is null));
end $$;

-- ------------------------------------------------------------------ 8. BOSHLANG'ICH MA'LUMOT (SHARTLI)
-- Mavjud kurslarga yo'nalish belgisi
update public.courses set track = 'ax'      where slug = 'ax-tizimi' and track is null;
update public.courses set track = 'options' where slug in ('optionlar-asoslari', 'option-start') and track is null;
update public.courses set track = 'stocks'  where slug = 'aqsh-aksiyalari-asoslari' and track is null;
update public.courses set track = 'free'    where slug = 'optionlar-boshlovchilar-uchun' and track is null;

-- «options.uz'dan foydalanish» o'quv dasturi (qoralama kurs, faqat Paket 2 da)
insert into public.courses (id, slug, title, subtitle, price_minor, currency, sale_status, certificate_enabled, content_complete, track, sort)
values ('0f000000-0000-4000-8000-000000000024', 'options-uz-dan-foydalanish', 'options.uz''dan foydalanish',
        'Kalkulyator, demo savdo, portfel va stress-test — amaliy topshiriqlar bilan', 0, 'UZS', 'draft', false, false, 'options', 50)
on conflict (slug) do nothing;

-- Paketlar (qoralama, narx va muddat SHARTLI — admin paneldan o'zgartiriladi)
insert into public.courses (id, slug, title, subtitle, kind, price_minor, currency, access_days, sale_status,
                            certificate_enabled, content_complete, sort)
values
 ('0f000000-0000-4000-8000-0000000000a1', 'paket-ax', 'Paket 1: AX tizim',
  'AX darslari, Replay mashqlari, jurnal, savdo hisobi tahlili va AI Ustoz', 'package', 300000000, 'UZS', 365, 'draft', false, false, 1),
 ('0f000000-0000-4000-8000-0000000000a2', 'paket-ax-stocks-options', 'Paket 2: AX + Stocks + Options',
  'AX, aksiyalar va optionlar, options.uz''dan foydalanish dasturi va AI Ustoz', 'package', 600000000, 'UZS', 365, 'draft', false, false, 2)
on conflict (slug) do nothing;
update public.courses set upgrade_from = '0f000000-0000-4000-8000-0000000000a1', upgrade_price_minor = 300000000, gives_optionsuz = true
 where id = '0f000000-0000-4000-8000-0000000000a2' and upgrade_from is null;

insert into public.package_courses (package_id, course_id, position)
select '0f000000-0000-4000-8000-0000000000a1'::uuid, id, 1 from public.courses where slug = 'ax-tizimi'
on conflict do nothing;
insert into public.package_courses (package_id, course_id, position)
select '0f000000-0000-4000-8000-0000000000a2'::uuid, c.id, x.pos
  from (values ('ax-tizimi', 1), ('aqsh-aksiyalari-asoslari', 2), ('option-start', 3), ('options-uz-dan-foydalanish', 4)) x(slug, pos)
  join public.courses c on c.slug = x.slug
on conflict do nothing;

-- ------------------------------------------------------------------ 9. HUQUQLAR (0022 qo'llanmagan bazada ham to'g'ri)
-- Yangi funksiyalar mehmonga (anon) yopiq, faqat kirgan foydalanuvchiga ochiq; package_info — hammaga.
do $$ declare f text; begin
  foreach f in array array[
    'public.ustoz_status()', 'public.ustoz_knowledge()', 'public.ustoz_log_ask(text, text, boolean, text)',
    'public.ustoz_sync(jsonb)', 'public.ustoz_account_get()', 'public.ustoz_account_put(jsonb)',
    'public.admin_ustoz_overview()', 'public.admin_optionsuz_import(text[], text, integer, text)', 'public.my_dashboard()'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
grant execute on function public.package_info(text) to anon, authenticated;
