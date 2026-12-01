-- =====================================================================
-- ahalikov.uz — ta'lim platformasi ma'lumotlar bazasi
-- Supabase → SQL Editor → shu faylni to'liq joylab "Run" bosing.
-- Qayta ishga tushirish xavfsiz (idempotent): mavjud ma'lumot o'chmaydi.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. PROFILLAR — har bir foydalanuvchi (Google orqali kirganda avtomatik)
-- ---------------------------------------------------------------------
create table if not exists public.profiles (
  id                 uuid primary key references auth.users(id) on delete cascade,
  email              text,
  full_name          text,
  avatar_url         text,
  phone              text,                          -- ixtiyoriy
  telegram_username  text,                          -- ixtiyoriy
  telegram_id        bigint unique,                 -- keyin Telegram bot orqali
  role               text not null default 'student' check (role in ('student','admin')),
  is_former_student  boolean not null default false, -- qayta ta'limga tasdiqlangan
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  constraint phone_len check (phone is null or char_length(phone) <= 32),
  constraint tg_len    check (telegram_username is null or char_length(telegram_username) <= 64),
  constraint name_len  check (full_name is null or char_length(full_name) <= 120)
);

-- Admin tekshiruvi (RLS ichida rekursiyasiz ishlashi uchun security definer)
create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$;

-- Yangi foydalanuvchi → profil yaratish
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, email, full_name, avatar_url)
  values (
    new.id,
    new.email,
    left(coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name'), 120),
    coalesce(new.raw_user_meta_data->>'avatar_url', new.raw_user_meta_data->>'picture')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Foydalanuvchi o'z profilida faqat ism/telefon/telegramni o'zgartira oladi.
-- role, is_former_student, email, telegram_id — faqat admin (yoki SQL Editor).
create or replace function public.protect_profile_fields()
returns trigger
language plpgsql
as $$
begin
  if current_user in ('authenticated', 'anon') and not public.is_admin() then
    new.role              := old.role;
    new.is_former_student := old.is_former_student;
    new.email             := old.email;
    new.telegram_id       := old.telegram_id;
    new.created_at        := old.created_at;
  end if;
  new.id := old.id;
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists profiles_protect on public.profiles;
create trigger profiles_protect
  before update on public.profiles
  for each row execute function public.protect_profile_fields();

-- ---------------------------------------------------------------------
-- 2. KURSLAR, DARSLAR
-- ---------------------------------------------------------------------
create table if not exists public.courses (
  id          uuid primary key default gen_random_uuid(),
  slug        text not null unique check (slug ~ '^[a-z0-9-]+$'),
  title       text not null,
  description text,
  level       text,
  status      text not null default 'soon' check (status in ('draft','soon','open','archived')),
  sort        int  not null default 0,
  created_at  timestamptz not null default now()
);

create table if not exists public.lessons (
  id           uuid primary key default gen_random_uuid(),
  course_id    uuid not null references public.courses(id) on delete cascade,
  module       text,                 -- bo'lim nomi (ixtiyoriy)
  title        text not null,
  position     int  not null default 0,
  video_url    text,                 -- YouTube / Vimeo / mp4 havola
  body         text,                 -- matn (oddiy matn, qatorlar saqlanadi)
  duration_min int,
  is_preview   boolean not null default false,  -- hamma uchun ochiq dars
  published    boolean not null default false,
  created_at   timestamptz not null default now()
);
create index if not exists lessons_course_idx on public.lessons(course_id, position);

-- Kursga kirish huquqi
create table if not exists public.enrollments (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid not null references public.profiles(id) on delete cascade,
  course_id  uuid not null references public.courses(id) on delete cascade,
  status     text not null default 'active' check (status in ('active','revoked')),
  source     text not null default 'admin'  check (source in ('purchase','requal','gift','admin')),
  created_at timestamptz not null default now(),
  unique (user_id, course_id)
);
create index if not exists enrollments_user_idx on public.enrollments(user_id);

create table if not exists public.lesson_progress (
  user_id      uuid not null references public.profiles(id) on delete cascade,
  lesson_id    uuid not null references public.lessons(id) on delete cascade,
  completed_at timestamptz not null default now(),
  primary key (user_id, lesson_id)
);

-- "Kurs ochilganda xabar berish" ro'yxati
create table if not exists public.waitlist (
  user_id    uuid not null references public.profiles(id) on delete cascade,
  course_id  uuid not null references public.courses(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, course_id)
);

-- ---------------------------------------------------------------------
-- 3. QAYTA TA'LIM ARIZALARI (sobiq o'quvchilar)
-- ---------------------------------------------------------------------
create table if not exists public.requal_applications (
  id              uuid primary key default gen_random_uuid(),
  user_id         uuid not null references public.profiles(id) on delete cascade,
  previous_course text not null check (char_length(previous_course) between 2 and 200),
  studied_when    text check (studied_when is null or char_length(studied_when) <= 60),
  note            text check (note is null or char_length(note) <= 1000),
  status          text not null default 'new' check (status in ('new','approved','rejected')),
  admin_note      text,
  created_at      timestamptz not null default now(),
  reviewed_at     timestamptz
);
-- bir vaqtda faqat bitta ko'rib chiqilayotgan ariza
create unique index if not exists requal_one_open on public.requal_applications(user_id) where status = 'new';

-- Tasdiqlangan arizadan keyin profilga "sobiq o'quvchi" belgisi (faqat trigger chaqiradi)
create or replace function public.mark_former_student(p_user uuid)
returns void
language sql security definer set search_path = public
as $$
  -- API orqali faqat admin; SQL Editor'da (auth.uid() bo'sh) ham ishlaydi
  update public.profiles set is_former_student = true
  where id = p_user and (public.is_admin() or auth.uid() is null);
$$;
revoke execute on function public.mark_former_student(uuid) from public, anon;
grant  execute on function public.mark_former_student(uuid) to authenticated;

-- Foydalanuvchi faqat yangi ariza bera oladi; statusni faqat admin o'zgartiradi.
-- (security definer EMAS — current_user so'rov egasini ko'rsatishi kerak)
create or replace function public.requal_guard()
returns trigger
language plpgsql set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    if current_user in ('authenticated', 'anon') and not public.is_admin() then
      new.status := 'new';
      new.admin_note := null;
      new.reviewed_at := null;
    end if;
    return new;
  end if;

  -- UPDATE
  if new.status <> old.status then
    new.reviewed_at := now();
    if new.status = 'approved' then
      perform public.mark_former_student(old.user_id);
    end if;
  end if;
  new.user_id := old.user_id;
  new.created_at := old.created_at;
  return new;
end;
$$;

drop trigger if exists requal_guard_ins on public.requal_applications;
create trigger requal_guard_ins before insert on public.requal_applications
  for each row execute function public.requal_guard();
drop trigger if exists requal_guard_upd on public.requal_applications;
create trigger requal_guard_upd before update on public.requal_applications
  for each row execute function public.requal_guard();

-- ---------------------------------------------------------------------
-- 4. YORDAMCHI FUNKSIYALAR
-- ---------------------------------------------------------------------
-- Foydalanuvchi kursga yozilganmi?
create or replace function public.is_enrolled(p_course uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.enrollments
    where user_id = auth.uid() and course_id = p_course and status = 'active'
  );
$$;

-- Kurs mundarijasi (hamma ko'ra oladi, video/matnsiz)
create or replace function public.course_outline(p_slug text)
returns table (id uuid, module text, title text, "position" int, duration_min int, is_preview boolean)
language sql stable security definer set search_path = public
as $$
  select l.id, l.module, l.title, l.position, l.duration_min, l.is_preview
  from public.lessons l
  join public.courses c on c.id = l.course_id
  where c.slug = p_slug and l.published and c.status <> 'draft'
  order by l.position, l.created_at;
$$;

-- Admin statistikasi
create or replace function public.admin_stats()
returns json
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'forbidden';
  end if;
  return json_build_object(
    'users',        (select count(*) from public.profiles),
    'users_today',  (select count(*) from public.profiles where created_at >= date_trunc('day', now())),
    'users_week',   (select count(*) from public.profiles where created_at >= now() - interval '7 days'),
    'with_phone',   (select count(*) from public.profiles where phone is not null and phone <> ''),
    'requal_new',   (select count(*) from public.requal_applications where status = 'new'),
    'former',       (select count(*) from public.profiles where is_former_student),
    'enrollments',  (select count(*) from public.enrollments where status = 'active'),
    'waitlist',     (select coalesce(json_object_agg(c.slug, w.n), '{}'::json)
                       from (select course_id, count(*) n from public.waitlist group by course_id) w
                       join public.courses c on c.id = w.course_id)
  );
end;
$$;

-- ---------------------------------------------------------------------
-- 5. XAVFSIZLIK (Row Level Security)
-- ---------------------------------------------------------------------
alter table public.profiles            enable row level security;
alter table public.courses             enable row level security;
alter table public.lessons             enable row level security;
alter table public.enrollments         enable row level security;
alter table public.lesson_progress     enable row level security;
alter table public.waitlist            enable row level security;
alter table public.requal_applications enable row level security;

-- profiles
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or public.is_admin());
drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles for update to authenticated
  using (id = auth.uid() or public.is_admin())
  with check (id = auth.uid() or public.is_admin());

-- courses: hamma ko'radi (draft'dan tashqari), faqat admin o'zgartiradi
drop policy if exists courses_select on public.courses;
create policy courses_select on public.courses for select to anon, authenticated
  using (status <> 'draft' or public.is_admin());
drop policy if exists courses_admin on public.courses;
create policy courses_admin on public.courses for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- lessons: to'liq mazmun — yozilganlar, preview darslar yoki admin
drop policy if exists lessons_select on public.lessons;
create policy lessons_select on public.lessons for select to anon, authenticated
  using (
    public.is_admin()
    or (published and (is_preview or public.is_enrolled(course_id)))
  );
drop policy if exists lessons_admin on public.lessons;
create policy lessons_admin on public.lessons for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- enrollments: o'zinikini ko'radi, faqat admin beradi
drop policy if exists enrollments_select on public.enrollments;
create policy enrollments_select on public.enrollments for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
drop policy if exists enrollments_admin on public.enrollments;
create policy enrollments_admin on public.enrollments for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- lesson_progress: faqat o'ziniki, faqat ruxsati bor darslar uchun
drop policy if exists progress_select on public.lesson_progress;
create policy progress_select on public.lesson_progress for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
drop policy if exists progress_insert on public.lesson_progress;
create policy progress_insert on public.lesson_progress for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (
      select 1 from public.lessons l
      where l.id = lesson_id and l.published
        and (l.is_preview or public.is_enrolled(l.course_id))
    )
  );
drop policy if exists progress_delete on public.lesson_progress;
create policy progress_delete on public.lesson_progress for delete to authenticated
  using (user_id = auth.uid());

-- waitlist
drop policy if exists waitlist_select on public.waitlist;
create policy waitlist_select on public.waitlist for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
drop policy if exists waitlist_insert on public.waitlist;
create policy waitlist_insert on public.waitlist for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists waitlist_delete on public.waitlist;
create policy waitlist_delete on public.waitlist for delete to authenticated
  using (user_id = auth.uid());

-- requal_applications
drop policy if exists requal_select on public.requal_applications;
create policy requal_select on public.requal_applications for select to authenticated
  using (user_id = auth.uid() or public.is_admin());
drop policy if exists requal_insert on public.requal_applications;
create policy requal_insert on public.requal_applications for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists requal_admin on public.requal_applications;
create policy requal_admin on public.requal_applications for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- Jadval ruxsatlari (yangi Supabase loyihalarida avtomatik berilmasligi mumkin).
-- Kim nimani ko'ra/o'zgartira olishini baribir yuqoridagi RLS qoidalari belgilaydi.
grant usage on schema public to anon, authenticated;
grant select on public.courses, public.lessons to anon;
grant select, insert, update, delete on
  public.profiles, public.courses, public.lessons, public.enrollments,
  public.lesson_progress, public.waitlist, public.requal_applications
  to authenticated;

-- Funksiyalarga ruxsatlar
revoke execute on function public.admin_stats() from public, anon;
grant  execute on function public.admin_stats() to authenticated;
grant  execute on function public.course_outline(text) to anon, authenticated;
grant  execute on function public.is_admin() to anon, authenticated;
grant  execute on function public.is_enrolled(uuid) to anon, authenticated;

-- ---------------------------------------------------------------------
-- 6. BOSHLANG'ICH KURSLAR (bosh sahifadagi yo'nalishlar)
-- ---------------------------------------------------------------------
insert into public.courses (slug, title, description, level, status, sort) values
  ('aqsh-aksiyalari-asoslari', 'AQSh aksiyalari asoslari',
   'Fond bozori qanday ishlaydi, broker hisobi, buyurtma turlari va birinchi to''g''ri qadamlar.', 'Boshlang''ich', 'soon', 10),
  ('portfel-va-risk', 'Portfel va risk menejmenti',
   'Pozitsiya hajmi, diversifikatsiya va kapitalni saqlash — har qanday tizimning poydevori.', 'O''rta daraja', 'soon', 20),
  ('uzoq-muddatli-investitsiya', 'Uzoq muddatli investitsiya',
   'Murakkab foiz, ETF''lar va intizomli investitsiya rejasi — vaqtni o''z tomoningizga ishlating.', 'Barcha darajalar', 'soon', 30),
  ('kripto-spot', 'Kripto: spot va xavfsizlik',
   'Leveragesiz, spot yondashuv. Hamyonlar, birjalar va kripto portfelda risk nazorati.', 'O''rta daraja', 'soon', 40),
  ('tizim-va-backtest', 'Tizim qurish va backtest',
   'G''oyadan tekshirilgan tizimgacha: qoidalarni yozish, tarixiy sinov va natijani halol baholash.', 'Tizimli daraja', 'soon', 50)
on conflict (slug) do nothing;

-- =====================================================================
-- O'ZINGIZNI ADMIN QILISH (birinchi marta Google orqali kirgandan keyin):
--   update public.profiles set role = 'admin' where email = 'sizning@gmail.com';
-- =====================================================================
