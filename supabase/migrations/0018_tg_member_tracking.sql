-- ahalikov.uz — 0018: kanal/guruhdan o'zi chiqib ketganlarni kuzatish
-- Oldin: o'quvchi o'zi chiqib ketsa, tizim uni hali ham "a'zo" deb bilardi va kabinetda qayta qo'shilish tugmasi chiqmasdi.
-- Endi: chat_member yangilanishlari orqali chiqish/qo'shilish holati real vaqtda yangilanadi.

create or replace function public.tg_member_update(p_cm jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_chat bigint := (p_cm->'chat'->>'id')::bigint;
  v_tg bigint := (p_cm->'new_chat_member'->'user'->>'id')::bigint;
  v_status text := p_cm->'new_chat_member'->>'status';
  v_uid uuid;
begin
  if coalesce((p_cm->'new_chat_member'->'user'->>'is_bot')::boolean, false) then return; end if;
  if v_status in ('left', 'kicked') then
    update public.tg_members set status = 'removed', removed_at = now()
     where chat_id = v_chat and tg_user_id = v_tg and status = 'joined';
  elsif v_status in ('member', 'administrator', 'restricted') then
    select id into v_uid from public.profiles where telegram_id = v_tg;
    if v_uid is not null then
      insert into public.tg_members (chat_id, tg_user_id, user_id) values (v_chat, v_tg, v_uid)
      on conflict (chat_id, tg_user_id) do update set user_id = excluded.user_id, status = 'joined', joined_at = now(), removed_at = null;
    end if;
  end if;
end $$;

-- tg_handle: chat_member qo'shildi (qolgan qismi 0015 bilan bir xil)
do $$
declare v_src text;
begin
  select pg_get_functiondef('public.tg_handle(jsonb)'::regprocedure) into v_src;
  if position('chat_member_tracking' in v_src) = 0 then
    v_src := replace(v_src,
      E'  if p_update ? ''chat_join_request'' then',
      E'  if p_update ? ''chat_member'' then   -- chat_member_tracking\n    perform public.tg_member_update(p_update->''chat_member'');\n    return;\n  end if;\n\n  if p_update ? ''chat_join_request'' then');
    execute v_src;
  end if;
end $$;

-- tg_poll: chat_member yangilanishlarini ham so'raymiz
do $$
declare v_src text;
begin
  select pg_get_functiondef('public.tg_poll()'::regprocedure) into v_src;
  if position('''chat_member''' in v_src) = 0 then
    v_src := replace(v_src, $r$'chat_join_request', 'my_chat_member'$r$, $r$'chat_join_request', 'my_chat_member', 'chat_member'$r$);
    execute v_src;
  end if;
end $$;

revoke execute on function public.tg_member_update(jsonb) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke execute on function public.tg_member_update(jsonb) from anon, authenticated';
  end if;
end $$;
