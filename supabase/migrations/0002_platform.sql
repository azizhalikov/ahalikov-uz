-- =====================================================================
-- ahalikov.uz — 0002: to'liq kurs platformasi
-- Kurs → mavzu → dars → test, to'lov va avtomatik kirish, server tomonida
-- progress va qulflash, testlar, bitiruv/sertifikat, email navbati, fon
-- vazifalari, audit.
-- 0001_init.sql dan keyin ishga tushiriladi. Qayta ishga tushirish xavfsiz
-- (v1 kurs jadvallari faqat birinchi marta almashtiriladi).
-- Barcha vaqtlar UTC (timestamptz). Summalar — eng kichik birlikda (tiyin/sent).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0. v1 kurs jadvallarini almashtirish (haqiqiy ma'lumot yo'q edi)
-- ---------------------------------------------------------------------
do $$
begin
  -- v1 belgisi: courses jadvalida "status" ustuni bor, "sale_status" yo'q
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'courses' and column_name = 'status')
     and not exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'courses' and column_name = 'sale_status') then
    drop table if exists public.lesson_progress cascade;
    drop table if exists public.enrollments cascade;
    drop table if exists public.waitlist cascade;
    drop table if exists public.lessons cascade;
    drop table if exists public.courses cascade;
    drop function if exists public.course_outline(text);
    drop function if exists public.is_enrolled(uuid);
    drop function if exists public.admin_stats();
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 1. SOZLAMALAR
-- ---------------------------------------------------------------------
create table if not exists public.app_settings (
  id                    int primary key default 1 check (id = 1),
  site_url              text not null default 'https://ahalikov.uz',
  support_url           text default 'https://t.me/azizhalikov',
  support_email         text default 'forexsenyou@gmail.com',
  -- off: pullik checkout o'chiq; test: faqat demo kurslar/admin uchun test to'lov; live: real provayder
  payments_mode         text not null default 'test' check (payments_mode in ('off','test','live')),
  live_provider         text,                       -- masalan 'payme' (ulanganda)
  completion_threshold  int  not null default 98 check (completion_threshold between 50 and 100),
  reminders_enabled     boolean not null default true,
  inactivity_days       int  not null default 3 check (inactivity_days between 1 and 60),
  expiry_notice_days    int  not null default 3 check (expiry_notice_days between 1 and 60),
  updated_at            timestamptz not null default now()
);
insert into public.app_settings (id) values (1) on conflict (id) do nothing;

alter table public.profiles add column if not exists email_reminders boolean not null default true;

-- ---------------------------------------------------------------------
-- 2. KURS TUZILMASI
-- ---------------------------------------------------------------------
create table if not exists public.courses (
  id                   uuid primary key default gen_random_uuid(),
  slug                 text not null unique check (slug ~ '^[a-z0-9-]{2,80}$'),
  title                text not null check (char_length(title) between 2 and 160),
  subtitle             text,                 -- qisqa tavsif
  description          text,                 -- batafsil
  audience             text,                 -- kimlar uchun (har qator — band)
  outcomes             text,                 -- o'quv natijasi (har qator — band)
  cover_url            text,
  level                text,
  price_minor          bigint not null default 0 check (price_minor >= 0),
  currency             text not null default 'UZS' check (currency in ('UZS','USD')),
  access_days          int check (access_days is null or access_days between 1 and 3650),
  start_mode           text not null default 'immediate' check (start_mode in ('immediate','date')),
  start_at             timestamptz,
  timezone             text not null default 'Asia/Tashkent',
  sale_status          text not null default 'draft' check (sale_status in ('draft','on_sale','closed','archived')),
  certificate_enabled  boolean not null default true,
  content_complete     boolean not null default false,   -- kurs nashri yakunlangan
  renewal_enabled      boolean not null default false,
  renewal_price_minor  bigint check (renewal_price_minor is null or renewal_price_minor > 0),
  renewal_days         int check (renewal_days is null or renewal_days between 1 and 3650),
  refund_policy        text not null default 'revoke' check (refund_policy in ('revoke','keep')),
  is_demo              boolean not null default false,
  sort                 int not null default 0,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now(),
  constraint start_date_needed check (start_mode = 'immediate' or start_at is not null),
  constraint renewal_complete check (not renewal_enabled or (renewal_price_minor is not null and renewal_days is not null))
);

create table if not exists public.modules (
  id          uuid primary key default gen_random_uuid(),
  course_id   uuid not null references public.courses(id) on delete cascade,
  title       text not null check (char_length(title) between 1 and 200),
  position    int  not null default 0,
  published   boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists modules_course_idx on public.modules(course_id, position);

create table if not exists public.lessons (
  id               uuid primary key default gen_random_uuid(),
  module_id        uuid not null references public.modules(id) on delete cascade,
  course_id        uuid not null references public.courses(id) on delete cascade,
  title            text not null check (char_length(title) between 1 and 200),
  position         int  not null default 0,
  duration_sec     int  check (duration_sec is null or duration_sec between 1 and 36000),
  video_provider   text not null default 'none' check (video_provider in ('none','storage','bunny')),
  video_ref        text,          -- storage: 'lessons/<id>/video.mp4'; bunny: video GUID
  subtitle_ref     text,          -- storage yo'li (.vtt)
  attachments      jsonb not null default '[]'::jsonb,  -- [{name, path}]
  body             text,
  is_free_preview  boolean not null default false,
  published        boolean not null default false,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index if not exists lessons_module_idx on public.lessons(module_id, position);
create index if not exists lessons_course_idx on public.lessons(course_id);

create table if not exists public.quizzes (
  id            uuid primary key default gen_random_uuid(),
  module_id     uuid not null unique references public.modules(id) on delete cascade,
  course_id     uuid not null references public.courses(id) on delete cascade,
  title         text not null default 'Mavzu testi',
  required      boolean not null default true,
  pass_percent  int not null default 80 check (pass_percent between 1 and 100),
  published     boolean not null default false,
  version       int not null default 1,
  created_at    timestamptz not null default now()
);

create table if not exists public.questions (
  id              uuid primary key default gen_random_uuid(),
  quiz_id         uuid not null references public.quizzes(id) on delete cascade,
  position        int not null default 0,
  text            text not null check (char_length(text) between 1 and 2000),
  options         jsonb not null,           -- [{"id":"a","text":"..."}]
  correct_option  text not null,
  explanation     text,
  active          boolean not null default true,
  created_at      timestamptz not null default now(),
  constraint options_array check (jsonb_typeof(options) = 'array' and jsonb_array_length(options) between 2 and 8)
);
create index if not exists questions_quiz_idx on public.questions(quiz_id, position);

-- Savollar o'zgarsa test versiyasi oshadi (eski urinishlar o'z nusxasini saqlaydi)
create or replace function public.bump_quiz_version()
returns trigger language plpgsql as $$
begin
  update public.quizzes set version = version + 1 where id = coalesce(new.quiz_id, old.quiz_id);
  return coalesce(new, old);
end $$;
drop trigger if exists questions_bump_version on public.questions;
create trigger questions_bump_version after insert or update or delete on public.questions
  for each row execute function public.bump_quiz_version();

-- Kirish huquqi (bir kursga bir nechta manbadan bo'lishi mumkin: xarid, sovg'a, import)
create table if not exists public.entitlements (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references public.profiles(id) on delete cascade,
  course_id      uuid not null references public.courses(id) on delete cascade,
  source         text not null check (source in ('purchase','free','admin','import','gift')),
  order_id       uuid unique,
  status         text not null default 'active' check (status in ('active','revoked')),
  starts_at      timestamptz not null default now(),
  expires_at     timestamptz,
  granted_by     uuid,
  revoked_at     timestamptz,
  revoke_reason  text,
  created_at     timestamptz not null default now()
);
create index if not exists entitlements_user_course_idx on public.entitlements(user_id, course_id);

-- Hali ro'yxatdan o'tmagan email'lar uchun import (ro'yxatdan o'tganda beriladi)
create table if not exists public.pending_grants (
  id          uuid primary key default gen_random_uuid(),
  email       text not null,
  course_id   uuid not null references public.courses(id) on delete cascade,
  access_days int,
  source      text not null default 'import',
  created_by  uuid,
  reason      text,
  created_at  timestamptz not null default now(),
  claimed_at  timestamptz,
  unique (email, course_id)
);

create table if not exists public.waitlist (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  course_id  uuid not null references public.courses(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, course_id)
);

-- ---------------------------------------------------------------------
-- 3. BUYURTMALAR VA TO'LOV
-- ---------------------------------------------------------------------
create sequence if not exists public.order_number_seq start 1001;

create table if not exists public.orders (
  id                 uuid primary key default gen_random_uuid(),
  number             bigint not null unique default nextval('public.order_number_seq'),
  user_id            uuid not null references public.profiles(id) on delete restrict,
  course_id          uuid not null references public.courses(id) on delete restrict,
  kind               text not null default 'purchase' check (kind in ('purchase','renewal')),
  amount_minor       bigint not null check (amount_minor > 0),
  currency           text not null,
  access_days        int,                  -- xarid paytidagi qiymat
  status             text not null default 'pending'
                     check (status in ('pending','paid','failed','canceled','refunded','partially_refunded','disputed')),
  provider           text not null,
  provider_txn_id    text,
  receipt_url        text,
  refunded_minor     bigint not null default 0,
  attention          text,                 -- avtomatik hal bo'lmagan muammo sababi
  attention_at       timestamptz,
  attention_resolved boolean not null default false,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  paid_at            timestamptz
);
create index if not exists orders_user_idx on public.orders(user_id, created_at desc);
create index if not exists orders_status_idx on public.orders(status, created_at);

create table if not exists public.payment_events (
  id               uuid primary key default gen_random_uuid(),
  provider         text not null,
  event_key        text not null unique,   -- provayder xabar ID'si (takrorni bloklaydi)
  order_id         uuid references public.orders(id),
  type             text not null check (type in ('paid','failed','canceled','refund','dispute')),
  amount_minor     bigint,
  currency         text,
  provider_txn_id  text,
  payload          jsonb,
  received_at      timestamptz not null default now(),
  result           text
);

-- Test provayderi: "provayder tomonidagi" holat (real provayderda bu ularning serverida)
create table if not exists public.test_provider_txns (
  id            uuid primary key default gen_random_uuid(),
  order_id      uuid not null references public.orders(id),
  txn_id        text not null unique,
  status        text not null check (status in ('paid','failed','canceled','refunded')),
  amount_minor  bigint not null,
  currency      text not null,
  notified      boolean not null default false,
  created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 4. PROGRESS, TESTLAR, BITIRUV
-- ---------------------------------------------------------------------
create table if not exists public.lesson_progress (
  user_id            uuid not null references public.profiles(id) on delete cascade,
  lesson_id          uuid not null references public.lessons(id) on delete cascade,
  course_id          uuid not null references public.courses(id) on delete cascade,
  watched            int4multirange not null default '{}'::int4multirange,
  position_sec       int not null default 0,
  completed_at       timestamptz,
  completed_by       text,               -- 'watch' | 'admin'
  last_heartbeat_at  timestamptz,
  heartbeats         int not null default 0,
  updated_at         timestamptz not null default now(),
  primary key (user_id, lesson_id)
);
create index if not exists lesson_progress_course_idx on public.lesson_progress(course_id, user_id);

create table if not exists public.quiz_attempts (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  quiz_id       uuid not null references public.quizzes(id) on delete cascade,
  course_id     uuid not null references public.courses(id) on delete cascade,
  quiz_version  int not null,
  questions     jsonb not null,          -- urinish boshlangandagi savollar nusxasi (to'g'ri javoblar bilan)
  answers       jsonb not null default '{}'::jsonb,
  pass_percent  int not null,
  required      boolean not null,
  status        text not null default 'in_progress' check (status in ('in_progress','submitted')),
  score         int,
  total         int,
  percent       int,
  passed        boolean,
  started_at    timestamptz not null default now(),
  submitted_at  timestamptz
);
create unique index if not exists quiz_attempt_one_open on public.quiz_attempts(user_id, quiz_id) where status = 'in_progress';
create index if not exists quiz_attempts_user_idx on public.quiz_attempts(user_id, quiz_id);

create table if not exists public.graduations (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null references public.profiles(id) on delete cascade,
  course_id     uuid not null references public.courses(id) on delete cascade,
  completed_at  timestamptz not null default now(),
  unique (user_id, course_id)
);

create table if not exists public.certificates (
  id             uuid primary key default gen_random_uuid(),
  graduation_id  uuid not null unique references public.graduations(id) on delete cascade,
  user_id        uuid not null references public.profiles(id) on delete cascade,
  course_id      uuid not null references public.courses(id) on delete cascade,
  code           text not null unique,
  full_name      text not null,
  course_title   text not null,
  completed_at   timestamptz not null,
  created_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 5. XABARLAR, FON VAZIFALARI, AUDIT
-- ---------------------------------------------------------------------
create table if not exists public.email_outbox (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid references public.profiles(id) on delete set null,
  to_email         text not null,
  template         text not null,
  dedupe_key       text not null unique,     -- bir hodisaga bitta xat
  subject          text not null,
  body             text not null,
  link             text,
  status           text not null default 'queued' check (status in ('queued','sent','failed','captured','skipped')),
  attempts         int not null default 0,
  next_attempt_at  timestamptz not null default now(),
  last_error       text,
  created_at       timestamptz not null default now(),
  sent_at          timestamptz
);
create index if not exists email_outbox_queue_idx on public.email_outbox(status, next_attempt_at);

create table if not exists public.job_runs (
  name             text primary key,
  runs             int not null default 0,
  last_started_at  timestamptz,
  last_success_at  timestamptz,
  last_error       text,
  last_error_at    timestamptz
);

create table if not exists public.audit_log (
  id          uuid primary key default gen_random_uuid(),
  actor_id    uuid,
  action      text not null,
  user_id     uuid,
  course_id   uuid,
  details     jsonb,
  reason      text,
  created_at  timestamptz not null default now()
);
create index if not exists audit_user_idx on public.audit_log(user_id, created_at desc);

-- ---------------------------------------------------------------------
-- 6. YORDAMCHI FUNKSIYALAR
-- ---------------------------------------------------------------------
create or replace function public.settings()
returns public.app_settings language sql stable security definer set search_path = public as $$
  select * from public.app_settings where id = 1;
$$;

create or replace function public.fmt_money(p_minor bigint, p_currency text)
returns text language sql immutable as $$
  select case p_currency
    when 'UZS' then regexp_replace(to_char(p_minor / 100, 'FM999G999G999G999'), ',', ' ', 'g') || ' so''m'
    else '$' || to_char(p_minor / 100.0, 'FM999G999G990D00')
  end;
$$;

create or replace function public.fmt_date(p_ts timestamptz, p_tz text default 'Asia/Tashkent')
returns text language sql stable as $$
  select to_char(p_ts at time zone coalesce(p_tz, 'Asia/Tashkent'), 'DD.MM.YYYY');
$$;

create or replace function public.order_code(p_number bigint)
returns text language sql immutable as $$ select 'AH-' || p_number::text $$;

-- Faol kirish huquqi (eng uzoq muddatlisi)
create or replace function public.active_entitlement(p_uid uuid, p_course uuid)
returns public.entitlements language sql stable security definer set search_path = public as $$
  select * from public.entitlements
  where user_id = p_uid and course_id = p_course and status = 'active'
    and (expires_at is null or expires_at > now())
  order by (expires_at is null) desc, expires_at desc, starts_at
  limit 1;
$$;

create or replace function public.multirange_len(m int4multirange)
returns int language sql immutable as $$
  select coalesce(sum(upper(r) - lower(r)), 0)::int from unnest(m) r;
$$;

-- Email navbatga qo'yish (takror bo'lsa — hech narsa qilmaydi)
create or replace function public.enqueue_email(p_uid uuid, p_template text, p_dedupe text,
                                                p_subject text, p_body text, p_link text)
returns void language plpgsql security definer set search_path = public as $$
declare v_email text;
begin
  select email into v_email from public.profiles where id = p_uid;
  if v_email is null then return; end if;
  insert into public.email_outbox (user_id, to_email, template, dedupe_key, subject, body, link)
  values (p_uid, v_email, p_template, p_dedupe, p_subject, p_body, p_link)
  on conflict (dedupe_key) do nothing;
end $$;

-- ---------------------------------------------------------------------
-- 7. KURS ELEMENTLARI VA QULFLASH (yagona manba)
-- Har bir element: dars yoki test. Ketma-ketlik: mavzu tartibi → darslar → mavzu testi.
-- Element ochiq bo'lishi uchun undan oldingi barcha majburiy elementlar bajarilgan bo'lishi kerak.
-- ---------------------------------------------------------------------
create or replace function public.course_items(p_course uuid, p_uid uuid)
returns table (
  seq int, item_type text, item_id uuid, module_id uuid, module_title text, module_no int,
  item_no int, title text, duration_sec int, required boolean, is_free_preview boolean,
  status text, lock_reason text, position_sec int, watched_sec int
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_course public.courses;
  v_ent public.entitlements;
  v_access boolean;
  v_started boolean;
  v_ok boolean := true;
  v_blocker text := null;
  v_seq int := 0;
  v_mod_no int := 0;
  v_les_no int;
  m record; l record; q record;
  v_prog public.lesson_progress;
  v_passed boolean; v_open boolean; v_submitted boolean;
  v_no_access_reason text;
begin
  select * into v_course from public.courses where id = p_course;
  if not found then return; end if;
  v_ent := public.active_entitlement(p_uid, p_course);
  v_access := v_ent.id is not null;
  v_started := v_access and v_ent.starts_at <= now();
  v_no_access_reason := case
    when v_access and not v_started then 'Kurs ' || public.fmt_date(v_ent.starts_at, v_course.timezone) || ' da ochiladi'
    when exists (select 1 from public.entitlements e where e.user_id = p_uid and e.course_id = p_course and e.status = 'active')
      then 'Kirish muddati tugagan'
    else 'Kursga yozilgandan keyin ochiladi' end;

  for m in select * from public.modules mm where mm.course_id = p_course and mm.published order by mm.position, mm.created_at loop
    v_mod_no := v_mod_no + 1;
    v_les_no := 0;
    for l in select * from public.lessons ll where ll.module_id = m.id and ll.published order by ll.position, ll.created_at loop
      v_seq := v_seq + 1; v_les_no := v_les_no + 1;
      select * into v_prog from public.lesson_progress lp where lp.user_id = p_uid and lp.lesson_id = l.id;
      seq := v_seq; item_type := 'lesson'; item_id := l.id; module_id := m.id; module_title := m.title;
      module_no := v_mod_no; item_no := v_les_no; title := l.title; duration_sec := l.duration_sec;
      required := true; is_free_preview := l.is_free_preview;
      position_sec := coalesce(v_prog.position_sec, 0);
      watched_sec := coalesce(public.multirange_len(v_prog.watched), 0);
      if not v_started then
        status := case when l.is_free_preview then 'preview' else 'locked' end;
        lock_reason := case when l.is_free_preview then null else v_no_access_reason end;
      elsif v_prog.completed_at is not null then
        status := 'completed'; lock_reason := null;
      elsif v_ok then
        status := case when v_prog.user_id is not null and v_prog.heartbeats > 0 then 'in_progress' else 'available' end;
        lock_reason := null;
      else
        status := 'locked'; lock_reason := v_blocker;
      end if;
      if v_started and v_prog.completed_at is null and v_ok then
        v_ok := false;
        v_blocker := '«' || l.title || '» darsini tugatgach ochiladi';
      end if;
      return next;
    end loop;

    select * into q from public.quizzes z where z.module_id = m.id and z.published
      and exists (select 1 from public.questions x where x.quiz_id = z.id and x.active);
    if found then
      v_seq := v_seq + 1;
      select bool_or(a.passed) filter (where a.status = 'submitted'),
             bool_or(a.status = 'in_progress'),
             bool_or(a.status = 'submitted')
        into v_passed, v_open, v_submitted
        from public.quiz_attempts a where a.user_id = p_uid and a.quiz_id = q.id;
      seq := v_seq; item_type := 'quiz'; item_id := q.id; module_id := m.id; module_title := m.title;
      module_no := v_mod_no; item_no := null; title := q.title; duration_sec := null;
      required := q.required; is_free_preview := false; position_sec := 0; watched_sec := 0;
      if not v_started then
        status := 'locked'; lock_reason := v_no_access_reason;
      elsif coalesce(v_passed, false) then
        status := 'passed'; lock_reason := null;
      elsif v_ok then
        status := case when coalesce(v_open, false) then 'in_progress'
                       when coalesce(v_submitted, false) then 'failed' else 'available' end;
        lock_reason := null;
      else
        status := 'locked'; lock_reason := v_blocker;
      end if;
      if v_started and q.required and not coalesce(v_passed, false) and v_ok then
        v_ok := false;
        v_blocker := '«' || m.title || '» testidan o''tgach ochiladi';
      end if;
      return next;
    end if;
  end loop;
end $$;

create or replace function public.lesson_open_for(p_lesson uuid, p_uid uuid)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare v_course uuid; v_status text;
begin
  select course_id into v_course from public.lessons where id = p_lesson;
  if v_course is null then return false; end if;
  select ci.status into v_status from public.course_items(v_course, p_uid) ci
   where ci.item_type = 'lesson' and ci.item_id = p_lesson;
  return v_status in ('available','in_progress','completed','preview');
end $$;

create or replace function public.can_access_lesson(p_lesson uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_admin() or public.lesson_open_for(p_lesson, auth.uid());
$$;

-- Storage yo'li: 'lessons/<lesson_id>/...'
create or replace function public.can_access_object(p_path text)
returns boolean language plpgsql stable security definer set search_path = public as $$
declare v_id uuid;
begin
  if public.is_admin() then return true; end if;
  if p_path !~ '^lessons/[0-9a-f-]{36}/' then return false; end if;
  v_id := substring(p_path from 9 for 36)::uuid;
  return public.lesson_open_for(v_id, auth.uid());
end $$;

-- ---------------------------------------------------------------------
-- 8. KIRISH HUQUQINI BERISH / UZAYTIRISH / BITIRUV
-- ---------------------------------------------------------------------
create or replace function public.grant_entitlement(p_uid uuid, p_course uuid, p_source text,
                                                    p_order uuid, p_days int, p_by uuid)
returns public.entitlements language plpgsql security definer set search_path = public as $$
declare v_course public.courses; v_start timestamptz; v_row public.entitlements;
begin
  select * into v_course from public.courses where id = p_course;
  v_start := case when v_course.start_mode = 'date' and v_course.start_at > now() then v_course.start_at else now() end;
  insert into public.entitlements (user_id, course_id, source, order_id, starts_at, expires_at, granted_by)
  values (p_uid, p_course, p_source, p_order, v_start,
          case when p_days is null then null else v_start + make_interval(days => p_days) end, p_by)
  on conflict (order_id) do nothing
  returning * into v_row;
  if v_row.id is null and p_order is not null then
    select * into v_row from public.entitlements where order_id = p_order;
  end if;
  return v_row;
end $$;

-- Uzaytirish: faol muddat — tugash sanasidan, tugagan muddat — bugundan
create or replace function public.extend_access(p_uid uuid, p_course uuid, p_days int)
returns public.entitlements language plpgsql security definer set search_path = public as $$
declare v_row public.entitlements;
begin
  select * into v_row from public.entitlements
   where user_id = p_uid and course_id = p_course and status = 'active'
   order by (expires_at is null) desc, expires_at desc limit 1
   for update;
  if v_row.id is null then
    return public.grant_entitlement(p_uid, p_course, 'admin', null, p_days, auth.uid());
  end if;
  if v_row.expires_at is null then return v_row; end if;  -- doimiy
  update public.entitlements
     set expires_at = greatest(expires_at, now()) + make_interval(days => p_days)
   where id = v_row.id returning * into v_row;
  return v_row;
end $$;

create or replace function public.check_graduation(p_uid uuid, p_course uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_course public.courses; v_grad public.graduations; v_name text; v_code text; v_new boolean := false;
begin
  select * into v_course from public.courses where id = p_course;
  if not v_course.content_complete then return; end if;
  if not exists (select 1 from public.course_items(p_course, p_uid)) then return; end if;
  if exists (select 1 from public.course_items(p_course, p_uid) ci
             where ci.required and ci.status not in ('completed','passed')) then return; end if;

  insert into public.graduations (user_id, course_id) values (p_uid, p_course)
  on conflict (user_id, course_id) do nothing returning * into v_grad;
  if v_grad.id is not null then v_new := true;
  else select * into v_grad from public.graduations where user_id = p_uid and course_id = p_course; end if;

  if v_course.certificate_enabled then
    select coalesce(nullif(full_name, ''), email) into v_name from public.profiles where id = p_uid;
    loop
      v_code := 'AH-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4)) || '-'
                      || upper(substr(md5(random()::text || p_uid::text), 1, 4));
      exit when not exists (select 1 from public.certificates where code = v_code);
    end loop;
    insert into public.certificates (graduation_id, user_id, course_id, code, full_name, course_title, completed_at)
    values (v_grad.id, p_uid, p_course, v_code, v_name, v_course.title, v_grad.completed_at)
    on conflict (graduation_id) do nothing;
  end if;

  if v_new then
    perform public.enqueue_email(p_uid, 'graduated', 'graduated:' || v_grad.id,
      'Tabriklaymiz! «' || v_course.title || '» kursini tugatdingiz',
      'Siz kursning barcha darslari va testlarini muvaffaqiyatli yakunladingiz.' ||
      case when v_course.certificate_enabled then ' Sertifikatingiz tayyor.' else '' end,
      (public.settings()).site_url || '/kabinet/?kurs=' || v_course.slug);
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 9. TO'LOV HODISALARINI QAYTA ISHLASH (idempotent, yagona yo'l)
-- Real provayder webhook'i ham, test provayderi ham, solishtirish vazifasi ham shu funksiyani chaqiradi.
-- ---------------------------------------------------------------------
create or replace function public.process_payment_event(
  p_provider text, p_event_key text, p_order uuid, p_type text,
  p_amount bigint, p_currency text, p_txn text, p_payload jsonb default null)
returns text language plpgsql security definer set search_path = public as $$
declare v_event_id uuid; v_order public.orders; v_course public.courses; v_result text; v_ent public.entitlements;
begin
  insert into public.payment_events (provider, event_key, order_id, type, amount_minor, currency, provider_txn_id, payload)
  values (p_provider, p_event_key, p_order, p_type, p_amount, p_currency, p_txn, p_payload)
  on conflict (event_key) do nothing returning id into v_event_id;
  if v_event_id is null then return 'duplicate'; end if;

  select * into v_order from public.orders where id = p_order for update;
  if v_order.id is null then
    update public.payment_events set result = 'unknown_order' where id = v_event_id;
    return 'unknown_order';
  end if;
  select * into v_course from public.courses where id = v_order.course_id;

  if p_provider <> v_order.provider then
    v_result := 'provider_mismatch';
  elsif p_type in ('paid','refund') and (p_amount is null or p_currency is distinct from v_order.currency
        or (p_type = 'paid' and p_amount <> v_order.amount_minor)) then
    v_result := 'amount_mismatch';
    update public.orders set attention = 'To''lov summasi yoki valyutasi buyurtmaga mos emas ('
           || coalesce(p_amount::text, '?') || ' ' || coalesce(p_currency, '?') || ')',
           attention_at = now(), attention_resolved = false, updated_at = now()
     where id = v_order.id;

  elsif p_type = 'paid' then
    if v_order.status = 'paid' then
      v_result := 'already_paid';
    elsif v_order.status in ('pending','failed','canceled') then
      update public.orders set status = 'paid', paid_at = now(), provider_txn_id = coalesce(p_txn, provider_txn_id),
             updated_at = now() where id = v_order.id;
      if v_order.kind = 'purchase' then
        v_ent := public.grant_entitlement(v_order.user_id, v_order.course_id, 'purchase', v_order.id, v_order.access_days, null);
      else
        v_ent := public.extend_access(v_order.user_id, v_order.course_id, v_order.access_days);
        insert into public.audit_log (action, user_id, course_id, details)
        values ('renewal_paid', v_order.user_id, v_order.course_id, jsonb_build_object('order', v_order.number, 'days', v_order.access_days));
      end if;
      perform public.enqueue_email(v_order.user_id, 'order_paid', 'order_paid:' || v_order.id,
        case when v_order.kind = 'renewal' then 'Kirish muddati uzaytirildi — «' || v_course.title || '»'
             when v_ent.starts_at > now() then 'To''lov qabul qilindi — kurs ' || public.fmt_date(v_ent.starts_at, v_course.timezone) || ' da boshlanadi'
             else 'To''lov qabul qilindi — «' || v_course.title || '» kursi ochildi' end,
        'Buyurtma ' || public.order_code(v_order.number) || ': ' || public.fmt_money(v_order.amount_minor, v_order.currency) || '.' ||
        case when v_ent.starts_at > now() then ' Kurs boshlangan kuni sizga birinchi dars havolasini yuboramiz.'
             else ' Birinchi darsni hoziroq boshlashingiz mumkin.' end,
        (public.settings()).site_url || '/kabinet/?kurs=' || v_course.slug);
      v_result := 'paid';
    else
      v_result := 'ignored_status_' || v_order.status;
      update public.orders set attention = 'Yopilgan buyurtma uchun to''lov xabari keldi (' || v_order.status || ')',
             attention_at = now(), attention_resolved = false where id = v_order.id;
    end if;

  elsif p_type in ('failed','canceled') then
    if v_order.status = 'pending' then
      update public.orders set status = p_type, updated_at = now() where id = v_order.id;
      v_result := p_type;
    else
      v_result := 'ignored';
    end if;

  elsif p_type = 'refund' then
    if v_order.status not in ('paid','partially_refunded') then
      v_result := 'ignored';
    elsif p_amount + v_order.refunded_minor >= v_order.amount_minor then
      update public.orders set status = 'refunded', refunded_minor = v_order.amount_minor, updated_at = now() where id = v_order.id;
      if v_order.kind = 'purchase' and v_course.refund_policy = 'revoke' then
        update public.entitlements set status = 'revoked', revoked_at = now(), revoke_reason = 'refund'
         where order_id = v_order.id and status = 'active';
      elsif v_order.kind = 'renewal' then
        update public.orders set attention = 'Uzaytirish uchun to''liq refund — muddatni qo''lda tekshiring',
               attention_at = now(), attention_resolved = false where id = v_order.id;
      end if;
      v_result := 'refunded';
    else
      update public.orders set status = 'partially_refunded', refunded_minor = refunded_minor + p_amount,
             attention = 'Qisman refund: ' || public.fmt_money(p_amount, v_order.currency) || ' — kirish huquqini qo''lda hal qiling',
             attention_at = now(), attention_resolved = false, updated_at = now() where id = v_order.id;
      v_result := 'partial_refund';
    end if;

  elsif p_type = 'dispute' then
    update public.orders set status = 'disputed', attention = 'Nizoli to''lov (chargeback) — provayderda tekshiring',
           attention_at = now(), attention_resolved = false, updated_at = now() where id = v_order.id;
    v_result := 'disputed';
  end if;

  update public.payment_events set result = v_result where id = v_event_id;
  return v_result;
end $$;

-- ---------------------------------------------------------------------
-- 10. O'QUVCHI RPC'LARI
-- ---------------------------------------------------------------------

-- Kurs sahifasi (ommaviy) + foydalanuvchi holati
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
           'id', m.id, 'title', m.title,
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

-- Bepul kursga yozilish
create or replace function public.enroll_free(p_course uuid)
returns json language plpgsql security definer set search_path = public as $$
declare v_c public.courses; v_uid uuid := auth.uid(); v_ent public.entitlements;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  select * into v_c from public.courses where id = p_course;
  if v_c.id is null or v_c.sale_status <> 'on_sale' then raise exception 'course_closed'; end if;
  if v_c.price_minor <> 0 then raise exception 'not_free'; end if;
  perform pg_advisory_xact_lock(hashtext('enroll:' || v_uid || p_course));
  v_ent := public.active_entitlement(v_uid, p_course);
  if v_ent.id is null then
    v_ent := public.grant_entitlement(v_uid, p_course, 'free', null, v_c.access_days, null);
    perform public.enqueue_email(v_uid, 'enrolled_free', 'enrolled_free:' || v_ent.id,
      '«' || v_c.title || '» kursi ochildi', 'Kursga muvaffaqiyatli yozildingiz. Birinchi darsni boshlang.',
      (public.settings()).site_url || '/kabinet/?kurs=' || v_c.slug);
  end if;
  return json_build_object('ok', true, 'starts_at', v_ent.starts_at);
end $$;

-- Buyurtma yaratish (narx bazadan olinadi, ikki marta bosish yangi buyurtma yaratmaydi)
create or replace function public.create_order(p_course uuid, p_kind text default 'purchase')
returns json language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_c public.courses; v_s public.app_settings; v_provider text;
  v_amount bigint; v_days int; v_order public.orders; v_had boolean;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if p_kind not in ('purchase','renewal') then raise exception 'bad_kind'; end if;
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
  else
    v_had := exists (select 1 from public.entitlements e where e.user_id = v_uid and e.course_id = p_course and e.status = 'active');
    if not v_had or not v_c.renewal_enabled then raise exception 'renewal_unavailable'; end if;
    v_amount := v_c.renewal_price_minor; v_days := v_c.renewal_days;
  end if;

  -- yaqinda yaratilgan kutilayotgan buyurtma bo'lsa — o'shani qaytaramiz
  select * into v_order from public.orders
   where user_id = v_uid and course_id = p_course and kind = p_kind and status = 'pending'
     and amount_minor = v_amount and currency = v_c.currency and provider = v_provider
     and created_at > now() - interval '30 minutes'
   order by created_at desc limit 1;
  if v_order.id is null then
    insert into public.orders (user_id, course_id, kind, amount_minor, currency, access_days, provider)
    values (v_uid, p_course, p_kind, v_amount, v_c.currency, v_days, v_provider)
    returning * into v_order;
  end if;
  return json_build_object('id', v_order.id, 'number', public.order_code(v_order.number), 'provider', v_order.provider,
                           'amount_text', public.fmt_money(v_order.amount_minor, v_order.currency), 'status', v_order.status);
end $$;

create or replace function public.order_status(p_order uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare v_o public.orders; v_c public.courses; v_test public.test_provider_txns;
begin
  select * into v_o from public.orders where id = p_order and (user_id = auth.uid() or public.is_admin());
  if v_o.id is null then return null; end if;
  select * into v_c from public.courses where id = v_o.course_id;
  select * into v_test from public.test_provider_txns where order_id = v_o.id order by created_at desc limit 1;
  return json_build_object('id', v_o.id, 'number', public.order_code(v_o.number), 'status', v_o.status, 'kind', v_o.kind,
    'amount_text', public.fmt_money(v_o.amount_minor, v_o.currency), 'provider', v_o.provider,
    'course_title', v_c.title, 'course_slug', v_c.slug, 'created_at', v_o.created_at, 'paid_at', v_o.paid_at,
    'receipt_url', v_o.receipt_url,
    'provider_reported', v_test.status,   -- test provayderi: to'lov sahifasida nima bo'lgani
    'has_access', (public.active_entitlement(v_o.user_id, v_o.course_id)).id is not null);
end $$;

-- TEST PROVAYDERI: to'lov sahifasidagi natijani "provayder tomonida" yozadi va
-- (agar tanlangan bo'lsa) server xabarini yuboradi — real webhook bilan bir xil yo'l.
create or replace function public.test_provider_pay(p_order uuid, p_outcome text)
returns json language plpgsql security definer set search_path = public as $$
declare v_o public.orders; v_txn text; v_status text; v_res text := 'no_notification';
begin
  if (public.settings()).payments_mode <> 'test' then raise exception 'test_payments_disabled'; end if;
  select * into v_o from public.orders where id = p_order and user_id = auth.uid() for update;
  if v_o.id is null then raise exception 'order_not_found'; end if;
  if v_o.provider <> 'test' then raise exception 'not_test_order'; end if;
  if v_o.status <> 'pending' then return json_build_object('result', 'order_' || v_o.status); end if;
  if p_outcome not in ('success','success_no_notify','success_duplicate','fail','cancel') then raise exception 'bad_outcome'; end if;
  if exists (select 1 from public.test_provider_txns t where t.order_id = v_o.id and t.status = 'paid') then
    return json_build_object('result', 'already_paid_at_provider');
  end if;

  v_txn := 'TEST-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  v_status := case when p_outcome like 'success%' then 'paid' when p_outcome = 'fail' then 'failed' else 'canceled' end;
  insert into public.test_provider_txns (order_id, txn_id, status, amount_minor, currency, notified)
  values (v_o.id, v_txn, v_status, v_o.amount_minor, v_o.currency, p_outcome <> 'success_no_notify');

  if p_outcome <> 'success_no_notify' then
    v_res := public.process_payment_event('test', 'test:' || v_txn, v_o.id, v_status, v_o.amount_minor, v_o.currency, v_txn,
                                          jsonb_build_object('simulated', true));
    if p_outcome = 'success_duplicate' then
      perform public.process_payment_event('test', 'test:' || v_txn, v_o.id, v_status, v_o.amount_minor, v_o.currency, v_txn, null);
      perform public.process_payment_event('test', 'test:' || v_txn || ':retry', v_o.id, v_status, v_o.amount_minor, v_o.currency, v_txn, null);
    end if;
  end if;
  return json_build_object('result', v_res, 'txn', v_txn);
end $$;

-- Dars ma'lumoti (faqat ochiq bo'lsa)
create or replace function public.get_lesson(p_lesson uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare v_l public.lessons; v_item record; v_prog public.lesson_progress; v_next record; v_uid uuid := auth.uid();
        v_admin boolean := public.is_admin(); v_ent public.entitlements;
begin
  select * into v_l from public.lessons where id = p_lesson;
  if v_l.id is null then raise exception 'not_found'; end if;
  select * into v_item from public.course_items(v_l.course_id, v_uid) ci where ci.item_type = 'lesson' and ci.item_id = p_lesson;
  if not v_admin and (v_item.status is null or v_item.status = 'locked') then
    raise exception 'locked: %', coalesce(v_item.lock_reason, 'Dars yopiq');
  end if;
  select * into v_prog from public.lesson_progress where user_id = v_uid and lesson_id = p_lesson;
  select * into v_next from public.course_items(v_l.course_id, v_uid) ci where ci.seq > coalesce(v_item.seq, 0) order by ci.seq limit 1;
  v_ent := public.active_entitlement(v_uid, v_l.course_id);
  return json_build_object(
    'id', v_l.id, 'course_id', v_l.course_id, 'title', v_l.title, 'body', v_l.body, 'duration_sec', v_l.duration_sec,
    'video_provider', v_l.video_provider, 'video_ref', v_l.video_ref, 'subtitle_ref', v_l.subtitle_ref,
    'attachments', v_l.attachments, 'module_title', v_item.module_title, 'module_no', v_item.module_no, 'item_no', v_item.item_no,
    'status', v_item.status, 'position_sec', coalesce(v_prog.position_sec, 0),
    'watched', coalesce((select json_agg(json_build_array(lower(r), upper(r))) from unnest(v_prog.watched) r), '[]'::json),
    'completed', v_prog.completed_at is not null,
    'tracking', v_ent.id is not null and v_ent.starts_at <= now(),  -- progress yoziladimi (admin ko'rishi/bepul dars — yo'q)
    'preview', v_admin and v_ent.id is null,
    'threshold', (public.settings()).completion_threshold,
    'next', case when v_next.item_id is not null then json_build_object('type', v_next.item_type, 'id', v_next.item_id,
            'title', v_next.title, 'status', v_next.status, 'lock_reason', v_next.lock_reason) end);
end $$;

-- Progress signali. Server noyob ko'rilgan vaqtni o'zi hisoblaydi va tezlikni cheklaydi.
-- p_ranges: [[from,to],...] soniyalarda (oxirgi signaldan beri ko'rilgan oraliqlar)
create or replace function public.report_progress(p_lesson uuid, p_ranges jsonb, p_position int, p_rate numeric default 1)
returns json language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid(); v_l public.lessons; v_ent public.entitlements; v_prog public.lesson_progress;
  v_in int4multirange := '{}'; v_new int4multirange; v_acc int4multirange := '{}'; r jsonb; v_from int; v_to int;
  v_elapsed numeric; v_budget int; rr int4range; v_take int; v_unique int; v_threshold int; v_dur int;
  v_done boolean; v_just boolean := false; v_rate numeric;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  select * into v_l from public.lessons where id = p_lesson;
  if v_l.id is null or v_l.duration_sec is null then raise exception 'not_found'; end if;
  v_dur := v_l.duration_sec;
  v_ent := public.active_entitlement(v_uid, v_l.course_id);
  if v_ent.id is null or v_ent.starts_at > now() then
    return json_build_object('saved', false, 'reason', 'no_access');
  end if;
  if not public.lesson_open_for(p_lesson, v_uid) then raise exception 'locked'; end if;

  insert into public.lesson_progress (user_id, lesson_id, course_id) values (v_uid, p_lesson, v_l.course_id)
  on conflict do nothing;
  select * into v_prog from public.lesson_progress where user_id = v_uid and lesson_id = p_lesson for update;

  if jsonb_typeof(p_ranges) = 'array' then
    for r in select * from jsonb_array_elements(p_ranges) limit 200 loop
      v_from := greatest(0, least(v_dur, floor((r->>0)::numeric)::int));
      v_to   := greatest(0, least(v_dur, ceil((r->>1)::numeric)::int));
      if v_to > v_from then v_in := v_in + int4multirange(int4range(v_from, v_to)); end if;
    end loop;
  end if;

  -- Byudjet: oxirgi signaldan beri o'tgan real vaqt × tezlik (barcha tablar uchun umumiy)
  v_rate := greatest(1, least(coalesce(p_rate, 1), 2));
  v_elapsed := extract(epoch from (now() - coalesce(v_prog.last_heartbeat_at, now() - interval '20 seconds')));
  v_budget := ceil(least(greatest(v_elapsed, 0), 120) * v_rate * 1.15)::int + 3;

  v_new := v_in - v_prog.watched;
  for rr in select * from unnest(v_new) loop
    exit when v_budget <= 0;
    v_take := least(upper(rr) - lower(rr), v_budget);
    v_acc := v_acc + int4multirange(int4range(lower(rr), lower(rr) + v_take));
    v_budget := v_budget - v_take;
  end loop;

  v_threshold := (public.settings()).completion_threshold;
  update public.lesson_progress
     set watched = watched + v_acc,
         position_sec = greatest(0, least(coalesce(p_position, position_sec), v_dur)),
         last_heartbeat_at = now(), heartbeats = heartbeats + 1, updated_at = now()
   where user_id = v_uid and lesson_id = p_lesson
   returning * into v_prog;

  v_unique := public.multirange_len(v_prog.watched);
  v_done := v_prog.completed_at is not null;
  if not v_done and v_unique * 100 >= v_dur * v_threshold
     and v_prog.watched @> greatest(v_dur - 2, 0) then      -- oxiriga yetilgan
    update public.lesson_progress set completed_at = now(), completed_by = 'watch'
     where user_id = v_uid and lesson_id = p_lesson;
    v_done := true; v_just := true;
    perform public.check_graduation(v_uid, v_l.course_id);
  end if;

  return json_build_object('saved', true, 'unique_sec', v_unique, 'percent', least(100, floor(v_unique * 100.0 / v_dur)),
                           'completed', v_done, 'just_completed', v_just,
                           'accepted_sec', public.multirange_len(v_acc), 'position_sec', v_prog.position_sec);
end $$;

-- TESTLAR
create or replace function public.quiz_public(p_attempt public.quiz_attempts, p_reveal boolean)
returns json language sql stable as $$
  select json_build_object(
    'attempt_id', p_attempt.id, 'status', p_attempt.status, 'answers', p_attempt.answers,
    'pass_percent', p_attempt.pass_percent, 'required', p_attempt.required,
    'score', p_attempt.score, 'total', p_attempt.total, 'percent', p_attempt.percent, 'passed', p_attempt.passed,
    'questions', (select json_agg(
        case when p_reveal then json_build_object('id', q->>'id', 'text', q->>'text', 'options', q->'options',
                                                   'correct', q->>'correct', 'explanation', q->>'explanation')
             else json_build_object('id', q->>'id', 'text', q->>'text', 'options', q->'options') end
        order by (q->>'n')::int)
      from jsonb_array_elements(p_attempt.questions) q));
$$;

create or replace function public.start_quiz(p_quiz uuid)
returns json language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_z public.quizzes; v_item record; v_a public.quiz_attempts; v_qs jsonb;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  select * into v_z from public.quizzes where id = p_quiz;
  if v_z.id is null then raise exception 'not_found'; end if;
  select * into v_item from public.course_items(v_z.course_id, v_uid) ci where ci.item_type = 'quiz' and ci.item_id = p_quiz;
  if v_item.status is null or v_item.status = 'locked' then
    raise exception 'locked: %', coalesce(v_item.lock_reason, 'Test yopiq');
  end if;
  select * into v_a from public.quiz_attempts where user_id = v_uid and quiz_id = p_quiz and status = 'in_progress';
  if v_a.id is null then
    select jsonb_agg(jsonb_build_object('n', rn, 'id', id, 'text', text, 'options', options,
                                        'correct', correct_option, 'explanation', explanation))
      into v_qs
      from (select q.*, row_number() over (order by q.position, q.created_at) rn
              from public.questions q where q.quiz_id = p_quiz and q.active) s;
    begin
      insert into public.quiz_attempts (user_id, quiz_id, course_id, quiz_version, questions, pass_percent, required)
      values (v_uid, p_quiz, v_z.course_id, v_z.version, v_qs, v_z.pass_percent, v_z.required)
      returning * into v_a;
    exception when unique_violation then
      select * into v_a from public.quiz_attempts where user_id = v_uid and quiz_id = p_quiz and status = 'in_progress';
    end;
  end if;
  return json_build_object('quiz', json_build_object('id', v_z.id, 'title', v_z.title, 'module_title', v_item.module_title),
                           'attempt', public.quiz_public(v_a, false),
                           'history', (select coalesce(json_agg(json_build_object('percent', percent, 'passed', passed, 'at', submitted_at)
                                        order by submitted_at desc), '[]'::json)
                                        from public.quiz_attempts where user_id = v_uid and quiz_id = p_quiz and status = 'submitted'));
end $$;

create or replace function public.save_quiz_answer(p_attempt uuid, p_question text, p_option text)
returns json language plpgsql security definer set search_path = public as $$
declare v_a public.quiz_attempts;
begin
  select * into v_a from public.quiz_attempts where id = p_attempt and user_id = auth.uid() for update;
  if v_a.id is null then raise exception 'not_found'; end if;
  if v_a.status <> 'in_progress' then raise exception 'already_submitted'; end if;
  if not exists (select 1 from jsonb_array_elements(v_a.questions) q
                 where q->>'id' = p_question
                   and exists (select 1 from jsonb_array_elements(q->'options') o where o->>'id' = p_option)) then
    raise exception 'bad_answer';
  end if;
  update public.quiz_attempts set answers = answers || jsonb_build_object(p_question, p_option) where id = v_a.id;
  return json_build_object('saved', true);
end $$;

create or replace function public.submit_quiz(p_attempt uuid)
returns json language plpgsql security definer set search_path = public as $$
declare v_a public.quiz_attempts; v_score int; v_total int; v_pct int; v_next record;
begin
  select * into v_a from public.quiz_attempts where id = p_attempt and user_id = auth.uid() for update;
  if v_a.id is null then raise exception 'not_found'; end if;
  if v_a.status = 'in_progress' then
    select count(*) filter (where v_a.answers->>(q->>'id') = q->>'correct'), count(*)
      into v_score, v_total from jsonb_array_elements(v_a.questions) q;
    v_pct := case when v_total = 0 then 0 else floor(v_score * 100.0 / v_total) end;
    update public.quiz_attempts set status = 'submitted', submitted_at = now(), score = v_score, total = v_total,
           percent = v_pct, passed = v_pct >= pass_percent
     where id = v_a.id returning * into v_a;
    perform public.check_graduation(v_a.user_id, v_a.course_id);
  end if;
  select * into v_next from public.course_items(v_a.course_id, v_a.user_id) ci
   where ci.status in ('available','in_progress','failed') order by ci.seq limit 1;
  return json_build_object('attempt', public.quiz_public(v_a, true),
    'next', case when v_next.item_id is not null then json_build_object('type', v_next.item_type, 'id', v_next.item_id, 'title', v_next.title) end,
    'graduated', exists (select 1 from public.graduations g where g.user_id = v_a.user_id and g.course_id = v_a.course_id));
end $$;

-- KABINET: kurslar va bitta asosiy amal (server holatiga qarab)
create or replace function public.course_progress(p_course uuid, p_uid uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare
  v_c public.courses; v_ent public.entitlements; v_items json; v_next record; v_total int; v_done int;
  v_label text; v_action text; v_any_started boolean; v_cert public.certificates; v_grad public.graduations; v_had boolean;
begin
  select * into v_c from public.courses where id = p_course;
  v_ent := public.active_entitlement(p_uid, p_course);
  select * into v_grad from public.graduations where user_id = p_uid and course_id = p_course;
  select * into v_cert from public.certificates where user_id = p_uid and course_id = p_course;
  select json_agg(row_to_json(ci) order by ci.seq) into v_items from public.course_items(p_course, p_uid) ci;
  select count(*) filter (where required), count(*) filter (where required and status in ('completed','passed'))
    into v_total, v_done from public.course_items(p_course, p_uid);
  select exists (select 1 from public.lesson_progress lp where lp.user_id = p_uid and lp.course_id = p_course and lp.heartbeats > 0)
    into v_any_started;
  select * into v_next from public.course_items(p_course, p_uid) ci
   where ci.status in ('available','in_progress','failed') order by ci.seq limit 1;

  if v_ent.id is null then
    v_had := exists (select 1 from public.entitlements e where e.user_id = p_uid and e.course_id = p_course and e.status = 'active');
    if v_grad.id is not null then
      v_action := case when v_cert.id is not null then 'certificate' else 'result' end;
      v_label := case when v_cert.id is not null then 'Sertifikatni ko''rish' else 'Natijani ko''rish' end;
    elsif v_had and v_c.renewal_enabled then v_action := 'renew'; v_label := 'Kirishni uzaytirish';
    else v_action := 'expired'; v_label := 'Kirish muddati tugagan'; end if;
  elsif v_ent.starts_at > now() then
    v_action := 'wait'; v_label := 'Kurs ' || public.fmt_date(v_ent.starts_at, v_c.timezone) || ' da boshlanadi';
  elsif v_grad.id is not null and v_next.item_id is null then
    v_action := case when v_cert.id is not null then 'certificate' else 'result' end;
    v_label := case when v_cert.id is not null then 'Sertifikatni ko''rish' else 'Natijani ko''rish' end;
  elsif v_next.item_id is null then
    v_action := 'wait_content'; v_label := 'Yangi darslar tez orada qo''shiladi';
  elsif v_next.item_type = 'quiz' then
    v_action := 'quiz';
    v_label := case when v_next.status = 'in_progress' then 'Testni davom ettirish' else 'Testni topshirish' end;
  else
    v_action := 'lesson';
    v_label := case when not v_any_started then 'Birinchi darsni boshlash'
                    when v_next.status = 'in_progress' then 'Darsni davom ettirish'
                    else 'Keyingi darsni boshlash' end;
  end if;

  return json_build_object(
    'course', json_build_object('id', v_c.id, 'slug', v_c.slug, 'title', v_c.title, 'cover_url', v_c.cover_url,
              'timezone', v_c.timezone, 'content_complete', v_c.content_complete, 'certificate_enabled', v_c.certificate_enabled,
              'renewal_enabled', v_c.renewal_enabled,
              'renewal_text', case when v_c.renewal_enabled then public.fmt_money(v_c.renewal_price_minor, v_c.currency) || ' / ' || v_c.renewal_days || ' kun' end),
    'access', json_build_object('active', v_ent.id is not null, 'starts_at', v_ent.starts_at, 'expires_at', v_ent.expires_at,
              'starts_text', public.fmt_date(v_ent.starts_at, v_c.timezone), 'expires_text', public.fmt_date(v_ent.expires_at, v_c.timezone),
              'days_left', case when v_ent.expires_at is not null then ceil(extract(epoch from v_ent.expires_at - now()) / 86400) end),
    'total', coalesce(v_total, 0), 'done', coalesce(v_done, 0),
    'percent', case when coalesce(v_total, 0) = 0 then 0 else floor(v_done * 100.0 / v_total) end,
    'action', v_action, 'action_label', v_label,
    'next', case when v_next.item_id is not null then row_to_json(v_next) end,
    'items', coalesce(v_items, '[]'::json),
    'graduated_at', v_grad.completed_at,
    'certificate', case when v_cert.id is not null then json_build_object('code', v_cert.code, 'full_name', v_cert.full_name,
                   'course_title', v_cert.course_title, 'completed_at', v_cert.completed_at,
                   'completed_text', public.fmt_date(v_cert.completed_at, v_c.timezone)) end);
end $$;

create or replace function public.my_dashboard()
returns json language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  return json_build_object(
    'courses', (select coalesce(json_agg(public.course_progress(x.course_id, v_uid) order by x.last_at desc nulls last), '[]'::json)
                from (select e.course_id,
                             greatest(max(e.created_at), (select max(lp.updated_at) from public.lesson_progress lp
                                                           where lp.user_id = v_uid and lp.course_id = e.course_id)) last_at
                        from public.entitlements e
                        join public.courses c on c.id = e.course_id
                       where e.user_id = v_uid and e.status = 'active'
                       group by e.course_id) x),
    'support_url', (public.settings()).support_url);
end $$;

-- Bitta kurs: dastur + holat (dars sahifasi uchun). Kirish huquqisiz ham ishlaydi (bepul dars / admin ko'rishi).
create or replace function public.my_course(p_slug text)
returns json language plpgsql stable security definer set search_path = public as $$
declare v_c public.courses;
begin
  if auth.uid() is null then raise exception 'auth_required'; end if;
  select * into v_c from public.courses where slug = p_slug;
  if v_c.id is null or (v_c.sale_status = 'draft' and not public.is_admin()) then return null; end if;
  return public.course_progress(v_c.id, auth.uid());
end $$;

create or replace function public.my_orders()
returns json language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(json_build_object('id', o.id, 'number', public.order_code(o.number), 'course_title', c.title,
           'kind', o.kind, 'amount_text', public.fmt_money(o.amount_minor, o.currency), 'status', o.status,
           'created_at', o.created_at, 'paid_at', o.paid_at, 'receipt_url', o.receipt_url) order by o.created_at desc), '[]'::json)
    from public.orders o join public.courses c on c.id = o.course_id where o.user_id = auth.uid();
$$;

create or replace function public.verify_certificate(p_code text)
returns json language sql stable security definer set search_path = public as $$
  select json_build_object('code', c.code, 'full_name', c.full_name, 'course_title', c.course_title,
                           'completed_text', public.fmt_date(c.completed_at, co.timezone))
    from public.certificates c join public.courses co on co.id = c.course_id
   where c.code = upper(trim(p_code));
$$;

-- Ro'yxatdan o'tganda import qilingan kurslarni berish
create or replace function public.claim_pending_grants()
returns trigger language plpgsql security definer set search_path = public as $$
declare g record;
begin
  for g in select * from public.pending_grants where lower(email) = lower(new.email) and claimed_at is null loop
    perform public.grant_entitlement(new.id, g.course_id, g.source, null, g.access_days, g.created_by);
    update public.pending_grants set claimed_at = now() where id = g.id;
    insert into public.audit_log (actor_id, action, user_id, course_id, reason, details)
    values (g.created_by, 'import_claimed', new.id, g.course_id, g.reason, jsonb_build_object('email', g.email));
  end loop;
  return new;
end $$;
drop trigger if exists profiles_claim_grants on public.profiles;
create trigger profiles_claim_grants after insert on public.profiles
  for each row execute function public.claim_pending_grants();

-- ---------------------------------------------------------------------
-- 11. FON VAZIFALARI (pg_cron har daqiqada jobs_tick() ni chaqiradi)
-- ---------------------------------------------------------------------
create or replace function public.job_mark(p_name text, p_ok boolean, p_err text default null)
returns void language sql security definer set search_path = public as $$
  insert into public.job_runs (name, runs, last_started_at, last_success_at, last_error, last_error_at)
  values (p_name, 1, now(), case when p_ok then now() end, p_err, case when not p_ok then now() end)
  on conflict (name) do update set runs = job_runs.runs + 1, last_started_at = now(),
    last_success_at = case when p_ok then now() else job_runs.last_success_at end,
    last_error = case when p_ok then job_runs.last_error else p_err end,
    last_error_at = case when p_ok then job_runs.last_error_at else now() end;
$$;

-- Kutilayotgan test buyurtmalarini "provayder" bilan solishtirish (xabar kelmagan bo'lsa tiklaydi)
create or replace function public.reconcile_test_payments()
returns int language plpgsql security definer set search_path = public as $$
declare t record; n int := 0;
begin
  for t in select tx.*, o.status ostatus from public.test_provider_txns tx join public.orders o on o.id = tx.order_id
            where o.provider = 'test' and o.status = 'pending' and tx.created_at < now() - interval '30 seconds' loop
    perform public.process_payment_event('test', 'test-reconcile:' || t.txn_id, t.order_id, t.status, t.amount_minor, t.currency, t.txn_id,
                                         jsonb_build_object('reconciled', true));
    n := n + 1;
  end loop;
  -- uzoq vaqt kutilayotgan, provayderda yozuvi yo'q buyurtmalar — tashlab ketilgan checkout
  update public.orders set status = 'canceled', updated_at = now()
   where provider = 'test' and status = 'pending' and created_at < now() - interval '24 hours'
     and not exists (select 1 from public.test_provider_txns tx where tx.order_id = orders.id);
  return n;
end $$;

create or replace function public.enqueue_reminders()
returns int language plpgsql security definer set search_path = public as $$
declare s public.app_settings; r record; n int := 0; v_url text;
begin
  s := public.settings();
  v_url := s.site_url;
  -- a) kurs bugun ochildi (guruhli kurs)
  for r in select e.*, c.title, c.slug from public.entitlements e join public.courses c on c.id = e.course_id
            where e.status = 'active' and e.starts_at <= now() and e.starts_at > now() - interval '2 days'
              and e.created_at < e.starts_at loop
    perform public.enqueue_email(r.user_id, 'course_started', 'course_started:' || r.id,
      '«' || r.title || '» kursi bugun ochildi', 'Birinchi dars sizni kutmoqda.', v_url || '/kabinet/?kurs=' || r.slug);
    n := n + 1;
  end loop;

  if not s.reminders_enabled then return n; end if;

  -- b) kirish muddati tugashidan oldin
  for r in select e.*, c.title, c.slug, c.renewal_enabled, c.timezone from public.entitlements e join public.courses c on c.id = e.course_id
            where e.status = 'active' and e.expires_at is not null
              and e.expires_at > now() and e.expires_at <= now() + make_interval(days => s.expiry_notice_days)
              and not exists (select 1 from public.graduations g where g.user_id = e.user_id and g.course_id = e.course_id) loop
    perform public.enqueue_email(r.user_id, 'expiry_notice', 'expiry_notice:' || r.id || ':' || to_char(r.expires_at, 'YYYYMMDD'),
      '«' || r.title || '» kursiga kirish ' || public.fmt_date(r.expires_at, r.timezone) || ' da tugaydi',
      case when r.renewal_enabled then 'Muddatni kabinetingizdan uzaytirishingiz mumkin. Progressingiz saqlanadi.'
           else 'Qolgan darslarni muddat tugashidan oldin yakunlang.' end,
      v_url || '/kabinet/?kurs=' || r.slug);
    n := n + 1;
  end loop;

  -- c) o'qishni boshlab, N kun qaytmagan (kursi tugamagan, kirish faol, eslatmadan voz kechmagan)
  for r in select lp.user_id, lp.course_id, max(lp.updated_at) last_at, c.title, c.slug
             from public.lesson_progress lp
             join public.courses c on c.id = lp.course_id
             join public.profiles p on p.id = lp.user_id and p.email_reminders and p.role <> 'admin'
            group by lp.user_id, lp.course_id, c.title, c.slug
           having max(lp.updated_at) < now() - make_interval(days => s.inactivity_days) loop
    continue when (public.active_entitlement(r.user_id, r.course_id)).id is null;
    continue when exists (select 1 from public.graduations g where g.user_id = r.user_id and g.course_id = r.course_id);
    -- har bir to'xtash uchun faqat bitta eslatma
    perform public.enqueue_email(r.user_id, 'inactivity', 'inactivity:' || r.user_id || ':' || r.course_id || ':' || to_char(r.last_at, 'YYYYMMDDHH24MI'),
      'Darsingiz sizni kutmoqda — «' || r.title || '»', 'Qolgan joyingizdan davom eting.', v_url || '/kabinet/?kurs=' || r.slug);
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function public.jobs_tick()
returns json language plpgsql security definer set search_path = public as $$
declare v_rec int := 0; v_rem int := 0;
begin
  begin
    v_rec := public.reconcile_test_payments();
    perform public.job_mark('reconcile_payments', true);
  exception when others then perform public.job_mark('reconcile_payments', false, sqlerrm); end;
  begin
    v_rem := public.enqueue_reminders();
    perform public.job_mark('reminders', true);
  exception when others then perform public.job_mark('reminders', false, sqlerrm); end;
  -- 1 soatdan beri navbatda qolib ketgan pullik buyurtmalar — e'tibor ro'yxatiga
  update public.orders set attention = 'Provayderdan javob kelmadi — to''lov holati noma''lum', attention_at = now()
   where status = 'pending' and provider <> 'test' and attention is null and created_at < now() - interval '1 hour';
  return json_build_object('reconciled', v_rec, 'reminders', v_rem);
end $$;

-- Email yuboruvchi worker (Edge Function) shu ikki funksiyadan foydalanadi
create or replace function public.claim_emails(p_limit int default 20)
returns setof public.email_outbox language plpgsql security definer set search_path = public as $$
begin
  return query
  update public.email_outbox o set attempts = o.attempts + 1, next_attempt_at = now() + interval '10 minutes'
   where o.id in (select id from public.email_outbox
                   where status in ('queued','failed') and next_attempt_at <= now() and attempts < 8
                   order by created_at limit p_limit for update skip locked)
  returning o.*;
end $$;

create or replace function public.finish_email(p_id uuid, p_ok boolean, p_error text default null, p_captured boolean default false)
returns void language sql security definer set search_path = public as $$
  update public.email_outbox
     set status = case when p_ok and p_captured then 'captured' when p_ok then 'sent' else 'failed' end,
         sent_at = case when p_ok then now() end,
         last_error = p_error,
         next_attempt_at = case when p_ok then next_attempt_at else now() + make_interval(mins => least(power(2, attempts)::int, 360)) end
   where id = p_id;
$$;

-- ---------------------------------------------------------------------
-- 12. ADMIN RPC'LARI
-- ---------------------------------------------------------------------
create or replace function public.require_admin()
returns void language plpgsql stable security definer set search_path = public as $$
begin if not public.is_admin() then raise exception 'forbidden'; end if; end $$;

-- E'lon qilishdan oldin tekshiruv
create or replace function public.admin_course_check(p_course uuid)
returns json language plpgsql stable security definer set search_path = public as $$
declare v_c public.courses; v_issues jsonb := '[]'; m record; l record; z record; v_n int;
begin
  perform public.require_admin();
  select * into v_c from public.courses where id = p_course;
  if v_c.price_minor > 0 and v_c.sale_status = 'on_sale' and (public.settings()).payments_mode = 'off' then
    v_issues := v_issues || jsonb_build_object('level', 'warn', 'where', 'Kurs', 'text', 'To''lov o''chirilgan — sotib olish tugmasi ko''rinmaydi');
  end if;
  if not exists (select 1 from public.modules where course_id = p_course and published) then
    v_issues := v_issues || jsonb_build_object('level', 'error', 'where', 'Kurs', 'text', 'E''lon qilingan mavzu yo''q');
  end if;
  for m in select * from public.modules where course_id = p_course order by position loop
    for l in select * from public.lessons where module_id = m.id order by position loop
      if l.published and (l.video_provider = 'none' or l.video_ref is null) then
        v_issues := v_issues || jsonb_build_object('level', 'error', 'where', m.title || ' → ' || l.title, 'text', 'Video yuklanmagan', 'lesson_id', l.id);
      end if;
      if l.published and l.duration_sec is null then
        v_issues := v_issues || jsonb_build_object('level', 'error', 'where', m.title || ' → ' || l.title, 'text', 'Davomiylik aniqlanmagan', 'lesson_id', l.id);
      end if;
    end loop;
    select * into z from public.quizzes where module_id = m.id;
    if z.id is not null and z.published then
      select count(*) into v_n from public.questions where quiz_id = z.id and active;
      if v_n = 0 then
        v_issues := v_issues || jsonb_build_object('level', case when z.required then 'error' else 'warn' end,
          'where', m.title || ' → ' || z.title, 'text', 'Testda savol yo''q — test o''quvchiga ko''rinmaydi', 'quiz_id', z.id);
      end if;
    end if;
    if m.published and not exists (select 1 from public.lessons where module_id = m.id and published) then
      v_issues := v_issues || jsonb_build_object('level', 'warn', 'where', m.title, 'text', 'Mavzuda e''lon qilingan dars yo''q');
    end if;
  end loop;
  return v_issues;
end $$;

-- Lesson/quiz e'lon qilinishini serverda bloklash (tekshiruvdan o'tmagan element chiqmaydi)
create or replace function public.guard_publish_lesson()
returns trigger language plpgsql as $$
begin
  if new.published and (new.video_provider = 'none' or new.video_ref is null or new.duration_sec is null) then
    raise exception 'publish_blocked: video yoki davomiylik yo''q';
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists lessons_guard_publish on public.lessons;
create trigger lessons_guard_publish before insert or update on public.lessons
  for each row execute function public.guard_publish_lesson();

create or replace function public.admin_students(p_query text default null, p_course uuid default null)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return (select coalesce(json_agg(row_to_json(s) order by s.created_at desc), '[]'::json) from (
    select p.id, p.full_name, p.email, p.phone, p.telegram_username, p.created_at, p.role,
           (select json_agg(json_build_object('course_id', e.course_id, 'title', c.title,
                    'active', e.status = 'active' and (e.expires_at is null or e.expires_at > now()),
                    'expires_at', e.expires_at, 'source', e.source))
              from public.entitlements e join public.courses c on c.id = e.course_id where e.user_id = p.id) courses,
           (select max(lp.updated_at) from public.lesson_progress lp where lp.user_id = p.id) last_activity
      from public.profiles p
     where (p_query is null or p_query = '' or p.email ilike '%' || p_query || '%' or p.full_name ilike '%' || p_query || '%'
            or p.phone ilike '%' || p_query || '%' or p.telegram_username ilike '%' || p_query || '%')
       and (p_course is null or exists (select 1 from public.entitlements e where e.user_id = p.id and e.course_id = p_course))
     limit 500) s);
end $$;

create or replace function public.admin_student(p_uid uuid)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return json_build_object(
    'profile', (select row_to_json(p) from public.profiles p where p.id = p_uid),
    'entitlements', (select coalesce(json_agg(json_build_object('id', e.id, 'course_id', e.course_id, 'course_title', c.title,
        'source', e.source, 'status', e.status, 'starts_at', e.starts_at, 'expires_at', e.expires_at,
        'active', e.status = 'active' and (e.expires_at is null or e.expires_at > now()),
        'order', (select public.order_code(o.number) from public.orders o where o.id = e.order_id)) order by e.created_at), '[]'::json)
        from public.entitlements e join public.courses c on c.id = e.course_id where e.user_id = p_uid),
    'courses', (select coalesce(json_agg(public.course_progress(x.course_id, p_uid)), '[]'::json)
                  from (select distinct course_id from public.entitlements where user_id = p_uid) x),
    'attempts', (select coalesce(json_agg(json_build_object('quiz', z.title, 'percent', a.percent, 'passed', a.passed,
        'status', a.status, 'at', coalesce(a.submitted_at, a.started_at), 'version', a.quiz_version) order by a.started_at desc), '[]'::json)
        from public.quiz_attempts a join public.quizzes z on z.id = a.quiz_id where a.user_id = p_uid),
    'orders', (select coalesce(json_agg(json_build_object('number', public.order_code(o.number), 'status', o.status,
        'amount_text', public.fmt_money(o.amount_minor, o.currency), 'course', c.title, 'created_at', o.created_at) order by o.created_at desc), '[]'::json)
        from public.orders o join public.courses c on c.id = o.course_id where o.user_id = p_uid),
    'audit', (select coalesce(json_agg(json_build_object('action', a.action, 'reason', a.reason, 'details', a.details,
        'at', a.created_at, 'by', (select email from public.profiles where id = a.actor_id)) order by a.created_at desc), '[]'::json)
        from public.audit_log a where a.user_id = p_uid));
end $$;

create or replace function public.admin_grant(p_uid uuid, p_course uuid, p_source text, p_days int, p_reason text)
returns json language plpgsql security definer set search_path = public as $$
declare v_e public.entitlements;
begin
  perform public.require_admin();
  if p_source not in ('admin','gift','import') then raise exception 'bad_source'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  v_e := public.active_entitlement(p_uid, p_course);
  if v_e.id is null then
    v_e := public.grant_entitlement(p_uid, p_course, p_source, null, p_days, auth.uid());
  end if;
  insert into public.audit_log (actor_id, action, user_id, course_id, reason, details)
  values (auth.uid(), 'grant', p_uid, p_course, p_reason, jsonb_build_object('source', p_source, 'days', p_days, 'entitlement', v_e.id));
  return row_to_json(v_e);
end $$;

create or replace function public.admin_extend(p_entitlement uuid, p_days int, p_reason text)
returns json language plpgsql security definer set search_path = public as $$
declare v_e public.entitlements; v_old timestamptz;
begin
  perform public.require_admin();
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  select * into v_e from public.entitlements where id = p_entitlement for update;
  v_old := v_e.expires_at;
  if v_e.status = 'revoked' then
    update public.entitlements set status = 'active', revoked_at = null, revoke_reason = null,
           expires_at = case when p_days is null then null else now() + make_interval(days => p_days) end
     where id = p_entitlement returning * into v_e;
  elsif p_days is null then
    update public.entitlements set expires_at = null where id = p_entitlement returning * into v_e;
  else
    update public.entitlements set expires_at = greatest(coalesce(expires_at, now()), now()) + make_interval(days => p_days)
     where id = p_entitlement returning * into v_e;
  end if;
  insert into public.audit_log (actor_id, action, user_id, course_id, reason, details)
  values (auth.uid(), 'extend', v_e.user_id, v_e.course_id, p_reason, jsonb_build_object('days', p_days, 'old', v_old, 'new', v_e.expires_at));
  return row_to_json(v_e);
end $$;

create or replace function public.admin_revoke(p_entitlement uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v_e public.entitlements;
begin
  perform public.require_admin();
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  update public.entitlements set status = 'revoked', revoked_at = now(), revoke_reason = p_reason
   where id = p_entitlement returning * into v_e;
  insert into public.audit_log (actor_id, action, user_id, course_id, reason) values (auth.uid(), 'revoke', v_e.user_id, v_e.course_id, p_reason);
end $$;

create or replace function public.admin_set_lesson_complete(p_uid uuid, p_lesson uuid, p_complete boolean, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v_l public.lessons;
begin
  perform public.require_admin();
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  select * into v_l from public.lessons where id = p_lesson;
  insert into public.lesson_progress (user_id, lesson_id, course_id) values (p_uid, p_lesson, v_l.course_id) on conflict do nothing;
  update public.lesson_progress set completed_at = case when p_complete then now() end,
         completed_by = case when p_complete then 'admin' end, updated_at = now()
   where user_id = p_uid and lesson_id = p_lesson;
  insert into public.audit_log (actor_id, action, user_id, course_id, reason, details)
  values (auth.uid(), case when p_complete then 'lesson_mark_complete' else 'lesson_mark_incomplete' end, p_uid, v_l.course_id, p_reason,
          jsonb_build_object('lesson', v_l.title));
  if p_complete then perform public.check_graduation(p_uid, v_l.course_id); end if;
end $$;

-- Import: oldindan ko'rish (dublikatlar, mavjudlar)
create or replace function public.admin_import_preview(p_course uuid, p_emails text[])
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return (select coalesce(json_agg(json_build_object('email', e.email, 'dup', e.n > 1,
            'valid', e.email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$',
            'user_id', p.id, 'name', p.full_name,
            'has_access', p.id is not null and (public.active_entitlement(p.id, p_course)).id is not null,
            'pending', exists (select 1 from public.pending_grants g where lower(g.email) = e.email and g.course_id = p_course and g.claimed_at is null))
          order by e.first_idx), '[]'::json)
    from (select lower(trim(x)) email, count(*) n, min(i) first_idx
            from unnest(p_emails) with ordinality t(x, i) where trim(x) <> '' group by lower(trim(x))) e
    left join public.profiles p on lower(p.email) = e.email);
end $$;

create or replace function public.admin_import_commit(p_course uuid, p_emails text[], p_days int, p_source text, p_reason text)
returns json language plpgsql security definer set search_path = public as $$
declare v_email text; v_uid uuid; v_granted int := 0; v_pending int := 0; v_skipped int := 0;
begin
  perform public.require_admin();
  if p_source not in ('import','gift','admin') then raise exception 'bad_source'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'reason_required'; end if;
  for v_email in select distinct lower(trim(x)) from unnest(p_emails) x where trim(x) ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' loop
    select id into v_uid from public.profiles where lower(email) = v_email;
    if v_uid is not null then
      if (public.active_entitlement(v_uid, p_course)).id is not null then v_skipped := v_skipped + 1;
      else
        perform public.grant_entitlement(v_uid, p_course, p_source, null, p_days, auth.uid());
        insert into public.audit_log (actor_id, action, user_id, course_id, reason, details)
        values (auth.uid(), 'import_grant', v_uid, p_course, p_reason, jsonb_build_object('email', v_email, 'days', p_days));
        v_granted := v_granted + 1;
      end if;
    else
      insert into public.pending_grants (email, course_id, access_days, source, created_by, reason)
      values (v_email, p_course, p_days, p_source, auth.uid(), p_reason)
      on conflict (email, course_id) do nothing;
      v_pending := v_pending + 1;
    end if;
  end loop;
  return json_build_object('granted', v_granted, 'pending', v_pending, 'skipped', v_skipped);
end $$;

create or replace function public.admin_orders(p_query text default null, p_status text default null,
                                               p_course uuid default null, p_from date default null, p_to date default null)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return (select coalesce(json_agg(row_to_json(s) order by s.created_at desc), '[]'::json) from (
    select o.id, public.order_code(o.number) number, o.status, o.kind, o.provider, o.provider_txn_id,
           o.amount_minor, o.currency, public.fmt_money(o.amount_minor, o.currency) amount_text,
           o.refunded_minor, o.created_at, o.paid_at, o.attention, o.attention_resolved,
           c.title course_title, p.email, p.full_name, (p.role = 'admin' or c.is_demo) is_test
      from public.orders o join public.courses c on c.id = o.course_id join public.profiles p on p.id = o.user_id
     where (p_status is null or p_status = '' or o.status = p_status)
       and (p_course is null or o.course_id = p_course)
       and (p_from is null or o.created_at >= p_from::timestamptz)
       and (p_to is null or o.created_at < (p_to + 1)::timestamptz)
       and (p_query is null or p_query = '' or p.email ilike '%' || p_query || '%'
            or public.order_code(o.number) ilike '%' || p_query || '%' or o.number::text = p_query)
     limit 1000) s);
end $$;

-- Tushum: valyutalar alohida, demo va admin xaridlari chiqarib tashlanadi
create or replace function public.admin_sales_summary(p_from date default null, p_to date default null, p_course uuid default null)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return (select coalesce(json_agg(json_build_object('currency', currency,
            'gross', public.fmt_money(gross, currency), 'refunds', public.fmt_money(refunds, currency),
            'net', public.fmt_money(gross - refunds, currency), 'paid_count', paid_count, 'refund_count', refund_count)), '[]'::json)
    from (select o.currency,
                 (sum(o.amount_minor) filter (where o.status in ('paid','refunded','partially_refunded','disputed')))::bigint gross,
                 coalesce(sum(o.refunded_minor), 0)::bigint refunds,
                 count(*) filter (where o.status in ('paid','partially_refunded','disputed')) paid_count,
                 count(*) filter (where o.status = 'refunded') refund_count
            from public.orders o join public.courses c on c.id = o.course_id join public.profiles p on p.id = o.user_id
           where not c.is_demo and p.role <> 'admin'
             and (p_course is null or o.course_id = p_course)
             and (p_from is null or o.created_at >= p_from::timestamptz)
             and (p_to is null or o.created_at < (p_to + 1)::timestamptz)
           group by o.currency) s
   where gross is not null or refunds > 0);
end $$;

create or replace function public.admin_attention()
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return json_build_object(
    'orders', (select coalesce(json_agg(json_build_object('id', o.id, 'number', public.order_code(o.number), 'status', o.status,
                 'reason', o.attention, 'at', o.attention_at, 'email', p.email, 'course', c.title,
                 'amount_text', public.fmt_money(o.amount_minor, o.currency)) order by o.attention_at desc), '[]'::json)
               from public.orders o join public.profiles p on p.id = o.user_id join public.courses c on c.id = o.course_id
               where o.attention is not null and not o.attention_resolved),
    'emails', (select coalesce(json_agg(json_build_object('id', e.id, 'to', e.to_email, 'subject', e.subject, 'attempts', e.attempts,
                 'error', e.last_error, 'at', e.created_at) order by e.created_at desc), '[]'::json)
               from public.email_outbox e where e.status = 'failed' and e.attempts >= 8),
    'jobs', (select coalesce(json_agg(row_to_json(j)), '[]'::json) from public.job_runs j),
    'queued_emails', (select count(*) from public.email_outbox where status = 'queued'));
end $$;

create or replace function public.admin_resolve_attention(p_order uuid, p_note text)
returns void language plpgsql security definer set search_path = public as $$
declare v_o public.orders;
begin
  perform public.require_admin();
  update public.orders set attention_resolved = true, updated_at = now() where id = p_order returning * into v_o;
  insert into public.audit_log (actor_id, action, user_id, course_id, reason, details)
  values (auth.uid(), 'attention_resolved', v_o.user_id, v_o.course_id, p_note, jsonb_build_object('order', v_o.number, 'was', v_o.attention));
end $$;

create or replace function public.admin_run_jobs()
returns json language plpgsql security definer set search_path = public as $$
begin perform public.require_admin(); return public.jobs_tick(); end $$;

-- Test provayderida refund/nizo simulyatsiyasi (faqat admin, test rejimida)
create or replace function public.admin_test_refund(p_order uuid, p_amount bigint default null, p_dispute boolean default false)
returns text language plpgsql security definer set search_path = public as $$
declare v_o public.orders;
begin
  perform public.require_admin();
  select * into v_o from public.orders where id = p_order;
  if v_o.provider <> 'test' then raise exception 'not_test_order'; end if;
  return public.process_payment_event('test', 'test-' || case when p_dispute then 'dispute' else 'refund' end || ':' || p_order || ':' || clock_timestamp(),
    p_order, case when p_dispute then 'dispute' else 'refund' end, coalesce(p_amount, v_o.amount_minor), v_o.currency, v_o.provider_txn_id, null);
end $$;

create or replace function public.admin_course_stats(p_course uuid)
returns json language plpgsql stable security definer set search_path = public as $$
begin
  perform public.require_admin();
  return (with students as (
      select distinct e.user_id from public.entitlements e join public.profiles p on p.id = e.user_id
       where e.course_id = p_course and p.role <> 'admin'),
    items as (select ci.* from public.course_items(p_course, '00000000-0000-0000-0000-000000000000'::uuid) ci)
    select json_build_object(
      'enrolled', (select count(*) from students),
      'started', (select count(distinct lp.user_id) from public.lesson_progress lp where lp.course_id = p_course and lp.heartbeats > 0
                    and lp.user_id in (select user_id from students)),
      'completed', (select count(*) from public.graduations g where g.course_id = p_course and g.user_id in (select user_id from students)),
      'quiz_passed', (select count(distinct a.user_id) from public.quiz_attempts a where a.course_id = p_course and a.passed
                        and a.user_id in (select user_id from students)),
      'items', (select coalesce(json_agg(json_build_object('seq', i.seq, 'type', i.item_type, 'title', i.title, 'module', i.module_title,
                  'done', case when i.item_type = 'lesson'
                    then (select count(*) from public.lesson_progress lp where lp.lesson_id = i.item_id and lp.completed_at is not null and lp.user_id in (select user_id from students))
                    else (select count(distinct a.user_id) from public.quiz_attempts a where a.quiz_id = i.item_id and a.passed and a.user_id in (select user_id from students)) end,
                  'stuck', (select count(*) from students s where (select ci.status from public.course_items(p_course, s.user_id) ci where ci.seq = i.seq)
                             in ('available','in_progress','failed'))) order by i.seq), '[]'::json) from items i)));
end $$;

-- ---------------------------------------------------------------------
-- 13. XAVFSIZLIK (RLS) — o'quvchi faqat o'z ma'lumotini ko'radi; yozish faqat RPC orqali
-- ---------------------------------------------------------------------
alter table public.app_settings       enable row level security;
alter table public.courses            enable row level security;
alter table public.modules            enable row level security;
alter table public.lessons            enable row level security;
alter table public.quizzes            enable row level security;
alter table public.questions          enable row level security;
alter table public.entitlements       enable row level security;
alter table public.pending_grants     enable row level security;
alter table public.waitlist           enable row level security;
alter table public.orders             enable row level security;
alter table public.payment_events     enable row level security;
alter table public.test_provider_txns enable row level security;
alter table public.lesson_progress    enable row level security;
alter table public.quiz_attempts      enable row level security;
alter table public.graduations        enable row level security;
alter table public.certificates       enable row level security;
alter table public.email_outbox       enable row level security;
alter table public.job_runs           enable row level security;
alter table public.audit_log          enable row level security;

do $$
declare t text;
begin
  -- admin hamma narsani boshqaradi
  foreach t in array array['app_settings','courses','modules','lessons','quizzes','questions','entitlements','pending_grants',
                           'waitlist','orders','payment_events','test_provider_txns','lesson_progress','quiz_attempts',
                           'graduations','certificates','email_outbox','job_runs','audit_log'] loop
    execute format('drop policy if exists %I on public.%I', t || '_admin', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t || '_admin', t);
  end loop;
end $$;

drop policy if exists app_settings_read on public.app_settings;
create policy app_settings_read on public.app_settings for select to anon, authenticated using (true);
drop policy if exists courses_read on public.courses;
create policy courses_read on public.courses for select to anon, authenticated using (sale_status <> 'draft');
drop policy if exists modules_read on public.modules;
create policy modules_read on public.modules for select to anon, authenticated using (published);
drop policy if exists lessons_read on public.lessons;
create policy lessons_read on public.lessons for select to authenticated using (published and public.can_access_lesson(id));
drop policy if exists entitlements_own on public.entitlements;
create policy entitlements_own on public.entitlements for select to authenticated using (user_id = auth.uid());
drop policy if exists orders_own on public.orders;
create policy orders_own on public.orders for select to authenticated using (user_id = auth.uid());
drop policy if exists progress_own on public.lesson_progress;
create policy progress_own on public.lesson_progress for select to authenticated using (user_id = auth.uid());
drop policy if exists graduations_own on public.graduations;
create policy graduations_own on public.graduations for select to authenticated using (user_id = auth.uid());
drop policy if exists certificates_own on public.certificates;
create policy certificates_own on public.certificates for select to authenticated using (user_id = auth.uid());
drop policy if exists waitlist_own_sel on public.waitlist;
create policy waitlist_own_sel on public.waitlist for select to authenticated using (user_id = auth.uid());
drop policy if exists waitlist_own_ins on public.waitlist;
create policy waitlist_own_ins on public.waitlist for insert to authenticated with check (user_id = auth.uid());
drop policy if exists waitlist_own_del on public.waitlist;
create policy waitlist_own_del on public.waitlist for delete to authenticated using (user_id = auth.uid());
-- quiz_attempts, questions: o'quvchiga to'g'ridan-to'g'ri ochilmaydi (to'g'ri javoblar bor) — faqat RPC

-- Jadval ruxsatlari (RLS baribir cheklaydi)
grant usage on schema public to anon, authenticated;
grant select on public.app_settings, public.courses, public.modules to anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on sequence public.order_number_seq to authenticated;

-- Funksiya ruxsatlari: ichki funksiyalar faqat server ichida
do $$
declare f text;
begin
  foreach f in array array[
    'public.process_payment_event(text,text,uuid,text,bigint,text,text,jsonb)',
    'public.enqueue_email(uuid,text,text,text,text,text)',
    'public.grant_entitlement(uuid,uuid,text,uuid,int,uuid)',
    'public.extend_access(uuid,uuid,int)',
    'public.check_graduation(uuid,uuid)',
    'public.reconcile_test_payments()', 'public.enqueue_reminders()', 'public.jobs_tick()',
    'public.job_mark(text,boolean,text)', 'public.claim_emails(int)', 'public.finish_email(uuid,boolean,text,boolean)',
    'public.course_progress(uuid,uuid)', 'public.course_items(uuid,uuid)', 'public.lesson_open_for(uuid,uuid)',
    'public.active_entitlement(uuid,uuid)', 'public.claim_pending_grants()', 'public.settings()'] loop
    execute 'revoke execute on function ' || f || ' from public, anon, authenticated';
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      execute 'grant execute on function ' || f || ' to service_role';   -- Edge Function'lar uchun
    end if;
  end loop;
  foreach f in array array[
    'public.course_page(text)', 'public.verify_certificate(text)', 'public.can_access_lesson(uuid)',
    'public.can_access_object(text)', 'public.fmt_money(bigint,text)', 'public.fmt_date(timestamptz,text)'] loop
    execute 'grant execute on function ' || f || ' to anon, authenticated';
  end loop;
  foreach f in array array[
    'public.enroll_free(uuid)', 'public.create_order(uuid,text)', 'public.order_status(uuid)', 'public.test_provider_pay(uuid,text)',
    'public.get_lesson(uuid)', 'public.report_progress(uuid,jsonb,int,numeric)', 'public.start_quiz(uuid)',
    'public.save_quiz_answer(uuid,text,text)', 'public.submit_quiz(uuid)', 'public.my_dashboard()', 'public.my_orders()', 'public.my_course(text)',
    'public.admin_course_check(uuid)', 'public.admin_students(text,uuid)', 'public.admin_student(uuid)',
    'public.admin_grant(uuid,uuid,text,int,text)', 'public.admin_extend(uuid,int,text)', 'public.admin_revoke(uuid,text)',
    'public.admin_set_lesson_complete(uuid,uuid,boolean,text)', 'public.admin_import_preview(uuid,text[])',
    'public.admin_import_commit(uuid,text[],int,text,text)', 'public.admin_orders(text,text,uuid,date,date)',
    'public.admin_sales_summary(date,date,uuid)', 'public.admin_attention()', 'public.admin_resolve_attention(uuid,text)',
    'public.admin_run_jobs()', 'public.admin_test_refund(uuid,bigint,boolean)', 'public.admin_course_stats(uuid)'] loop
    execute 'revoke execute on function ' || f || ' from public, anon';
    execute 'grant execute on function ' || f || ' to authenticated';
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 14. SUPABASE STORAGE (xususiy video va fayllar) — faqat Supabase'da
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public) values ('course-media', 'course-media', false) on conflict (id) do nothing;
    insert into storage.buckets (id, name, public) values ('public-assets', 'public-assets', true) on conflict (id) do nothing;
    drop policy if exists course_media_read on storage.objects;
    create policy course_media_read on storage.objects for select to authenticated
      using (bucket_id = 'course-media' and public.can_access_object(name));
    drop policy if exists course_media_admin on storage.objects;
    create policy course_media_admin on storage.objects for all to authenticated
      using (bucket_id in ('course-media','public-assets') and public.is_admin())
      with check (bucket_id in ('course-media','public-assets') and public.is_admin());
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 15. JADVAL (pg_cron) — Supabase'da har daqiqada
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    begin
      create extension if not exists pg_cron;
      perform cron.unschedule(jobid) from cron.job where jobname = 'ahalikov-jobs';
      perform cron.schedule('ahalikov-jobs', '* * * * *', 'select public.jobs_tick()');
    exception when others then
      raise notice 'pg_cron sozlanmadi: % (Dashboard → Integrations → Cron orqali yoqing)', sqlerrm;
    end;
  end if;
end $$;
