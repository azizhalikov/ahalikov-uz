-- ahalikov.uz — 0021: bosh sahifa uchun kurslar katalogi (yagona ma'lumot manbasi)
-- Kurs nomi, holati, video/test soni va umumiy davomiylik bazadan olinadi —
-- bosh sahifa va kurs sahifasi bir xil raqamlarni ko'rsatadi.

create or replace function public.course_catalog()
returns json language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.sort, x.title), '[]'::json) from (
    select c.id, c.slug, c.title, c.subtitle, c.level, c.sale_status, c.price_minor, c.sort,
           case when c.price_minor = 0 and c.sale_status = 'on_sale' then 'Bepul'
                when c.price_minor = 0 then null
                else public.fmt_money(c.price_minor, c.currency) end as price_text,
           (select count(*) from public.modules m where m.course_id = c.id and m.published) as modules,
           (select count(*) from public.lessons l join public.modules m on m.id = l.module_id
             where l.course_id = c.id and l.published and m.published) as lessons,
           (select coalesce(sum(l.duration_sec), 0) from public.lessons l join public.modules m on m.id = l.module_id
             where l.course_id = c.id and l.published and m.published) as duration_sec,
           (select count(*) from public.quizzes z join public.modules m on m.id = z.module_id
             where m.course_id = c.id and m.published and z.published
               and exists (select 1 from public.questions q where q.quiz_id = z.id and q.active)) as quizzes,
           (select json_build_object('title', m.title,
                     'lessons', (select coalesce(json_agg(l.title order by l.position, l.created_at), '[]'::json)
                                   from public.lessons l where l.module_id = m.id and l.published))
              from public.modules m where m.course_id = c.id and m.published
             order by m.position, m.created_at limit 1) as first_module
      from public.courses c
     where c.sale_status in ('on_sale', 'closed') and not c.is_demo
  ) x;
$$;

revoke execute on function public.course_catalog() from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'grant execute on function public.course_catalog() to anon, authenticated';
  end if;
end $$;
