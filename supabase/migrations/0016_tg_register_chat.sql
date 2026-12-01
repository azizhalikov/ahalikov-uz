-- ahalikov.uz — 0016: chatni ID bo'yicha qo'lda ro'yxatga olish
-- Bot token qo'yilishidan oldin admin qilingan chatlar haqida Telegram xabar saqlamaydi —
-- shuning uchun chat holatini getChat + getChatMember orqali o'zimiz so'rab olamiz.

create or replace function public.tg_register_chat(p_chat bigint)
returns json language plpgsql security definer set search_path = public as $$
declare v_chat jsonb; v_me jsonb; v_mem jsonb; v_status text;
begin
  v_chat := public.tg_api('getChat', jsonb_build_object('chat_id', p_chat));
  if not coalesce((v_chat->>'ok')::boolean, false) then
    return json_build_object('ok', false, 'error', coalesce(v_chat->>'description', 'getChat failed'));
  end if;
  v_me := public.tg_api('getMe');
  v_mem := public.tg_api('getChatMember', jsonb_build_object('chat_id', p_chat, 'user_id', (v_me->'result'->>'id')::bigint));
  v_status := v_mem->'result'->>'status';
  insert into public.tg_chats (chat_id, title, type, username, is_forum, bot_status, can_invite, updated_at)
  values (p_chat, v_chat->'result'->>'title', v_chat->'result'->>'type', v_chat->'result'->>'username',
          coalesce((v_chat->'result'->>'is_forum')::boolean, false), v_status,
          coalesce((v_mem->'result'->>'can_invite_users')::boolean, v_status = 'creator'), now())
  on conflict (chat_id) do update set title = excluded.title, type = excluded.type, username = excluded.username,
    is_forum = excluded.is_forum, bot_status = excluded.bot_status, can_invite = excluded.can_invite, updated_at = now();
  return json_build_object('ok', true, 'title', v_chat->'result'->>'title', 'type', v_chat->'result'->>'type',
                           'is_forum', coalesce((v_chat->'result'->>'is_forum')::boolean, false), 'bot_status', v_status,
                           'can_invite', (v_mem->'result'->>'can_invite_users')::boolean,
                           'can_manage_topics', (v_mem->'result'->>'can_manage_topics')::boolean);
end $$;

create or replace function public.admin_tg_add_chat(p_chat bigint)
returns json language plpgsql security definer set search_path = public as $$
begin
  perform public.require_admin();
  return public.tg_register_chat(p_chat);
end $$;

revoke execute on function public.tg_register_chat(bigint) from public;
revoke execute on function public.admin_tg_add_chat(bigint) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'revoke execute on function public.tg_register_chat(bigint) from anon, authenticated';
    execute 'revoke execute on function public.admin_tg_add_chat(bigint) from anon';
    execute 'grant execute on function public.admin_tg_add_chat(bigint) to authenticated';
  end if;
end $$;
