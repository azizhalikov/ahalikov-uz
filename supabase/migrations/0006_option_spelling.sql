-- ahalikov.uz — 0006: "opsion" yozuvi hamma joyda "option" ga o'tkazildi
create or replace function pg_temp.opt(t text) returns text language sql immutable as $$
  select regexp_replace(regexp_replace(t, '\mOPSION', 'OPTION', 'g'), '\m([Oo])psion', '\1ption', 'g')
$$;

update public.courses set slug = 'optionlar-asoslari' where slug = 'opsionlar-asoslari';
update public.courses set title = pg_temp.opt(title), subtitle = pg_temp.opt(subtitle),
       description = pg_temp.opt(description), audience = pg_temp.opt(audience), outcomes = pg_temp.opt(outcomes)
 where concat_ws(' ', title, subtitle, description, audience, outcomes) ~* 'opsion';
update public.modules   set title = pg_temp.opt(title) where title ~* 'opsion';
update public.lessons   set title = pg_temp.opt(title), body = pg_temp.opt(body)
 where concat_ws(' ', title, body) ~* 'opsion';
update public.quizzes   set title = pg_temp.opt(title) where title ~* 'opsion';
update public.questions set text = pg_temp.opt(text), explanation = pg_temp.opt(explanation),
       options = pg_temp.opt(options::text)::jsonb
 where concat_ws(' ', text, explanation, options::text) ~* 'opsion';
update public.certificates set course_title = pg_temp.opt(course_title) where course_title ~* 'opsion';
