-- ahalikov.uz — 0019: admin panelda o'quvchining Telegram holati va uni uzish

create or replace function public.admin_tg_user(p_uid uuid)
returns json language plpgsql security definer set search_path = public as $$
declare v_p public.profiles;
begin
  perform public.require_admin();
  select * into v_p from public.profiles where id = p_uid;
  return json_build_object(
    'telegram_id', v_p.telegram_id, 'username', v_p.telegram_username,
    'chats', (select coalesce(json_agg(json_build_object('title', coalesce(t.title, m.chat_id::text), 'type', t.type,
                                                         'status', m.status, 'joined_at', m.joined_at, 'removed_at', m.removed_at)
                                       order by m.joined_at desc), '[]'::json)
                from public.tg_members m left join public.tg_chats t on t.chat_id = m.chat_id
               where m.user_id = p_uid or (v_p.telegram_id is not null and m.tg_user_id = v_p.telegram_id)),
    'has_topic', exists (select 1 from public.tg_topics where tg_user_id = v_p.telegram_id)
  );
end $$;

-- Telegramni profildan uzish: keyingi daqiqada bot uni barcha kurs chatlaridan chiqaradi
create or replace function public.admin_tg_unlink(p_uid uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_admin();
  update public.profiles set telegram_id = null where id = p_uid;
end $$;

revoke execute on function public.admin_tg_user(uuid) from public;
revoke execute on function public.admin_tg_unlink(uuid) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    execute 'revoke execute on function public.admin_tg_user(uuid) from anon';
    execute 'revoke execute on function public.admin_tg_unlink(uuid) from anon';
    execute 'grant execute on function public.admin_tg_user(uuid) to authenticated';
    execute 'grant execute on function public.admin_tg_unlink(uuid) to authenticated';
  end if;
end $$;
