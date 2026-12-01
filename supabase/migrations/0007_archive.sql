-- =====================================================================
-- ahalikov.uz — 0007: o'chirish o'rniga arxiv
-- * Mavzu, dars va testlar o'chirilmaydi — arxivlanadi (o'quvchiga ko'rinmaydi,
--   progress va urinishlar saqlanadi, istalgan vaqt tiklanadi).
-- * Dars videosi almashtirilganda eskisi video tarixiga yoziladi va qaytarish mumkin.
-- * Baza darajasida o'chirish bloklangan (adashib o'chirib bo'lmaydi).
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

alter table public.modules add column if not exists archived_at timestamptz;
alter table public.lessons add column if not exists archived_at timestamptz;
alter table public.quizzes add column if not exists archived_at timestamptz;
alter table public.lessons add column if not exists video_history jsonb not null default '[]'::jsonb;

-- Arxivdagi element e'lon qilinmaydi
create or replace function public.archive_guard()
returns trigger language plpgsql as $$
begin
  if new.archived_at is not null then new.published := false; end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['modules','lessons','quizzes'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_archive_guard', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function public.archive_guard()', t || '_archive_guard', t);
  end loop;
end $$;

-- Video almashtirilsa — eskisi tarixga (eng yangisi boshida, 20 tagacha)
create or replace function public.lesson_video_history()
returns trigger language plpgsql as $$
begin
  if old.video_ref is not null and new.video_ref is distinct from old.video_ref then
    new.video_history := (
      select coalesce(jsonb_agg(e), '[]'::jsonb) from (
        select e from jsonb_array_elements(
          jsonb_build_array(jsonb_build_object(
            'provider', old.video_provider, 'ref', old.video_ref,
            'duration_sec', old.duration_sec, 'replaced_at', now()))
          || coalesce((select jsonb_agg(x) from jsonb_array_elements(new.video_history) x
                        where x->>'ref' is distinct from new.video_ref), '[]'::jsonb)
        ) e limit 20) s);
  end if;
  return new;
end $$;

drop trigger if exists lessons_video_history on public.lessons;
create trigger lessons_video_history before update of video_ref on public.lessons
  for each row execute function public.lesson_video_history();

-- O'chirish bloklangan. Juda zarur bo'lsa, SQL Editor'da:
--   set local app.allow_delete = 'on'; delete from ...;
create or replace function public.block_delete()
returns trigger language plpgsql as $$
begin
  if coalesce(current_setting('app.allow_delete', true), '') <> 'on' then
    raise exception 'delete_blocked: o''chirish o''rniga arxivlang';
  end if;
  return old;
end $$;

do $$
declare t text;
begin
  foreach t in array array['modules','lessons','quizzes'] loop
    execute format('drop trigger if exists %I on public.%I', t || '_block_delete', t);
    execute format('create trigger %I before delete on public.%I for each row execute function public.block_delete()', t || '_block_delete', t);
  end loop;
end $$;
