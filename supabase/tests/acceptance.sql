-- =====================================================================
-- Qabul sinovlari (lokal Postgres + auth stub). Ishga tushirish: tests/README.md
-- Har bir tekshiruv "OK"/"FAIL" chiqaradi; oxirida jami.
-- =====================================================================
\set ON_ERROR_STOP 1
set client_min_messages = notice;
create temp table pg_temp_results (name text, ok boolean);
grant all on pg_temp_results to public;

create or replace function pg_temp.ok(p boolean, p_name text) returns void language plpgsql as $$
begin
  insert into pg_temp_results values (p_name, coalesce(p, false));
  raise notice '% %', case when coalesce(p, false) then 'OK  ' else 'FAIL' end, p_name;
end $$;
create or replace function pg_temp.as_user(u uuid) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', coalesce(u::text, ''), false); end $$;
create or replace function pg_temp.raises(p_sql text, p_like text) returns boolean language plpgsql as $$
begin execute p_sql; return false;
exception when others then return sqlerrm ilike '%' || p_like || '%'; end $$;
-- "vaqt o'tdi": oxirgi signal vaqtini orqaga suramiz
create or replace function pg_temp.age_heartbeat(u uuid, l uuid, secs int) returns void language sql as $$
  update public.lesson_progress set last_heartbeat_at = last_heartbeat_at - make_interval(secs => secs) where user_id = u and lesson_id = l;
$$;
-- 0022: funksiyalar endi avtomatik PUBLIC'ga ochilmaydi — sinov yordamchilariga aniq ruxsat
do $$ declare f text; begin for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = pg_my_temp_schema() loop execute 'grant execute on function '||f||' to public'; end loop; end $$;


-- --------------------------------------------------------------- SETUP
insert into auth.users (id, email, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-000000000001', 'aziz@test.uz', '{"full_name":"Aziz Halikov"}'),
 ('b0000000-0000-0000-0000-000000000001', 'ali@test.uz',  '{"full_name":"Ali Valiyev"}'),
 ('b0000000-0000-0000-0000-000000000002', 'vali@test.uz', '{"full_name":"Vali Karimov"}');
update public.profiles set role = 'admin' where email = 'aziz@test.uz';

insert into public.courses (id, slug, title, price_minor, currency, access_days, sale_status, is_demo, content_complete, certificate_enabled)
values ('c0000000-0000-0000-0000-000000000001', 'demo-kurs', 'Optionlar asoslari', 49000000, 'UZS', 30, 'on_sale', true, true, true),
       ('c0000000-0000-0000-0000-000000000002', 'bepul-kurs', 'Bepul kirish kursi', 0, 'UZS', null, 'on_sale', false, true, true),
       ('c0000000-0000-0000-0000-000000000003', 'real-kurs', 'Real pullik kurs', 99000000, 'UZS', null, 'on_sale', false, false, true);
insert into public.modules (id, course_id, title, position, published) values
 ('d0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', '1-mavzu: Asoslar', 1, true),
 ('d0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001', '2-mavzu: Call', 2, true),
 ('d0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000001', '3-mavzu: Qoralama', 3, false),
 ('d0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-000000000002', 'Kirish', 1, true);
insert into public.lessons (id, module_id, course_id, title, position, duration_sec, video_provider, video_ref, published) values
 ('e0000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', 'Option nima?', 1, 60, 'storage', 'lessons/e0000000-0000-0000-0000-000000000001/v.mp4', true),
 ('e0000000-0000-0000-0000-000000000002', 'd0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', 'Strike va muddat', 2, 60, 'storage', 'lessons/e0000000-0000-0000-0000-000000000002/v.mp4', true),
 ('e0000000-0000-0000-0000-000000000003', 'd0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001', 'Call qanday ishlaydi', 1, 60, 'storage', 'lessons/e0000000-0000-0000-0000-000000000003/v.mp4', true),
 ('e0000000-0000-0000-0000-000000000009', 'd0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-000000000002', 'Salom', 1, 30, 'storage', 'lessons/e0000000-0000-0000-0000-000000000009/v.mp4', true);
insert into public.quizzes (id, module_id, course_id, title, required, pass_percent, published) values
 ('f0000000-0000-0000-0000-000000000001', 'd0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', '1-mavzu testi', true, 80, true),
 ('f0000000-0000-0000-0000-000000000002', 'd0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001', '2-mavzu testi', true, 80, true);
insert into public.questions (quiz_id, position, text, options, correct_option, explanation)
select 'f0000000-0000-0000-0000-000000000001', g, 'Savol ' || g, '[{"id":"a","text":"A"},{"id":"b","text":"B"},{"id":"c","text":"C"}]', 'a', 'Izoh ' || g
  from generate_series(1, 5) g;
insert into public.questions (quiz_id, position, text, options, correct_option)
values ('f0000000-0000-0000-0000-000000000002', 1, 'Call huquq beradimi?', '[{"id":"a","text":"Ha"},{"id":"b","text":"Yo''q"}]', 'a');

-- ===================================================== 1-4. TO'LOV
select pg_temp.as_user('b0000000-0000-0000-0000-000000000001');
set role authenticated;

select pg_temp.ok((public.course_page('demo-kurs')->>'cta') = 'buy', '1. Kurs sahifasi: sotib olish tugmasi');
select pg_temp.ok((public.course_page('real-kurs')->>'cta') = 'unavailable', '1. Real kurs: provayder ulanmagan — to''lov tugmasi yo''q');
select pg_temp.ok(pg_temp.raises($$select public.create_order('c0000000-0000-0000-0000-000000000003')$$, 'checkout_unavailable'),
                  '1. Real kursga test checkout yaratib bo''lmaydi');

create temp table t_o1 as select public.create_order('c0000000-0000-0000-0000-000000000001') j;
create temp table t_o1b as select public.create_order('c0000000-0000-0000-0000-000000000001') j;
select pg_temp.ok((select j->>'id' from t_o1) = (select j->>'id' from t_o1b), '4. Ikki marta bosish — bitta buyurtma');
select pg_temp.ok((select j->>'amount_text' from t_o1) = '490 000 so''m', '1. Narx bazadan: 490 000 so''m');

select public.test_provider_pay((select (j->>'id')::uuid from t_o1), 'fail');
select pg_temp.ok((public.order_status((select (j->>'id')::uuid from t_o1))->>'status') = 'failed', '4. Muvaffaqiyatsiz to''lov — buyurtma failed');
select pg_temp.ok((public.course_page('demo-kurs')->>'cta') = 'buy', '4. Muvaffaqiyatsiz to''lov kursni ochmaydi, qayta urinish mumkin');

create temp table t_o2 as select public.create_order('c0000000-0000-0000-0000-000000000001') j;
select pg_temp.ok((select j->>'id' from t_o2) <> (select j->>'id' from t_o1), '4. Qayta urinish — yangi buyurtma');
reset role;
-- narx keyin o'zgaradi — buyurtma summasi o'zgarmasligi kerak
update public.courses set price_minor = 59000000 where id = 'c0000000-0000-0000-0000-000000000001';
set role authenticated;
select public.test_provider_pay((select (j->>'id')::uuid from t_o2), 'success_duplicate');
reset role;
select pg_temp.ok((select status from public.orders where id = (select (j->>'id')::uuid from t_o2)) = 'paid', '3. Takroriy xabar: buyurtma paid');
select pg_temp.ok((select amount_minor from public.orders where id = (select (j->>'id')::uuid from t_o2)) = 49000000, '1. Narx o''zgargandan keyin ham buyurtma summasi saqlangan');
select pg_temp.ok((select count(*) from public.entitlements where user_id = 'b0000000-0000-0000-0000-000000000001' and course_id = 'c0000000-0000-0000-0000-000000000001') = 1,
                  '3. Takroriy xabar: bitta kirish huquqi');
select pg_temp.ok((select count(*) from public.email_outbox where dedupe_key like 'order_paid:%' and user_id = 'b0000000-0000-0000-0000-000000000001') = 1,
                  '3. Takroriy xabar: bitta tasdiq xati');
select pg_temp.ok((select count(*) from public.payment_events where order_id = (select (j->>'id')::uuid from t_o2)) = 2
               and (select count(*) from public.payment_events where order_id = (select (j->>'id')::uuid from t_o2) and result = 'already_paid') = 1,
                  '3. Ikkinchi (boshqa ID''li) xabar "already_paid" deb qayd etildi');
update public.courses set price_minor = 49000000 where id = 'c0000000-0000-0000-0000-000000000001';

-- 2. Brauzer yopilgan / xabar kelmagan: Vali to'laydi, server xabari kelmaydi
select pg_temp.as_user('b0000000-0000-0000-0000-000000000002');
set role authenticated;
create temp table t_o3 as select public.create_order('c0000000-0000-0000-0000-000000000001') j;
select public.test_provider_pay((select (j->>'id')::uuid from t_o3), 'success_no_notify');
select pg_temp.ok((public.order_status((select (j->>'id')::uuid from t_o3))->>'status') = 'pending'
               and (public.course_page('demo-kurs')->>'cta') = 'pending', '3. Xabar kelmadi: "To''lov tekshirilmoqda" (qayta to''lashga undamaydi)');
select pg_temp.ok(pg_temp.raises($$select public.process_payment_event('test','x','00000000-0000-0000-0000-000000000000','paid',1,'UZS','x',null)$$, 'permission'),
                  'Xavfsizlik: o''quvchi to''lov hodisasini o''zi yubora olmaydi');
reset role;
update public.test_provider_txns set created_at = created_at - interval '1 minute';
select public.jobs_tick();
select pg_temp.ok((select status from public.orders where id = (select (j->>'id')::uuid from t_o3)) = 'paid', '2/3. Fon vazifasi status tekshiruvi bilan to''lovni tikladi');
select pg_temp.ok((public.active_entitlement('b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001')).id is not null,
                  '2. Brauzer yopilgan bo''lsa ham kurs ochildi');
select public.jobs_tick();
select pg_temp.ok((select count(*) from public.entitlements where user_id = 'b0000000-0000-0000-0000-000000000002') = 1, '10. Vazifa qayta ishlasa ham huquq takrorlanmaydi');
select pg_temp.ok((select last_success_at is not null from public.job_runs where name = 'reconcile_payments'), '10. Oxirgi muvaffaqiyatli ish vaqti yozildi');

-- Summa mos kelmasa — kurs ochilmaydi, admin e'tiboriga
insert into public.orders (id, user_id, course_id, amount_minor, currency, provider)
values ('99000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000003', 99000000, 'UZS', 'test');
select public.process_payment_event('test', 'mismatch-1', '99000000-0000-0000-0000-000000000001', 'paid', 100, 'UZS', 'T1', null);
select pg_temp.ok((select status = 'pending' and attention is not null from public.orders where id = '99000000-0000-0000-0000-000000000001'),
                  '3. Summa mos emas: kurs ochilmadi, "E''tibor talab qiladi"ga chiqdi');

-- Bepul kurs checkout'siz
select pg_temp.as_user('b0000000-0000-0000-0000-000000000002');
set role authenticated;
select pg_temp.ok((public.course_page('bepul-kurs')->>'cta') = 'free', '4. Bepul kurs: "Kursni boshlash"');
select public.enroll_free('c0000000-0000-0000-0000-000000000002');
select public.enroll_free('c0000000-0000-0000-0000-000000000002');
select pg_temp.ok((select count(*) from public.entitlements where course_id = 'c0000000-0000-0000-0000-000000000002') = 1
               and (select count(*) from public.orders where course_id = 'c0000000-0000-0000-0000-000000000002') = 0,
                  '4. Bepul kurs checkout''siz ochildi (ikki bosish — bitta huquq)');
-- Boshqa odamning buyurtmasini ko'ra olmaydi
select pg_temp.ok(public.order_status((select (j->>'id')::uuid from t_o2)) is null, 'Xavfsizlik: boshqa o''quvchining buyurtmasi ko''rinmaydi');
select pg_temp.ok(pg_temp.raises($$select public.admin_orders()$$, 'forbidden'), 'Xavfsizlik: o''quvchi admin RPC''ni chaqira olmaydi');
select pg_temp.ok((select count(*) from public.questions) = 0, 'Xavfsizlik: to''g''ri javoblar (questions) o''quvchiga yopiq');
reset role;

-- ===================================================== 5-6. QULFLASH VA PROGRESS
select pg_temp.as_user('b0000000-0000-0000-0000-000000000001');
set role authenticated;
select pg_temp.ok((public.my_dashboard()->'courses'->0->>'action_label') = 'Birinchi darsni boshlash', '5. Kabinet: "Birinchi darsni boshlash"');
select pg_temp.ok(pg_temp.raises($$select public.get_lesson('e0000000-0000-0000-0000-000000000002')$$, 'locked'), '5. 2-dars manzili 1-dars tugamaguncha yopiq');
select pg_temp.ok((select count(*) from public.lessons where id = 'e0000000-0000-0000-0000-000000000002') = 0, '5. 2-dars jadvaldan ham o''qilmaydi');
select pg_temp.ok(not public.can_access_object('lessons/e0000000-0000-0000-0000-000000000002/v.mp4'), '5. 2-dars video tokeni (storage) yopiq');
select pg_temp.ok(public.can_access_object('lessons/e0000000-0000-0000-0000-000000000001/v.mp4'), '5. 1-dars video tokeni ochiq');

-- Oxiriga surish: birinchi signalda butun videoni "ko'rdim" deyish
create temp table t_p1 as select public.report_progress('e0000000-0000-0000-0000-000000000001', '[[0,60]]', 60, 1) j;
select pg_temp.ok((select (j->>'completed')::boolean from t_p1) = false and (select (j->>'accepted_sec')::int from t_p1) <= 30,
                  '5. Oxiriga sakrash darsni tugatmaydi (server ' || (select j->>'accepted_sec' from t_p1) || ' s qabul qildi)');
-- Ikki tab: darhol ikkinchi signal (boshqa oraliq) — deyarli hech narsa qo'shilmaydi
create temp table t_p2 as select public.report_progress('e0000000-0000-0000-0000-000000000001', '[[30,60]]', 60, 1) j;
select pg_temp.ok((select (j->>'accepted_sec')::int from t_p2) <= 4, '5. Ikki tab / takroriy signal progressni ikki marta oshirmaydi');
select pg_temp.ok(pg_temp.raises($$select public.report_progress('e0000000-0000-0000-0000-000000000002', '[[0,10]]', 10, 1)$$, 'locked'),
                  '5. Yopiq darsga progress yuborib bo''lmaydi');
reset role;
-- 6. Yarim darsda chiqdi, boshqa qurilmada davom: pozitsiya serverdan
select pg_temp.age_heartbeat('b0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001', 30);
set role authenticated;
select public.report_progress('e0000000-0000-0000-0000-000000000001', '[[26,42]]', 42, 1);
select pg_temp.ok((public.get_lesson('e0000000-0000-0000-0000-000000000001')->>'position_sec')::int = 42, '6. Boshqa qurilmada 42-soniyadan davom etadi');
select pg_temp.ok((public.my_dashboard()->'courses'->0->>'action_label') = 'Darsni davom ettirish', '6. Kabinet: "Darsni davom ettirish"');
-- Orqaga qaytish (7-soniyaga): pozitsiya yangilanadi, ko'rilgan oraliqlar saqlanadi
reset role;
select pg_temp.age_heartbeat('b0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001', 10);
set role authenticated;
create temp table t_p3 as select public.report_progress('e0000000-0000-0000-0000-000000000001', '[[7,9]]', 9, 1) j;
select pg_temp.ok((public.get_lesson('e0000000-0000-0000-0000-000000000001')->>'position_sec')::int = 9
               and (select (j->>'unique_sec')::int from t_p3) >= 40, '6. Orqaga qaytganda pozitsiya 9 s, avvalgi progress (' || (select j->>'unique_sec' from t_p3) || ' s) saqlandi');
reset role;
select pg_temp.age_heartbeat('b0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000001', 30);
set role authenticated;
create temp table t_p4 as select public.report_progress('e0000000-0000-0000-0000-000000000001', '[[42,60]]', 60, 1) j;
select pg_temp.ok((select (j->>'completed')::boolean from t_p4), '5. To''liq ko''rilgach dars tugadi (' || (select j->>'percent' from t_p4) || '%)');
select pg_temp.ok(public.get_lesson('e0000000-0000-0000-0000-000000000002') is not null, '5. 1-dars tugagach 2-dars ochildi');
-- 2-darsni ko'ramiz
reset role;
insert into public.lesson_progress (user_id, lesson_id, course_id, last_heartbeat_at, heartbeats)
values ('b0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001', now() - interval '90 seconds', 1);
set role authenticated;
select public.report_progress('e0000000-0000-0000-0000-000000000002', '[[0,60]]', 60, 1);
select pg_temp.ok((public.my_dashboard()->'courses'->0->>'action_label') = 'Testni topshirish', '5. Mavzu oxirida: "Testni topshirish"');
select pg_temp.ok(pg_temp.raises($$select public.get_lesson('e0000000-0000-0000-0000-000000000003')$$, 'testidan o''tgach'),
                  '7. Keyingi mavzu testdan o''tmaguncha yopiq (sababi bilan)');

-- ===================================================== 7. TEST
create temp table t_q1 as select public.start_quiz('f0000000-0000-0000-0000-000000000001') j;
select pg_temp.ok(position('"correct"' in (select j::text from t_q1)) = 0, '7. To''g''ri javoblar topshirishdan oldin brauzerga berilmaydi');
select public.save_quiz_answer((select (j->'attempt'->>'attempt_id')::uuid from t_q1), q->>'id', case when n <= 3 then 'a' else 'b' end)
  from (select q, row_number() over () n from t_q1, json_array_elements(j->'attempt'->'questions') q) s;
create temp table t_q1b as select public.start_quiz('f0000000-0000-0000-0000-000000000001') j;
select pg_temp.ok((select j->'attempt'->>'attempt_id' from t_q1b) = (select j->'attempt'->>'attempt_id' from t_q1)
               and (select (select count(*) from json_object_keys(j->'attempt'->'answers')) from t_q1b) = 5,
                  '7. Sahifa yangilanganda javoblar saqlangan');
select pg_temp.ok((public.my_dashboard()->'courses'->0->>'action_label') = 'Testni davom ettirish', '7. Kabinet: "Testni davom ettirish"');
create temp table t_s1 as select public.submit_quiz((select (j->'attempt'->>'attempt_id')::uuid from t_q1)) j;
create temp table t_s1b as select public.submit_quiz((select (j->'attempt'->>'attempt_id')::uuid from t_q1)) j;
select pg_temp.ok((select j->'attempt'->>'percent' from t_s1) = '60' and (select j->'attempt'->>'passed' from t_s1) = 'false',
                  '7. 60% — chegaradan past, o''tmadi');
select pg_temp.ok((select j->'attempt'->>'percent' from t_s1b) = '60' and
                  (select j->'attempt'->>'attempt_id' from t_s1b) = (select j->'attempt'->>'attempt_id' from t_s1) and
                  (select json_array_length(j->'history') from (select public.start_quiz('f0000000-0000-0000-0000-000000000001') j) h) = 1,
                  '7. Ikki marta "Yakunlash" — bitta natija');
select pg_temp.ok(pg_temp.raises($$select public.get_lesson('e0000000-0000-0000-0000-000000000003')$$, 'locked'), '7. Past ball bilan keyingi mavzu yopiq');
create temp table t_q2 as select public.start_quiz('f0000000-0000-0000-0000-000000000001') j;
select public.save_quiz_answer((select (j->'attempt'->>'attempt_id')::uuid from t_q2), q->>'id', case when n <= 4 then 'a' else 'b' end)
  from (select q, row_number() over () n from t_q2, json_array_elements(j->'attempt'->'questions') q) s;
create temp table t_s2 as select public.submit_quiz((select (j->'attempt'->>'attempt_id')::uuid from t_q2)) j;
select pg_temp.ok((select j->'attempt'->>'percent' from t_s2) = '80' and (select j->'attempt'->>'passed' from t_s2) = 'true', '7. Aynan 80% — o''tdi');
select pg_temp.ok(public.get_lesson('e0000000-0000-0000-0000-000000000003') is not null, '7. O''tish balida keyingi mavzu ochildi');
select pg_temp.ok((select j->'attempt'->'questions'->0->>'explanation' from t_s2) = 'Izoh 1', '7. Natijadan keyin izohlar ko''rinadi');
reset role;
-- 11. Admin savolni almashtiradi: eski urinish o'z versiyasini saqlaydi
update public.questions set text = 'Yangi matn' where quiz_id = 'f0000000-0000-0000-0000-000000000001' and position = 1;
select pg_temp.ok((select questions->0->>'text' from public.quiz_attempts where id = (select (j->'attempt'->>'attempt_id')::uuid from t_q2)) = 'Savol 1'
               and (select version from public.quizzes where id = 'f0000000-0000-0000-0000-000000000001') > (select quiz_version from public.quiz_attempts where id = (select (j->'attempt'->>'attempt_id')::uuid from t_q2)),
                  '11. Savol almashtirildi — tarixiy urinish eski savollar versiyasida');
-- 11. Video almashtirildi — progress shu darsda qoladi
update public.lessons set video_ref = 'lessons/e0000000-0000-0000-0000-000000000001/v2.mp4' where id = 'e0000000-0000-0000-0000-000000000001';
select pg_temp.ok((select completed_at is not null from public.lesson_progress where user_id = 'b0000000-0000-0000-0000-000000000001' and lesson_id = 'e0000000-0000-0000-0000-000000000001'),
                  '11. Video almashtirildi — tugatilgan dars natijasi saqlandi');

-- ===================================================== 8. BITIRUV VA SERTIFIKAT
insert into public.lesson_progress (user_id, lesson_id, course_id, last_heartbeat_at, heartbeats)
values ('b0000000-0000-0000-0000-000000000001', 'e0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000001', now() - interval '90 seconds', 1);
set role authenticated;
select public.report_progress('e0000000-0000-0000-0000-000000000003', '[[0,60]]', 60, 1);
select pg_temp.ok((select count(*) from public.graduations) = 0, '8. Oxirgi majburiy test topshirilmaguncha bitiruv yo''q');
create temp table t_q3 as select public.start_quiz('f0000000-0000-0000-0000-000000000002') j;
select public.save_quiz_answer((select (j->'attempt'->>'attempt_id')::uuid from t_q3), (select j->'attempt'->'questions'->0->>'id' from t_q3), 'a');
create temp table t_s3 as select public.submit_quiz((select (j->'attempt'->>'attempt_id')::uuid from t_q3)) j;
select pg_temp.ok((select (j->>'graduated')::boolean from t_s3), '8. Oxirgi majburiy testdan keyin bitiruv');
select pg_temp.ok((public.my_dashboard()->'courses'->0->>'action_label') = 'Sertifikatni ko''rish', '8. Kabinet: "Sertifikatni ko''rish"');
reset role;
select public.check_graduation('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001');
select public.check_graduation('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001');
select pg_temp.ok((select count(*) from public.certificates where user_id = 'b0000000-0000-0000-0000-000000000001') = 1
               and (select count(*) from public.email_outbox where template = 'graduated') = 1, '8. Qayta ishlaganda ham bitta sertifikat va bitta tabrik xati');
create temp table t_code as select code from public.certificates limit 1;
grant select on t_code to public;
set role anon;
select pg_temp.ok((select (public.verify_certificate((select code from t_code)))::jsonb ?& array['code','full_name','course_title','completed_text']), '8. Tekshiruv sahifasi (ommaviy) ishlaydi');
reset role;
select pg_temp.ok(not ((public.verify_certificate((select code from public.certificates limit 1)))::jsonb ?| array['email','percent','user_id']),
                  '8. Tekshiruvda email/baho/o''quv tarixi yo''q');
-- Bosqichma-bosqich chiqarilayotgan kurs: content_complete=false bo'lsa sertifikat yo'q
update public.courses set content_complete = false where id = 'c0000000-0000-0000-0000-000000000002';
insert into public.lesson_progress (user_id, lesson_id, course_id, completed_at) values
 ('b0000000-0000-0000-0000-000000000002', 'e0000000-0000-0000-0000-000000000009', 'c0000000-0000-0000-0000-000000000002', now());
select public.check_graduation('b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000002');
select pg_temp.ok(not exists (select 1 from public.graduations where user_id = 'b0000000-0000-0000-0000-000000000002'),
                  '8. Nashr yakunlanmagan kursda oxirgi mavjud darsga yetish sertifikat bermaydi');

-- ===================================================== 9. MUDDAT, UZAYTIRISH, REFUND
update public.entitlements set expires_at = now() - interval '1 day'
 where user_id = 'b0000000-0000-0000-0000-000000000002' and course_id = 'c0000000-0000-0000-0000-000000000001';
select pg_temp.as_user('b0000000-0000-0000-0000-000000000002');
set role authenticated;
select pg_temp.ok(pg_temp.raises($$select public.get_lesson('e0000000-0000-0000-0000-000000000001')$$, 'muddati tugagan'), '9. Muddat tugagach yopiq kontentga kirish yopildi');
select pg_temp.ok(exists (select 1 from json_array_elements(public.my_dashboard()->'courses') c
                          where c->'course'->>'slug' = 'demo-kurs' and c->>'action' = 'expired' and c->'access'->>'active' = 'false'),
                  '9. Kabinetda muddat tugagani ko''rinadi');
reset role;
update public.courses set renewal_enabled = true, renewal_price_minor = 15000000, renewal_days = 30 where id = 'c0000000-0000-0000-0000-000000000001';
insert into public.lesson_progress (user_id, lesson_id, course_id, completed_at) values
 ('b0000000-0000-0000-0000-000000000002', 'e0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', now() - interval '20 days');
set role authenticated;
select pg_temp.ok((public.course_page('demo-kurs')->>'cta') = 'renew', '9. Kurs sahifasida "Kirishni uzaytirish"');
create temp table t_r as select public.create_order('c0000000-0000-0000-0000-000000000001', 'renewal') j;
select public.test_provider_pay((select (j->>'id')::uuid from t_r), 'success');
select pg_temp.ok(public.get_lesson('e0000000-0000-0000-0000-000000000001') is not null, '9. Uzaytirilgandan keyin kirish tiklandi');
reset role;
select pg_temp.ok((select status from public.course_items('c0000000-0000-0000-0000-000000000001', 'b0000000-0000-0000-0000-000000000002') where seq = 1) = 'completed',
                  '9. Eski progress saqlangan');
select pg_temp.ok((select expires_at > now() + interval '29 days' from public.entitlements
                    where user_id = 'b0000000-0000-0000-0000-000000000002' and course_id = 'c0000000-0000-0000-0000-000000000001'),
                  '9. Tugagan muddat yangi faollashish sanasidan uzaydi (30 kun)');
-- Faol muddatni uzaytirish tugash sanasidan hisoblanadi
create temp table t_exp as select expires_at e from public.entitlements where user_id = 'b0000000-0000-0000-0000-000000000002' and course_id = 'c0000000-0000-0000-0000-000000000001';
select public.extend_access('b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001', 10);
select pg_temp.ok((select expires_at from public.entitlements where user_id = 'b0000000-0000-0000-0000-000000000002' and course_id = 'c0000000-0000-0000-0000-000000000001')
                  = (select e from t_exp) + interval '10 days', '9. Faol muddat avvalgi tugash sanasidan uzayadi');

-- Refund: Alining demo xaridi qaytariladi; uning bepul kursi va boshqa huquqlari saqlanadi
select pg_temp.as_user('b0000000-0000-0000-0000-000000000001');
set role authenticated;
select public.enroll_free('c0000000-0000-0000-0000-000000000002');
reset role;
select public.process_payment_event('test', 'refund-1', (select (j->>'id')::uuid from t_o2), 'refund', 49000000, 'UZS', 'x', null);
select public.process_payment_event('test', 'refund-1', (select (j->>'id')::uuid from t_o2), 'refund', 49000000, 'UZS', 'x', null);
select pg_temp.ok((select status from public.orders where id = (select (j->>'id')::uuid from t_o2)) = 'refunded'
               and (public.active_entitlement('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001')).id is null,
                  '9. To''liq refund — aynan shu xarid huquqi yopildi');
select pg_temp.ok((public.active_entitlement('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000002')).id is not null,
                  '9. Refund boshqa kursga ta''sir qilmadi');
select pg_temp.ok((select count(*) from public.lesson_progress where user_id = 'b0000000-0000-0000-0000-000000000001' and course_id = 'c0000000-0000-0000-0000-000000000001') = 3
               and (select count(*) from public.certificates where user_id = 'b0000000-0000-0000-0000-000000000001') = 1,
                  '9. Refunddan keyin progress va sertifikat saqlandi');
-- Mustaqil berilgan huquq refunddan ta'sirlanmaydi
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
set role authenticated;
select public.admin_grant('b0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', 'gift', null, 'Stipendiya');
reset role;
select pg_temp.ok((select count(*) from public.audit_log where action = 'grant' and reason = 'Stipendiya') = 1, '9. Admin amali audit jurnalida (kim, nima, sabab)');
-- Qisman refund — admin e'tiboriga
create temp table t_o4 as select id from public.orders where id = (select (j->>'id')::uuid from t_o3);
select public.process_payment_event('test', 'partial-1', (select id from t_o4), 'refund', 1000000, 'UZS', 'x', null);
select pg_temp.ok((select status = 'partially_refunded' and attention is not null from public.orders where id = (select id from t_o4))
               and (public.active_entitlement('b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000001')).id is not null,
                  '9. Qisman refund: huquq saqlandi, holat adminga chiqdi');

-- ===================================================== 10. EMAIL NAVBATI
select pg_temp.ok((select count(*) = count(distinct dedupe_key) from public.email_outbox), '10. Xatlar takrorlanmaydi (dedupe)');
create temp table t_cl as select * from public.claim_emails(100);
select public.finish_email(id, false, 'SMTP vaqtincha ishlamayapti') from t_cl;
select pg_temp.ok((select count(*) from public.claim_emails(100)) = 0, '10. Xato bo''lgan xat darhol qayta olinmaydi (kutish vaqti)');
update public.email_outbox set next_attempt_at = now() - interval '1 second';
create temp table t_cl2 as select * from public.claim_emails(100);
select public.finish_email(id, true) from t_cl2;
select pg_temp.ok((select count(*) from public.email_outbox where status = 'sent') = (select count(*) from t_cl)
               and (select count(*) from public.email_outbox where status in ('queued','failed')) = 0, '10. Xizmat tiklangach navbat yuborildi, takrorsiz');

-- Eslatma: kursi tugagan / voz kechgan odamga ketmaydi
update public.lesson_progress set updated_at = now() - interval '10 days';
update public.profiles set email_reminders = false where email = 'vali@test.uz';
select public.enqueue_reminders();
select pg_temp.ok(not exists (select 1 from public.email_outbox where template = 'inactivity'),
                  '8/10. Tugatgan yoki eslatmadan voz kechgan o''quvchiga "davom eting" xati ketmadi');

-- ===================================================== ADMIN
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
set role authenticated;
select pg_temp.ok(public.get_lesson('e0000000-0000-0000-0000-000000000003')->>'preview' = 'true', 'Admin: "o''quvchi sifatida ko''rish" (progress yozilmaydi)');
select pg_temp.ok((public.report_progress('e0000000-0000-0000-0000-000000000001', '[[0,10]]', 10, 1)->>'saved') = 'false', 'Admin ko''rishi statistikaga yozilmaydi');
insert into public.lessons (module_id, course_id, title, position, published) values ('d0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000001', 'Videosiz', 1, false);
select pg_temp.ok(pg_temp.raises($$update public.lessons set published = true where title = 'Videosiz'$$, 'publish_blocked'), 'Admin: videosiz dars e''lon qilinmaydi');
insert into public.quizzes (module_id, course_id, published, required) values ('d0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000001', true, true);
select pg_temp.ok((select count(*) from json_array_elements(public.admin_course_check('c0000000-0000-0000-0000-000000000001')) i where i->>'text' like 'Testda savol yo%') = 1,
                  'Admin: savolsiz majburiy test tekshiruvda ko''rsatiladi');
select pg_temp.ok((public.course_page('demo-kurs')->'syllabus')::jsonb @> '[]' and json_array_length(public.course_page('demo-kurs')->'syllabus') = 2,
                  'Admin: qoralama mavzu tayyor mavzularni chiqarishga to''sqinlik qilmaydi');
select pg_temp.ok((select json_array_length(public.admin_import_preview('c0000000-0000-0000-0000-000000000001', array['ali@test.uz','NEW@x.uz','new@x.uz','bad']))) = 3,
                  'Admin import: dublikatlar birlashtirildi');
select pg_temp.ok((public.admin_import_commit('c0000000-0000-0000-0000-000000000001', array['new@x.uz','ali@test.uz'], 60, 'import', 'Eski o''quvchilar')->>'pending') = '1',
                  'Admin import: ro''yxatdan o''tmagan email kutishda');
reset role;
insert into auth.users (id, email) values ('b0000000-0000-0000-0000-000000000003', 'new@x.uz');
select pg_temp.ok((public.active_entitlement('b0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000001')).id is not null,
                  'Admin import: ro''yxatdan o''tganda kurs avtomatik berildi');
set role authenticated;
select pg_temp.ok(json_array_length(public.admin_sales_summary()) = 0, 'Sotuvlar: demo va admin xaridlari tushumga qo''shilmaydi');
select pg_temp.ok((public.admin_attention()->'orders')::text <> '[]', 'Sotuvlar: "E''tibor talab qiladi" ro''yxati');
select pg_temp.ok((public.admin_course_stats('c0000000-0000-0000-0000-000000000001')->>'completed')::int = 1, 'O''quv natijalari: tugatganlar soni');
reset role;

insert into public.orders (id, user_id, course_id, amount_minor, currency, provider)
values ('99000000-0000-0000-0000-000000000002', 'b0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000003', 99000000, 'UZS', 'test');
select public.process_payment_event('test', 'real-paid-1', '99000000-0000-0000-0000-000000000002', 'paid', 99000000, 'UZS', 'T2', null);
select pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
set role authenticated;
select pg_temp.ok((public.admin_sales_summary()->0->>'gross') = '990 000 so''m' and (public.admin_sales_summary()->0->>'currency') = 'UZS',
                  'Sotuvlar: haqiqiy tushum valyuta bo''yicha alohida (990 000 so''m)');
reset role;

-- ---------------------------------------------------------------- JAMI
select count(*) filter (where ok) as ok, count(*) filter (where not ok) as fail from pg_temp_results;
select name from pg_temp_results where not ok;
