-- =====================================================================
-- Paketlar va AI Ustoz — qabul sinovlari (0024). Toza bazada, barcha migratsiyalardan keyin.
-- Ishga tushirish: supabase/tests/README.md (3-bo'lim)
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
do $$ declare f text; begin for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = pg_my_temp_schema() loop execute 'grant execute on function '||f||' to public'; end loop; end $$;

-- ------------------------------------------------------------------ SETUP
insert into auth.users (id, email, raw_user_meta_data) values
 ('a0000000-0000-0000-0000-00000000000a', 'aziz@test.uz', '{"full_name":"Aziz Halikov"}'),
 ('b0000000-0000-0000-0000-0000000000a1', 'ali@test.uz',  '{"full_name":"Ali (Paket 1)"}'),
 ('b0000000-0000-0000-0000-0000000000a2', 'vali@test.uz', '{"full_name":"Vali (Paket 2)"}'),
 ('b0000000-0000-0000-0000-0000000000a3', 'guli@test.uz', '{"full_name":"Guli (paketsiz)"}'),
 ('b0000000-0000-0000-0000-0000000000a4', 'sobir@test.uz','{"full_name":"Sobir (kod)"}');
update public.profiles set role = 'admin' where email = 'aziz@test.uz';
-- Sinov uchun paketlar sotuvda va test to'lovi bilan
update public.courses set sale_status = 'on_sale', is_demo = true where kind = 'package';

delete from public.ustoz_chunks;  -- 0025 namuna parchalari o'rniga aniq sinov parchalari
insert into public.ustoz_chunks (id, lesson_ref, course, topic, track, status, heading, body) values
 ('ax-1', 'ax-1', 'AX', 'stop', 'ax', 'published', 'AX stop', 'Stop bufer qoidasi'),
 ('op-1', 'op-1', 'Opsion', 'call', 'options', 'published', 'Call nima', 'Call huquq beradi'),
 ('op-draft', 'op-2', 'Opsion', 'put', 'options', 'draft', 'Put (qoralama)', 'Qoralama matn'),
 ('st-1', 'st-1', 'Stocks', 'aksiya', 'stocks', 'published', 'Aksiya nima', 'Aksiya — kompaniya ulushi'),
 ('fr-1', 'fr-1', 'Asoslar', 'risk', 'free', 'published', 'Risk asoslari', 'Bepul material');

create temp table ids as select
  (select id from public.courses where slug = 'paket-ax') p1,
  (select id from public.courses where slug = 'paket-ax-stocks-options') p2,
  (select id from public.courses where slug = 'ax-tizimi') ax,
  (select id from public.courses where slug = 'option-start') opt,
  'b0000000-0000-0000-0000-0000000000a1'::uuid ali,
  'b0000000-0000-0000-0000-0000000000a2'::uuid vali,
  'b0000000-0000-0000-0000-0000000000a3'::uuid guli,
  'b0000000-0000-0000-0000-0000000000a4'::uuid sobir,
  'a0000000-0000-0000-0000-00000000000a'::uuid aziz;
grant select on ids to public;

-- ------------------------------------------------------------------ 1. PAKET SAHIFASI
set role anon;
select pg_temp.as_user(null);
select pg_temp.ok(json_array_length(public.package_info('paket-ax')->'courses') = 1
                  and (public.package_info('paket-ax')->'courses'->0->>'slug') = 'ax-tizimi',
                  'P1. Paket 1 tarkibi: faqat AX tizimi (mehmon ham ko''radi)');
select pg_temp.ok(json_array_length(public.package_info('paket-ax-stocks-options')->'courses') = 4,
                  'P1. Paket 2 tarkibi: AX + Stocks + Options + options.uz dasturi');
select pg_temp.ok((public.package_info('paket-ax')->>'gives_optionsuz')::boolean = false
              and (public.package_info('paket-ax-stocks-options')->>'gives_optionsuz')::boolean = true,
                  'P1. options.uz huquqi faqat Paket 2 da');
select pg_temp.ok(public.package_info('ax-tizimi') is null, 'P1. Oddiy kurs paket emas');
select pg_temp.ok(not has_function_privilege('anon', 'public.ustoz_status()', 'execute')
              and not has_function_privilege('anon', 'public.ustoz_knowledge()', 'execute'),
                  'P1. Mehmon AI Ustoz funksiyalarini chaqira olmaydi');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.ustoz_tracks_for(uuid)', 'execute'),
                  'P1. Boshqa o''quvchining ruxsatini so''rab bo''lmaydi (ustoz_tracks_for yopiq)');
reset role;

-- ------------------------------------------------------------------ 2. PAKET 1 XARIDI (Ali)
set role authenticated;
select pg_temp.as_user((select ali from ids));
select pg_temp.ok((public.ustoz_status()->>'enabled')::boolean = false, 'P2. Xariddan oldin AI Ustoz yopiq');
create temp table t_a1 as select public.create_order((select p1 from ids)) j;
select pg_temp.ok((select j->>'amount_text' from t_a1) = '3 000 000 so''m', 'P2. Paket 1 narxi (shartli): 3 000 000 so''m');
select public.test_provider_pay((select (j->>'id')::uuid from t_a1), 'success');
reset role;
select pg_temp.ok((select count(*) from public.entitlements e where e.user_id = (select ali from ids) and e.parent_id is null and e.course_id = (select p1 from ids) and e.status = 'active') = 1,
                  'P2. To''lovdan keyin paket huquqi bor');
select pg_temp.ok((select count(*) = 1 and bool_and(c.expires_at = p.expires_at and c.source = 'package')
                     from public.entitlements c join public.entitlements p on p.id = c.parent_id
                    where p.user_id = (select ali from ids) and c.course_id = (select ax from ids)),
                  'P2. AX tizimi kursi farzand huquq sifatida ochildi, muddati paket bilan bir xil');
set role authenticated;
select pg_temp.as_user((select ali from ids));
select pg_temp.ok((public.ustoz_status()->'tracks')::jsonb = '["ax"]'::jsonb, 'P2. Ali ruxsati: faqat AX');
select pg_temp.ok((select bool_and(x->'course'->>'slug' <> 'paket-ax') and bool_or(x->'course'->>'slug' = 'ax-tizimi')
                     from json_array_elements(public.my_dashboard()->'courses') x)
              and json_array_length(public.my_dashboard()->'packages') = 1,
                  'P2. Kabinetda paket emas, uning kursi chiqadi; paket alohida ro''yxatda');
create temp table t_k as select public.ustoz_knowledge() j;
select pg_temp.ok((select array_agg(x->>'id' order by x->>'id') from json_array_elements((select j from t_k)) x) = array['ax-1','fr-1'],
                  'P2. Ali bilim bazasi: AX + bepul; Options va Stocks yo''q');
select pg_temp.ok((select count(*) from public.ustoz_chunks) = 0, 'P2. Bilim jadvalini to''g''ridan-to''g''ri o''qib bo''lmaydi (RLS)');

-- ------------------------------------------------------------------ 3. PAKETSIZ O'QUVCHI (Guli)
select pg_temp.as_user((select guli from ids));
select pg_temp.ok(pg_temp.raises($$select public.ustoz_knowledge()$$, 'ustoz_locked'), 'P3. Paketsiz — bilim bazasi yopiq');
select pg_temp.ok(pg_temp.raises($$select public.ustoz_sync('[]')$$, 'ustoz_locked'), 'P3. Paketsiz — jurnal yopiq');
select pg_temp.ok(pg_temp.raises($$select public.ustoz_log_ask('salom', 'bugun', true)$$, 'ustoz_locked'), 'P3. Paketsiz — savol yopiq');
select pg_temp.ok(pg_temp.raises(format('select public.create_order(%L, %L)', (select p2 from ids), 'upgrade'), 'upgrade_unavailable'),
                  'P3. Paket 1 siz Paket 2 ga o''tish taklifi yo''q');

reset role;
insert into public.entitlements (user_id, course_id, source) select (select guli from ids), (select opt from ids), 'admin';
set role authenticated;
select pg_temp.as_user((select guli from ids));
select pg_temp.ok((public.ustoz_status()->>'enabled')::boolean = false, 'P3. Paketsiz alohida olingan option kursi AI Ustozni ochmaydi');

-- ------------------------------------------------------------------ 4. PAKET 2 XARIDI (Vali)
select pg_temp.as_user((select vali from ids));
create temp table t_v as select public.create_order((select p2 from ids)) j;
select pg_temp.ok((select j->>'amount_text' from t_v) = '6 000 000 so''m', 'P4. Paket 2 narxi (shartli): 6 000 000 so''m');
select public.test_provider_pay((select (j->>'id')::uuid from t_v), 'success');
select pg_temp.ok((public.ustoz_status()->'tracks')::jsonb = '["ax","options","stocks"]'::jsonb, 'P4. Vali ruxsati: AX + Options + Stocks');
select pg_temp.ok((select array_agg(x->>'id' order by x->>'id') from json_array_elements(public.ustoz_knowledge()) x) = array['ax-1','fr-1','op-1','st-1'],
                  'P4. Vali bilim bazasi: hamma nashr etilgan parcha; qoralama chiqmaydi');
select pg_temp.ok(json_array_length(public.my_dashboard()->'courses') = 4, 'P4. Kabinetda Paket 2 ning 4 ta kursi');
select pg_temp.ok(public.my_dashboard()->'optionsuz_code' is null or json_typeof(public.my_dashboard()->'optionsuz_code') = 'null',
                  'P4. Kod moduli o''chiq — options.uz kodi berilmaydi');

-- ------------------------------------------------------------------ 5. PAKET 1 → PAKET 2 (Ali)
select pg_temp.as_user((select ali from ids));
select pg_temp.ok((public.package_info('paket-ax-stocks-options')->'upgrade'->>'available')::boolean,
                  'P5. Ali uchun paketga o''tish taklifi bor');
create temp table t_up as select public.create_order((select p2 from ids), 'upgrade') j;
create temp table t_up2 as select public.create_order((select p2 from ids), 'upgrade') j;
select pg_temp.ok((select j->>'id' from t_up) = (select j->>'id' from t_up2), 'P5. Ikki marta bosish — bitta buyurtma');
select pg_temp.ok((select j->>'amount_text' from t_up) = '3 000 000 so''m', 'P5. O''tish narxi — farq (shartli): 3 000 000 so''m');
reset role;
select pg_temp.ok((select kind = 'purchase' and upgrade_from_entitlement is not null and access_days between 364 and 365
                     from public.orders where id = (select (j->>'id')::uuid from t_up)),
                  'P5. O''tish buyurtmasi: eski paketning qolgan muddati (365 kun)');
set role authenticated;
select pg_temp.as_user((select ali from ids));
select public.test_provider_pay((select (j->>'id')::uuid from t_up), 'success');
select pg_temp.ok((public.ustoz_status()->'tracks')::jsonb = '["ax","options","stocks"]'::jsonb, 'P5. To''lovdan keyin Ali ham Options va Stocks''ga kiradi');
reset role;
select pg_temp.ok((select abs(extract(epoch from (p2e.expires_at - p1e.expires_at))) < 86400
                     from public.entitlements p1e, public.entitlements p2e
                    where p1e.user_id = (select ali from ids) and p1e.course_id = (select p1 from ids) and p1e.parent_id is null
                      and p2e.user_id = (select ali from ids) and p2e.course_id = (select p2 from ids) and p2e.parent_id is null),
                  'P5. Paket 2 muddati Paket 1 muddati bilan bir xil tugaydi');

-- ------------------------------------------------------------------ 6. REFUND — FAQAT O'SHA XARID
select public.process_payment_event('test', 'up-refund-1', (select (j->>'id')::uuid from t_up), 'refund', 300000000, 'UZS', 'x', null);
select pg_temp.ok((select bool_and(status = 'revoked') from public.entitlements
                    where user_id = (select ali from ids) and (course_id = (select p2 from ids)
                       or parent_id in (select id from public.entitlements where user_id = (select ali from ids) and course_id = (select p2 from ids)))),
                  'P6. O''tish refund qilindi — Paket 2 va uning kurslari yopildi');
set role authenticated;
select pg_temp.as_user((select ali from ids));
select pg_temp.ok((public.ustoz_status()->'tracks')::jsonb = '["ax"]'::jsonb, 'P6. Paket 1 dan kelgan AX huquqi saqlanib qoldi');

-- ------------------------------------------------------------------ 7. MUDDAT VA UZAYTIRISH (Vali)
reset role;
update public.entitlements set expires_at = now() - interval '1 day'
 where user_id = (select vali from ids) and course_id = (select p2 from ids) and parent_id is null;
select pg_temp.ok((select bool_and(expires_at < now()) from public.entitlements where user_id = (select vali from ids)),
                  'P7. Paket muddati tugadi — barcha kurslari ham tugadi');
set role authenticated;
select pg_temp.as_user((select vali from ids));
select pg_temp.ok(pg_temp.raises($$select public.ustoz_knowledge()$$, 'ustoz_locked'), 'P7. Muddat tugagach AI Ustoz yopiladi');
select pg_temp.as_user((select aziz from ids));
select public.admin_extend((select id from public.entitlements where user_id = (select vali from ids) and course_id = (select p2 from ids) and parent_id is null), 30, 'sinov');
select pg_temp.as_user((select vali from ids));
select pg_temp.ok((public.ustoz_status()->'tracks')::jsonb = '["ax","options","stocks"]'::jsonb, 'P7. Admin uzaytirdi — kurslar va AI qayta ochildi');

-- ------------------------------------------------------------------ 8. PAKET TARKIBI O'ZGARADI
reset role;
insert into public.package_courses (package_id, course_id, position)
select (select p2 from ids), id, 9 from public.courses where slug = 'optionlar-asoslari';
select pg_temp.ok(exists (select 1 from public.entitlements e join public.courses c on c.id = e.course_id
                           where e.user_id = (select vali from ids) and c.slug = 'optionlar-asoslari' and e.status = 'active'),
                  'P8. Paketga yangi kurs qo''shildi — mavjud xaridorga ham ochildi');
delete from public.package_courses where package_id = (select p2 from ids)
   and course_id = (select id from public.courses where slug = 'optionlar-asoslari');
select pg_temp.ok(not exists (select 1 from public.entitlements e join public.courses c on c.id = e.course_id
                           where e.user_id = (select vali from ids) and c.slug = 'optionlar-asoslari' and e.status = 'active'),
                  'P8. Kurs paketdan olib tashlandi — xaridorda ham yopildi');
select pg_temp.ok(pg_temp.raises(format('insert into public.package_courses (package_id, course_id) values (%L, %L)', (select p2 from ids), (select p1 from ids)), 'package_item_must_be_course'),
                  'P8. Paket ichiga paket qo''yib bo''lmaydi');
select pg_temp.ok(pg_temp.raises(format('update public.courses set kind = %L where id = %L', 'course', (select p1 from ids)), 'kind_locked'),
                  'P8. Xaridori bor paketni kursga aylantirib bo''lmaydi');

-- ------------------------------------------------------------------ 9. JURNAL (idempotent sinxron)
set role authenticated;
select pg_temp.as_user((select ali from ids));
create temp table t_s1 as select public.ustoz_sync(jsonb_build_array(
  jsonb_build_object('decision', jsonb_build_object('id', 'd-1', 'userId', (select ali from ids)::text, 'ruleVersion', 'demo-0.1'),
                     'evaluation', jsonb_build_object('breaches', jsonb_build_array(jsonb_build_object('type', 'late-entry')))))) j;
create temp table t_s2 as select public.ustoz_sync(jsonb_build_array(
  jsonb_build_object('decision', jsonb_build_object('id', 'd-1', 'userId', (select ali from ids)::text), 'evaluation', '{"breaches":[]}'::jsonb),
  jsonb_build_object('decision', jsonb_build_object('id', 'd-2', 'userId', (select ali from ids)::text), 'evaluation', '{"breaches":[]}'::jsonb),
  jsonb_build_object('decision', jsonb_build_object('id', 'd-x', 'userId', (select vali from ids)::text), 'evaluation', '{"breaches":[]}'::jsonb))) j;
select pg_temp.ok((select (j->>'saved')::int = 1 from t_s1) and (select (j->>'saved')::int = 1 and (j->>'duplicates')::int = 1
                    and (j->>'rejected')::int = 1 and json_array_length(j->'journal') = 2 from t_s2),
                  'P9. Takroriy qaror yozilmaydi, boshqa o''quvchi nomidan yozib bo''lmaydi');
select pg_temp.ok((select count(*) from public.ustoz_decisions) = 0, 'P9. Jurnal jadvalini to''g''ridan-to''g''ri o''qib bo''lmaydi (RLS)');

-- ------------------------------------------------------------------ 10. SAVDO HISOBI
select pg_temp.ok((public.ustoz_account_put('{"trades":[{"id":"mt5-1"}],"rules":{"riskPct":1}}')->>'trades')::int = 1, 'P10. Hisob saqlandi');
select pg_temp.ok((public.ustoz_account_get()->'rules'->>'riskPct') = '1', 'P10. Saqlangan hisob qaytadi');
select pg_temp.ok(pg_temp.raises($$select public.ustoz_account_put('{"trades":"x"}')$$, 'bad_account'), 'P10. Noto''g''ri shakl rad etiladi');
select pg_temp.as_user((select vali from ids));
select pg_temp.ok((public.ustoz_account_get()->'trades')::jsonb = '[]'::jsonb, 'P10. Boshqa o''quvchi Ali hisobini ko''rmaydi');

-- ------------------------------------------------------------------ 11. SAVOL VA MUALLIF NAVBATI
select pg_temp.ok((public.ustoz_log_ask('Ethereum staking qancha?', 'bugun', false)->>'queued')::boolean, 'P11. Manbasiz savol navbatga tushdi');
select public.ustoz_log_ask('Stop qayerda?', 'bugun', true, 'ax-1');
select pg_temp.ok(pg_temp.raises($$select public.admin_ustoz_overview()$$, ''), 'P11. O''quvchi admin hisobotini ko''rmaydi');
select pg_temp.as_user((select aziz from ids));
create temp table t_ov as select public.admin_ustoz_overview() j;
select pg_temp.ok((select json_array_length(j->'queue') = 1 and (j->'queue'->0->>'question') = 'Ethereum staking qancha?'
                      and (j->'struggles'->>'late-entry')::int = 1 and (j->>'asks_7d')::int = 2 from t_ov),
                  'P11. Admin: navbat, xatolar statistikasi, savollar soni');

select pg_temp.ok((select json_array_length(j->'packages') = 2 and json_array_length(j->'knowledge') >= 1 and (j->>'not_found_7d')::int = 1 from t_ov),
                  'P11. Admin: paketlar va bilim bazasi soni');
select public.admin_ustoz_queue_set((select (j->'queue'->0->>'id')::uuid from t_ov), 'answered');
select pg_temp.ok(json_array_length(public.admin_ustoz_overview()->'queue') = 0, 'P11. Admin savolni «javob berildi» qildi — navbatdan chiqdi');
select pg_temp.as_user((select vali from ids));
select pg_temp.ok(pg_temp.raises(format('select public.admin_ustoz_queue_set(%L, %L)', gen_random_uuid(), 'answered'), ''), 'P11. O''quvchi navbatni o''zgartira olmaydi');

-- ------------------------------------------------------------------ 12. options.uz KODLARI
reset role;
update public.app_settings set optionsuz_codes_enabled = true;
set role authenticated;
select pg_temp.as_user((select aziz from ids));
select pg_temp.ok((public.admin_optionsuz_import(array['opt-aaaa-1111', 'OPT-AAAA-1111', ' '], 'Pro', 12, 'sinov')->>'added')::int = 1,
                  'P12. Kodlar yuklandi (takror va bo''sh qatorlar tashlandi)');
select pg_temp.as_user((select sobir from ids));
create temp table t_sb as select public.create_order((select p2 from ids)) j;
select public.test_provider_pay((select (j->>'id')::uuid from t_sb), 'success');
select pg_temp.ok((public.my_dashboard()->'optionsuz_code'->>'code') = 'OPT-AAAA-1111', 'P12. Paket 2 xaridoriga options.uz kodi berildi');
select pg_temp.as_user((select ali from ids));
create temp table t_up3 as select public.create_order((select p2 from ids), 'upgrade') j;
select public.test_provider_pay((select (j->>'id')::uuid from t_up3), 'success');
reset role;
select pg_temp.ok(exists (select 1 from public.audit_log where action = 'optionsuz_codes_empty'), 'P12. Kodlar tugadi — admin uchun yozuv qoldi');
select pg_temp.ok((select count(*) from public.optionsuz_codes where assigned_to = (select ali from ids)) = 0
              and not exists (select 1 from public.optionsuz_codes c join public.entitlements e on e.id = c.assigned_entitlement where e.course_id = (select p1 from ids)),
                  'P12. Paket 1 ga hech qachon kod berilmaydi');

-- ------------------------------------------------------------------ NATIJA
reset role;
select count(*) filter (where ok) as ok, count(*) filter (where not ok) as fail from pg_temp_results;
select name from pg_temp_results where not ok;
