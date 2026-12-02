-- ahalikov.uz — 0020: Telegram (bot, kanal, guruh, mentor) — faqat to'lov qilgan o'quvchilar uchun
-- Qolgan barcha murojaatlar umumiy aloqa akkauntiga: @azcapital_info

alter table public.app_settings add column if not exists contact_url text not null default 'https://t.me/azcapital_info';
update public.app_settings set support_url = 'https://t.me/azcapital_info' where id = 1;

-- To'lov qilgan (yoki admin bergan) faol pullik kursi bormi. Bepul kurs ("free") hisobga olinmaydi.
create or replace function public.tg_eligible(p_uid uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_uid is not null and (
    exists (select 1 from public.profiles p where p.id = p_uid and p.role = 'admin')
    or exists (select 1 from public.entitlements e join public.courses c on c.id = e.course_id
                where e.user_id = p_uid and e.status = 'active' and e.source <> 'free'
                  and (e.expires_at is null or e.expires_at > now())
                  and (c.price_minor > 0 or c.tg_channel_id is not null or c.tg_group_id is not null)));
$$;

create or replace function public.tg_contact_text()
returns text language sql stable security definer set search_path = public as $$
  select 'Savollaringiz bo''lsa, menejerimizga yozing: @' ||
         coalesce(nullif(regexp_replace(coalesce((select contact_url from public.app_settings where id = 1), ''), '^.*t\.me/', ''), ''), 'azcapital_info');
$$;

-- Kabinet: holat + eligible
create or replace function public.tg_status()
returns json language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_p public.profiles; v_s public.app_settings;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  select * into v_p from public.profiles where id = v_uid;
  select * into v_s from public.app_settings where id = 1;
  return json_build_object(
    'bot', v_s.tg_bot_username,
    'eligible', public.tg_eligible(v_uid),
    'contact_url', v_s.contact_url,
    'linked', v_p.telegram_id is not null,
    'username', v_p.telegram_username,
    'chats', (select coalesce(json_agg(json_build_object(
                'course', u.course_title, 'kind', u.kind, 'title', t.title, 'link', t.invite_link,
                'joined', exists (select 1 from public.tg_members m where m.chat_id = u.chat_id
                                    and m.tg_user_id = v_p.telegram_id and m.status = 'joined'))), '[]'::json)
              from public.tg_user_chats(v_uid) u left join public.tg_chats t on t.chat_id = u.chat_id)
  );
end $$;

-- Kabinet: bog'lash havolasi — faqat to'lov qilganlarga
create or replace function public.tg_link_start()
returns json language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := auth.uid(); v_bot text; v_tok text;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  if not public.tg_eligible(v_uid) then raise exception 'tg_not_eligible'; end if;
  select tg_bot_username into v_bot from public.app_settings where id = 1;
  if v_bot is null then raise exception 'tg_not_configured'; end if;
  if (select count(*) from public.tg_link_tokens where user_id = v_uid and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'too_many_requests';
  end if;
  v_tok := translate(encode(extensions.gen_random_bytes(18), 'base64'), '+/=', '-_');
  insert into public.tg_link_tokens (token, user_id) values (v_tok, v_uid);
  return json_build_object('url', 'https://t.me/' || v_bot || '?start=' || v_tok);
end $$;

-- Bot ichidagi tekshiruvlar (0015 funksiyalariga aniq joylarga qo'shiladi)
do $$
declare v_src text; v_new text;
begin
  -- 1) tg_link: kod to'g'ri bo'lsa ham, to'lov qilmagan profil ulanmaydi
  select pg_get_functiondef('public.tg_link(text,jsonb)'::regprocedure) into v_src;
  if position('tg_eligible' in v_src) = 0 then
    v_new := replace(v_src,
      E'  update public.tg_link_tokens set used_at = now() where token = p_token;',
      E'  update public.tg_link_tokens set used_at = now() where token = p_token;\n' ||
      E'  if not public.tg_eligible(v_tok.user_id) then\n' ||
      E'    perform public.tg_send(v_tg, ''Telegram orqali ulanish faqat kurs xaridorlari uchun.'' || E''\\n\\n'' || public.tg_contact_text());\n' ||
      E'    return;\n  end if;');
    if v_new = v_src then raise exception 'tg_link patch failed'; end if;
    execute v_new;
  end if;

  -- 2) tg_support_in: mentor bilan yozishma faqat to'lov qilganlarga
  select pg_get_functiondef('public.tg_support_in(jsonb)'::regprocedure) into v_src;
  if position('tg_eligible' in v_src) = 0 then
    v_new := replace(v_src,
      E'  select * into v_p from public.profiles where telegram_id = v_tg;',
      E'  select * into v_p from public.profiles where telegram_id = v_tg;\n' ||
      E'  if not public.tg_eligible(v_p.id) then\n' ||
      E'    perform public.tg_send(v_tg, ''Bu bot orqali mentor bilan aloqa faqat kurs o''''quvchilari uchun.'' || E''\\n\\n'' || public.tg_contact_text());\n' ||
      E'    return;\n  end if;');
    if v_new = v_src then raise exception 'tg_support_in patch failed'; end if;
    execute v_new;
  end if;

  -- 3) /start salomlashuvi va /start yordam — kimligiga qarab
  select pg_get_functiondef('public.tg_handle(jsonb)'::regprocedure) into v_src;
  if position('tg_contact_text' in v_src) = 0 then
    v_new := replace(v_src,
      E'    elsif v_arg = ''yordam'' then\n      perform public.tg_send(v_tg, ''Savolingizni shu yerga yozing — matn, rasm yoki ovozli xabar. Jamoamiz javobi shu chatga keladi.'');\n    else\n      perform public.tg_send(v_tg,',
      E'    elsif not public.tg_eligible((select id from public.profiles where telegram_id = v_tg)) then\n' ||
      E'      perform public.tg_send(v_tg,\n' ||
      E'        ''Assalomu alaykum! Men <b>Aziz Halikov</b> ta''''lim platformasining botiman.'' || E''\\n\\n'' ||\n' ||
      E'        ''Bot kurs xaridorlari uchun: kurs kanali, o''''quvchilar guruhi va mentor bilan aloqa. Kursni sotib olgach, saytdagi kabinetingizdan <b>«Telegramni ulash»</b> tugmasini bosing.'' || E''\\n\\n'' ||\n' ||
      E'        public.tg_contact_text(), public.tg_site_button(''Kurslarni ko''''rish'', ''/#kurslar''));\n' ||
      E'    elsif v_arg = ''yordam'' then\n      perform public.tg_send(v_tg, ''Savolingizni shu yerga yozing — matn, rasm yoki ovozli xabar. Jamoamiz javobi shu chatga keladi.'');\n    else\n      perform public.tg_send(v_tg,');
    if v_new = v_src then raise exception 'tg_handle patch failed'; end if;
    execute v_new;
  end if;
end $$;

-- Bot tavsifi
do $$ begin
  if public.tg_token() is not null then
    perform public.tg_api('setMyDescription', jsonb_build_object('description',
      'Aziz Halikov ta''lim platformasi (ahalikov.uz) rasmiy boti — kurs xaridorlari uchun.' || E'\n\n' ||
      '📢 Kurs kanali va o''quvchilar guruhi' || E'\n' ||
      '💬 Mentor bilan to''g''ridan-to''g''ri aloqa' || E'\n\n' ||
      'Kurs haqida savollar: @azcapital_info'));
  end if;
end $$;

revoke execute on function public.tg_eligible(uuid) from public;
revoke execute on function public.tg_contact_text() from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke execute on function public.tg_eligible(uuid) from anon, authenticated';
    execute 'revoke execute on function public.tg_contact_text() from anon, authenticated';
  end if;
end $$;
