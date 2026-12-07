-- =====================================================================
-- ahalikov.uz — 0027: AI Ustoz admin rejimi uchun
-- 1) admin_ustoz_overview: bilim bazasi soni (yo'nalish/holat), paket xaridorlari
-- 2) admin_ustoz_queue_set: javobsiz savolni «javob berildi» / «olib tashlandi» qilish
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================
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
    'asks_7d', (select count(*) from public.ustoz_usage where created_at > now() - interval '7 days'),
    'not_found_7d', (select count(*) from public.ustoz_usage where created_at > now() - interval '7 days' and mode = 'not-found'),
    'knowledge', (select coalesce(json_agg(json_build_object('track', track, 'status', status, 'demo', demo, 'n', n) order by track, status), '[]'::json)
                    from (select track, status, bool_and(demo) demo, count(*) n from public.ustoz_chunks group by 1, 2) k),
    'packages', (select coalesce(json_agg(json_build_object('slug', c.slug, 'title', c.title, 'status', c.sale_status,
                    'price_minor', c.price_minor, 'buyers', (select count(distinct e.user_id) from public.entitlements e
                       where e.course_id = c.id and e.parent_id is null and e.status = 'active'
                         and (e.expires_at is null or e.expires_at > now()))) order by c.sort), '[]'::json)
                   from public.courses c where c.kind = 'package'));
end $$;

create or replace function public.admin_ustoz_queue_set(p_id uuid, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_admin();
  if p_status not in ('open','answered','dismissed') then raise exception 'bad_status'; end if;
  update public.ustoz_queue set status = p_status where id = p_id;
  if not found then raise exception 'not_found'; end if;
end $$;

do $$ declare f text; begin
  foreach f in array array['public.admin_ustoz_overview()', 'public.admin_ustoz_queue_set(uuid, text)'] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
