-- ahalikov.uz — 0015: Telegram bot integratsiyasi
--
-- Nima qiladi:
--   1. O'quvchi saytdagi kabinetdan "Telegramni ulash" bosadi → bot (/start <kod>) Telegram akkauntini profilga bog'laydi.
--   2. Kurs kanali va guruhi "qo'shilish so'rovi" rejimidagi havola bilan ochiladi: bot har bir so'rovni tekshiradi —
--      profil bog'langan va kurs to'langan bo'lsa qabul qiladi, aks holda kutib turadi va saytga yo'naltiradi.
--   3. Kirish muddati tugasa yoki bekor qilinsa — bot o'quvchini kanal va guruhdan chiqaradi.
--   4. Yordam: o'quvchi botga yozadi → admin guruhda (Topics) unga alohida mavzu ochiladi → mavzuda yozilgan javob
--      o'quvchiga bot orqali boradi. Shaxsiy raqam ochilmaydi, bir nechta mentor javob bera oladi.
--
-- Tuzilishi: bot alohida serversiz ishlaydi — pg_cron har 5 soniyada getUpdates orqali yangilanishlarni oladi
-- (public.tg_poll), Telegram API'ga sinxron `http` kengaytmasi bilan murojaat qilinadi (public.tg_api).
-- Bot tokeni faqat Vault'da: nomi `telegram_bot_token`. Token bo'lmasa bot jim turadi, hech narsa buzilmaydi.

create extension if not exists http with schema extensions;

-- ---------------------------------------------------------------------
-- 1. JADVALLAR
-- ---------------------------------------------------------------------
alter table public.app_settings add column if not exists tg_bot_username  text;
alter table public.app_settings add column if not exists tg_admin_chat_id bigint;     -- yordam guruhi (Topics yoqilgan)
alter table public.app_settings add column if not exists tg_update_offset bigint not null default 0;
alter table public.app_settings add column if not exists tg_last_poll_at  timestamptz;
alter table public.app_settings add column if not exists tg_last_error    text;

alter table public.courses add column if not exists tg_channel_id bigint;
alter table public.courses add column if not exists tg_group_id   bigint;

-- Bot admin qilingan chatlar (bot o'zi yozib boradi — admin panelda tanlash ro'yxati)
create table if not exists public.tg_chats (
  chat_id      bigint primary key,
  title        text,
  type         text,                 -- channel | supergroup | group
  username     text,
  is_forum     boolean not null default false,
  bot_status   text,                 -- administrator | member | left | kicked
  can_invite   boolean not null default false,
  invite_link  text,                 -- "qo'shilish so'rovi" rejimidagi doimiy havola
  updated_at   timestamptz not null default now()
);

-- Saytdan botga bog'lash uchun bir martalik kodlar
create table if not exists public.tg_link_tokens (
  token       text primary key,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null default now() + interval '30 minutes',
  used_at     timestamptz
);
create index if not exists tg_link_tokens_user_idx on public.tg_link_tokens(user_id);

-- Bot qabul qilgan a'zolar (muddat tugaganda chiqarish uchun)
create table if not exists public.tg_members (
  chat_id     bigint not null,
  tg_user_id  bigint not null,
  user_id     uuid references public.profiles(id) on delete set null,
  status      text not null default 'joined' check (status in ('joined','removed')),
  joined_at   timestamptz not null default now(),
  removed_at  timestamptz,
  primary key (chat_id, tg_user_id)
);

-- Hali bog'lanmagan akkauntdan kelgan qo'shilish so'rovlari (bog'langach avtomatik ko'rib chiqiladi)
create table if not exists public.tg_join_pending (
  chat_id       bigint not null,
  tg_user_id    bigint not null,
  user_chat_id  bigint,
  requested_at  timestamptz not null default now(),
  primary key (chat_id, tg_user_id)
);

-- Yordam: o'quvchi ↔ admin guruhdagi mavzu
create table if not exists public.tg_topics (
  tg_user_id  bigint primary key,
  thread_id   bigint not null unique,
  user_id     uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now()
);

-- Kurs ochilgani haqida xabar yuborilgan huquqlar
create table if not exists public.tg_notified (
  entitlement_id uuid primary key references public.entitlements(id) on delete cascade,
  sent_at        timestamptz not null default now()
);

-- Xatolar jurnali (oxirgilari admin panelda)
create table if not exists public.tg_log (
  id      bigserial primary key,
  at      timestamptz not null default now(),
  method  text,
  detail  text
);

alter table public.tg_chats        enable row level security;
alter table public.tg_link_tokens  enable row level security;
alter table public.tg_members      enable row level security;
alter table public.tg_join_pending enable row level security;
alter table public.tg_topics       enable row level security;
alter table public.tg_notified     enable row level security;
alter table public.tg_log          enable row level security;
-- Siyosat yo'q: faqat security definer funksiyalar orqali. Admin panel uchun o'qish:
drop policy if exists tg_chats_admin on public.tg_chats;
create policy tg_chats_admin on public.tg_chats for select to authenticated using (public.is_admin());
drop policy if exists tg_log_admin on public.tg_log;
create policy tg_log_admin on public.tg_log for select to authenticated using (public.is_admin());

-- ---------------------------------------------------------------------
-- 2. TELEGRAM API
-- ---------------------------------------------------------------------
create or replace function public.tg_token()
returns text language sql stable security definer set search_path = public as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'telegram_bot_token' order by updated_at desc limit 1;
$$;

-- Telegram Bot API chaqiruvi. Xato bo'lsa exception emas — {"ok":false,...} qaytaradi va jurnalga yozadi.
create or replace function public.tg_api(p_method text, p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_token text := public.tg_token(); v_res extensions.http_response; v jsonb;
begin
  if v_token is null then return jsonb_build_object('ok', false, 'description', 'tg_not_configured'); end if;
  begin
    v_res := extensions.http((
      'POST', 'https://api.telegram.org/bot' || v_token || '/' || p_method,
      null, 'application/json', p_payload::text)::extensions.http_request);
    v := v_res.content::jsonb;
  exception when others then
    v := jsonb_build_object('ok', false, 'description', 'http: ' || sqlerrm);
  end;
  if coalesce((v->>'ok')::boolean, false) is false then
    insert into public.tg_log (method, detail) values (p_method, left(coalesce(v->>'description', v::text), 500));
  end if;
  return v;
end $$;

create or replace function public.tg_send(p_chat bigint, p_text text, p_extra jsonb default '{}'::jsonb)
returns jsonb language sql security definer set search_path = public as $$
  select public.tg_api('sendMessage', jsonb_build_object('chat_id', p_chat, 'text', p_text, 'parse_mode', 'HTML',
                                                         'link_preview_options', jsonb_build_object('is_disabled', true)) || p_extra);
$$;

-- URL tugmalar: [[{"text":..,"url":..}], ...]
create or replace function public.tg_buttons(p_rows jsonb)
returns jsonb language sql immutable as $$
  select jsonb_build_object('reply_markup', jsonb_build_object('inline_keyboard', p_rows));
$$;

-- ---------------------------------------------------------------------
-- 3. KIMGA QAYSI CHAT OCHIQ
-- ---------------------------------------------------------------------
-- Foydalanuvchiga hozir ochiq bo'lgan kurs chatlari
create or replace function public.tg_user_chats(p_uid uuid)
returns table (chat_id bigint, kind text, course_id uuid, course_title text)
language sql stable security definer set search_path = public as $$
  select x.chat_id, x.kind, c.id, c.title
    from public.courses c
    cross join lateral (values (c.tg_channel_id, 'channel'), (c.tg_group_id, 'group')) x(chat_id, kind)
   where x.chat_id is not null
     and (exists (select 1 from public.profiles p where p.id = p_uid and p.role = 'admin')
          or (public.active_entitlement(p_uid, c.id)).id is not null)
   order by c.sort, c.title, x.kind;
$$;

create or replace function public.tg_allowed(p_uid uuid, p_chat bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select p_uid is not null and exists (select 1 from public.tg_user_chats(p_uid) u where u.chat_id = p_chat);
$$;

-- Kanal/guruh uchun "qo'shilish so'rovi" havolasi (bir marta yaratiladi)
create or replace function public.tg_chat_link(p_chat bigint)
returns text language plpgsql security definer set search_path = public as $$
declare v_link text; v jsonb;
begin
  select invite_link into v_link from public.tg_chats where chat_id = p_chat;
  if v_link is not null then return v_link; end if;
  v := public.tg_api('createChatInviteLink', jsonb_build_object('chat_id', p_chat, 'name', 'ahalikov.uz', 'creates_join_request', true));
  v_link := v->'result'->>'invite_link';
  if v_link is not null then
    insert into public.tg_chats (chat_id, invite_link) values (p_chat, v_link)
    on conflict (chat_id) do update set invite_link = excluded.invite_link, updated_at = now();
  end if;
  return v_link;
end $$;

-- Ochiq chatlar uchun tugmalar ro'yxati
create or replace function public.tg_invite_buttons(p_uid uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; v_rows jsonb := '[]'::jsonb; v_link text;
begin
  for r in select distinct on (u.chat_id) u.chat_id, u.kind, u.course_title from public.tg_user_chats(p_uid) u
            where not exists (select 1 from public.tg_members m join public.profiles p on p.id = p_uid
                               where m.chat_id = u.chat_id and m.tg_user_id = p.telegram_id and m.status = 'joined') loop
    v_link := public.tg_chat_link(r.chat_id);
    if v_link is not null then
      v_rows := v_rows || jsonb_build_array(jsonb_build_array(jsonb_build_object(
        'text', case when r.kind = 'channel' then '📢 ' else '💬 ' end || r.course_title
                || case when r.kind = 'channel' then ' — kanal' else ' — guruh' end,
        'url', v_link)));
    end if;
  end loop;
  return v_rows;
end $$;

-- Foydalanuvchiga kanal/guruh havolalarini yuborish
create or replace function public.tg_send_invites(p_uid uuid, p_intro text default null)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_tg bigint; v_rows jsonb;
begin
  select telegram_id into v_tg from public.profiles where id = p_uid;
  if v_tg is null then return false; end if;
  v_rows := public.tg_invite_buttons(p_uid);
  if jsonb_array_length(v_rows) = 0 then return false; end if;
  perform public.tg_send(v_tg, coalesce(p_intro, 'Kurs kanali va guruhiga qo''shiling 👇') ||
    E'\n\n<i>Tugmani bosib, «Qo''shilish so''rovi»ni yuboring — bot uni darhol tasdiqlaydi.</i>', public.tg_buttons(v_rows));
  return true;
end $$;

-- ---------------------------------------------------------------------
-- 4. YANGILANISHLARNI QAYTA ISHLASH
-- ---------------------------------------------------------------------
create or replace function public.tg_site_button(p_text text, p_path text)
returns jsonb language sql stable security definer set search_path = public as $$
  select public.tg_buttons(jsonb_build_array(jsonb_build_array(jsonb_build_object(
    'text', p_text, 'url', rtrim((select site_url from public.app_settings where id = 1), '/') || p_path))));
$$;

-- Qo'shilish so'rovini ko'rib chiqish (true — qabul qilindi)
create or replace function public.tg_review_join(p_chat bigint, p_tg bigint, p_user_chat bigint)
returns boolean language plpgsql security definer set search_path = public as $$
declare v_uid uuid; v jsonb;
begin
  select id into v_uid from public.profiles where telegram_id = p_tg;
  if public.tg_allowed(v_uid, p_chat) then
    v := public.tg_api('approveChatJoinRequest', jsonb_build_object('chat_id', p_chat, 'user_id', p_tg));
    delete from public.tg_join_pending where chat_id = p_chat and tg_user_id = p_tg;
    if coalesce((v->>'ok')::boolean, false) or v->>'description' ilike '%USER_ALREADY_PARTICIPANT%' then
      insert into public.tg_members (chat_id, tg_user_id, user_id) values (p_chat, p_tg, v_uid)
      on conflict (chat_id, tg_user_id) do update set user_id = excluded.user_id, status = 'joined', joined_at = now(), removed_at = null;
      return true;
    end if;
    return false;
  end if;

  if v_uid is not null then
    -- Akkaunt bog'langan, lekin bu kurs ochiq emas
    perform public.tg_api('declineChatJoinRequest', jsonb_build_object('chat_id', p_chat, 'user_id', p_tg));
    delete from public.tg_join_pending where chat_id = p_chat and tg_user_id = p_tg;
    perform public.tg_send(coalesce(p_user_chat, p_tg),
      'Bu kanal/guruh faqat kurs o''quvchilari uchun. Kursga yozilgach, qaytadan qo''shilish so''rovini yuboring.',
      public.tg_site_button('Kurslarni ko''rish', '/#kurslar'));
    return false;
  end if;

  -- Akkaunt hali bog'lanmagan: so'rovni kutishga qo'yamiz va saytga yo'naltiramiz
  insert into public.tg_join_pending (chat_id, tg_user_id, user_chat_id) values (p_chat, p_tg, p_user_chat)
  on conflict (chat_id, tg_user_id) do update set user_chat_id = excluded.user_chat_id, requested_at = now();
  perform public.tg_send(coalesce(p_user_chat, p_tg),
    'Assalomu alaykum! Qo''shilish so''rovingiz qabul qilindi ✅' || E'\n\n' ||
    'Tasdiqlash uchun Telegram akkauntingizni saytdagi profilingizga ulang: kabinetda <b>«Telegramni ulash»</b> tugmasini bosing. ' ||
    'Ulangan zahoti so''rovingiz avtomatik tasdiqlanadi.',
    public.tg_site_button('Kabinetni ochish', '/kabinet/'));
  return false;
end $$;

-- /start <kod>: akkauntni bog'lash
create or replace function public.tg_link(p_token text, p_from jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_tok public.tg_link_tokens; v_tg bigint := (p_from->>'id')::bigint; v_name text; r record; v_sent boolean;
begin
  select * into v_tok from public.tg_link_tokens where token = p_token for update;
  if v_tok.token is null or v_tok.used_at is not null or v_tok.expires_at < now() then
    perform public.tg_send(v_tg, 'Bu havolaning muddati tugagan yoki u allaqachon ishlatilgan. Kabinetdan <b>«Telegramni ulash»</b> tugmasini qaytadan bosing.',
                           public.tg_site_button('Kabinetni ochish', '/kabinet/'));
    return;
  end if;
  update public.tg_link_tokens set used_at = now() where token = p_token;
  -- Bu Telegram akkaunt boshqa profilga ulangan bo'lsa — ko'chiramiz
  update public.profiles set telegram_id = null where telegram_id = v_tg and id <> v_tok.user_id;
  update public.profiles set telegram_id = v_tg,
         telegram_username = coalesce(nullif(left(p_from->>'username', 64), ''), telegram_username)
   where id = v_tok.user_id
  returning coalesce(nullif(full_name, ''), split_part(email, '@', 1)) into v_name;
  update public.tg_topics set user_id = v_tok.user_id where tg_user_id = v_tg;

  -- Kutib turgan qo'shilish so'rovlari
  for r in select * from public.tg_join_pending where tg_user_id = v_tg loop
    perform public.tg_review_join(r.chat_id, r.tg_user_id, r.user_chat_id);
  end loop;

  v_sent := public.tg_send_invites(v_tok.user_id,
    '✅ <b>Telegram ulandi</b>, ' || public.html_esc(v_name) || '!' || E'\n\n' || 'Kurs kanali va guruhiga qo''shiling 👇');
  if not v_sent then
    perform public.tg_send(v_tg, '✅ <b>Telegram ulandi</b>, ' || public.html_esc(v_name) || '!' || E'\n\n' ||
      'Kursga yozilganingizda kanal va guruh havolalari shu yerga keladi. Savolingiz bo''lsa — shu chatga yozing, jamoamiz javob beradi.');
  end if;
  -- Ulanishdan oldingi huquqlar uchun alohida "kurs ochildi" xabari yuborilmasin
  insert into public.tg_notified (entitlement_id)
  select e.id from public.entitlements e where e.user_id = v_tok.user_id and e.status = 'active'
  on conflict do nothing;
end $$;

-- Yordam: o'quvchi xabarini admin guruhdagi mavzusiga ko'chirish
create or replace function public.tg_support_in(p_msg jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_admin bigint := (select tg_admin_chat_id from public.app_settings where id = 1);
  v_from jsonb := p_msg->'from'; v_tg bigint := (p_msg->'from'->>'id')::bigint;
  v_thread bigint; v_new boolean := false; v jsonb; v_p public.profiles; v_name text; v_courses text;
begin
  if v_admin is null then
    perform public.tg_send(v_tg, 'Savolingizni to''g''ridan-to''g''ri yozing: ' ||
      public.html_esc(coalesce((select support_url from public.app_settings where id = 1), 'https://t.me/azizhalikov')));
    return;
  end if;
  select * into v_p from public.profiles where telegram_id = v_tg;
  select thread_id into v_thread from public.tg_topics where tg_user_id = v_tg;

  for i in 1..2 loop
    if v_thread is null then
      v_name := coalesce(nullif(v_p.full_name, ''), nullif(trim(concat_ws(' ', v_from->>'first_name', v_from->>'last_name')), ''), 'O''quvchi');
      v := public.tg_api('createForumTopic', jsonb_build_object('chat_id', v_admin, 'name', left(v_name ||
             coalesce(' · @' || (v_from->>'username'), ''), 128)));
      v_thread := (v->'result'->>'message_thread_id')::bigint;
      if v_thread is null then
        perform public.tg_send(v_tg, 'Kechirasiz, xabarni hozir yetkazib bo''lmadi. Birozdan keyin qayta yozing.');
        return;
      end if;
      insert into public.tg_topics (tg_user_id, thread_id, user_id) values (v_tg, v_thread, v_p.id)
      on conflict (tg_user_id) do update set thread_id = excluded.thread_id, user_id = excluded.user_id, created_at = now();
      v_new := true;
      select string_agg(distinct u.course_title, ', ') into v_courses from public.tg_user_chats(v_p.id) u where v_p.id is not null;
      perform public.tg_send(v_admin,
        '👤 <b>' || public.html_esc(v_name) || '</b>' ||
        coalesce(E'\nTelegram: @' || public.html_esc(v_from->>'username'), '') ||
        E'\nTelegram ID: <code>' || v_tg || '</code>' ||
        coalesce(E'\nEmail: ' || public.html_esc(v_p.email), E'\nSaytga ulanmagan') ||
        coalesce(E'\nKurslar: ' || public.html_esc(v_courses), '') ||
        E'\n\n<i>Shu mavzuda yozgan har bir xabaringiz o''quvchiga bot nomidan yetkaziladi.</i>',
        jsonb_build_object('message_thread_id', v_thread));
    end if;
    v := public.tg_api('copyMessage', jsonb_build_object('chat_id', v_admin, 'message_thread_id', v_thread,
                                                         'from_chat_id', v_tg, 'message_id', (p_msg->>'message_id')::bigint));
    exit when coalesce((v->>'ok')::boolean, false);
    if v->>'description' ilike '%thread%' and i = 1 then   -- mavzu o'chirilgan bo'lsa — yangisini ochamiz
      delete from public.tg_topics where tg_user_id = v_tg; v_thread := null;
    else
      perform public.tg_send(v_tg, 'Kechirasiz, xabarni hozir yetkazib bo''lmadi. Birozdan keyin qayta yozing.');
      return;
    end if;
  end loop;

  if v_new then
    perform public.tg_send(v_tg, '✅ Xabaringiz jamoamizga yetkazildi. Javob shu chatga keladi.');
  end if;
end $$;

-- Yordam: admin guruhdagi javobni o'quvchiga yetkazish
create or replace function public.tg_support_out(p_msg jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_tg bigint; v jsonb; v_admin bigint := (p_msg->'chat'->>'id')::bigint;
begin
  select tg_user_id into v_tg from public.tg_topics where thread_id = (p_msg->>'message_thread_id')::bigint;
  if v_tg is null then return; end if;
  v := public.tg_api('copyMessage', jsonb_build_object('chat_id', v_tg, 'from_chat_id', v_admin,
                                                       'message_id', (p_msg->>'message_id')::bigint));
  if not coalesce((v->>'ok')::boolean, false) then
    perform public.tg_send(v_admin, '⚠️ O''quvchiga yetkazilmadi: ' || public.html_esc(coalesce(v->>'description', '?')),
      jsonb_build_object('message_thread_id', (p_msg->>'message_thread_id')::bigint,
                         'reply_parameters', jsonb_build_object('message_id', (p_msg->>'message_id')::bigint)));
  end if;
end $$;

create or replace function public.tg_handle(p_update jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_s public.app_settings := public.settings();
  m jsonb; v_chat jsonb; v_text text; v_arg text; v_status text; v_tg bigint;
begin
  -- Bot chatga qo'shildi / huquqi o'zgardi
  if p_update ? 'my_chat_member' then
    v_chat := p_update->'my_chat_member'->'chat';
    if v_chat->>'type' = 'private' then return; end if;   -- foydalanuvchi botni bloklagan/ochgan
    v_status := p_update->'my_chat_member'->'new_chat_member'->>'status';
    insert into public.tg_chats (chat_id, title, type, username, is_forum, bot_status, can_invite, updated_at)
    values ((v_chat->>'id')::bigint, v_chat->>'title', v_chat->>'type', v_chat->>'username',
            coalesce((v_chat->>'is_forum')::boolean, false), v_status,
            coalesce((p_update->'my_chat_member'->'new_chat_member'->>'can_invite_users')::boolean, v_status = 'creator'), now())
    on conflict (chat_id) do update set title = excluded.title, type = excluded.type, username = excluded.username,
      is_forum = excluded.is_forum, bot_status = excluded.bot_status, can_invite = excluded.can_invite, updated_at = now(),
      invite_link = case when excluded.bot_status = 'administrator' then public.tg_chats.invite_link end;
    return;
  end if;

  if p_update ? 'chat_join_request' then
    m := p_update->'chat_join_request';
    perform public.tg_review_join((m->'chat'->>'id')::bigint, (m->'from'->>'id')::bigint, (m->>'user_chat_id')::bigint);
    return;
  end if;

  if not p_update ? 'message' then return; end if;
  m := p_update->'message';
  v_chat := m->'chat';
  v_text := coalesce(m->>'text', '');
  v_tg := (m->'from'->>'id')::bigint;

  -- Guruh nomi/forum holati o'zgarsa yangilab boramiz
  if v_chat->>'type' in ('supergroup', 'group', 'channel') then
    update public.tg_chats set title = coalesce(v_chat->>'title', title), is_forum = coalesce((v_chat->>'is_forum')::boolean, is_forum), updated_at = now()
     where chat_id = (v_chat->>'id')::bigint and (title is distinct from coalesce(v_chat->>'title', title)
           or is_forum is distinct from coalesce((v_chat->>'is_forum')::boolean, is_forum));
  end if;

  -- /id — istalgan chatda chat ID'sini ko'rsatadi (sozlash uchun)
  if v_text ~* '^/id(@\w+)?$' then
    perform public.tg_send((v_chat->>'id')::bigint, 'Chat ID: <code>' || (v_chat->>'id') || '</code>',
      case when m ? 'message_thread_id' then jsonb_build_object('message_thread_id', (m->>'message_thread_id')::bigint) else '{}'::jsonb end);
    return;
  end if;

  -- Admin guruhdagi mavzudan javob
  if (v_chat->>'id')::bigint = v_s.tg_admin_chat_id then
    if coalesce((m->>'is_topic_message')::boolean, false) and not coalesce((m->'from'->>'is_bot')::boolean, false)
       and not (m ?| array['forum_topic_created', 'forum_topic_edited', 'forum_topic_closed', 'forum_topic_reopened',
                           'new_chat_members', 'left_chat_member', 'pinned_message'])
       and left(v_text, 1) <> '/' then
      perform public.tg_support_out(m);
    end if;
    return;
  end if;

  if v_chat->>'type' <> 'private' then return; end if;   -- kurs guruhlaridagi oddiy xabarlar bot ishi emas

  if v_text ~* '^/start' then
    v_arg := nullif(split_part(v_text, ' ', 2), '');
    if v_arg ~ '^[A-Za-z0-9_-]{16,64}$' and v_arg <> 'yordam' then
      perform public.tg_link(v_arg, m->'from');
    elsif v_arg = 'yordam' then
      perform public.tg_send(v_tg, 'Savolingizni shu yerga yozing — matn, rasm yoki ovozli xabar. Jamoamiz javobi shu chatga keladi.');
    else
      perform public.tg_send(v_tg,
        'Assalomu alaykum! Men <b>Aziz Halikov</b> ta''lim platformasining botiman.' || E'\n\n' ||
        '📲 Kurs kanali va guruhiga qo''shilish uchun saytdagi kabinetingizda <b>«Telegramni ulash»</b> tugmasini bosing.' || E'\n\n' ||
        '💬 Savolingiz bo''lsa — shu yerga yozing, jamoamiz javob beradi.',
        public.tg_site_button('Kabinetni ochish', '/kabinet/'));
    end if;
    return;
  end if;

  if v_text ~* '^/(kurslar|havolalar)' then
    if not public.tg_send_invites((select id from public.profiles where telegram_id = v_tg)) then
      perform public.tg_send(v_tg, 'Hozircha sizga ochiq kurs kanali yo''q. Akkauntingiz saytga ulanganini kabinetda tekshiring.',
                             public.tg_site_button('Kabinetni ochish', '/kabinet/'));
    end if;
    return;
  end if;

  if left(v_text, 1) = '/' then return; end if;   -- noma'lum buyruqlar
  perform public.tg_support_in(m);
end $$;

-- ---------------------------------------------------------------------
-- 5. DAVRIY ISHLAR
-- ---------------------------------------------------------------------
-- Yangilanishlarni olish (pg_cron, har 5 soniyada)
create or replace function public.tg_poll()
returns json language plpgsql security definer set search_path = public as $$
declare v_s public.app_settings; v jsonb; u jsonb; n int := 0; v_err text;
begin
  if not pg_try_advisory_xact_lock(hashtext('ahalikov_tg_poll')) then return json_build_object('skipped', true); end if;
  if public.tg_token() is null then return json_build_object('configured', false); end if;
  select * into v_s from public.app_settings where id = 1;

  if v_s.tg_bot_username is null then
    v := public.tg_api('getMe');
    if coalesce((v->>'ok')::boolean, false) then
      update public.app_settings set tg_bot_username = v->'result'->>'username' where id = 1;
      perform public.tg_api('setMyCommands', jsonb_build_object('commands', jsonb_build_array(
        jsonb_build_object('command', 'start', 'description', 'Botni ishga tushirish'),
        jsonb_build_object('command', 'kurslar', 'description', 'Kurs kanali va guruhi havolalari'))));
      perform public.tg_api('deleteWebhook', '{}'::jsonb);
    end if;
  end if;

  v := public.tg_api('getUpdates', jsonb_build_object('offset', v_s.tg_update_offset, 'timeout', 0, 'limit', 50,
         'allowed_updates', jsonb_build_array('message', 'chat_join_request', 'my_chat_member')));
  if not coalesce((v->>'ok')::boolean, false) then
    update public.app_settings set tg_last_poll_at = now(), tg_last_error = left(v->>'description', 300) where id = 1;
    return json_build_object('ok', false, 'error', v->>'description');
  end if;

  for u in select * from jsonb_array_elements(v->'result') loop
    begin
      perform public.tg_handle(u);
    exception when others then
      get stacked diagnostics v_err = message_text;
      insert into public.tg_log (method, detail) values ('handle', left(v_err || ' | ' || u::text, 500));
    end;
    update public.app_settings set tg_update_offset = (u->>'update_id')::bigint + 1 where id = 1;
    n := n + 1;
  end loop;
  update public.app_settings set tg_last_poll_at = now(), tg_last_error = null where id = 1;
  return json_build_object('ok', true, 'updates', n);
end $$;

-- Muddat tugaganlarni chiqarish, yangi huquqlar haqida xabar (jobs_tick ichida, har daqiqada)
create or replace function public.tg_sync()
returns json language plpgsql security definer set search_path = public as $$
declare r record; v jsonb; n_kick int := 0; n_new int := 0; v_tg bigint;
begin
  if public.tg_token() is null then return json_build_object('configured', false); end if;

  -- 1) Kirish huquqi qolmaganlar (yoki profil boshqa Telegram akkauntga ko'chgan)
  for r in select m.* from public.tg_members m
            where m.status = 'joined'
              and not exists (select 1 from public.profiles p where p.id = m.user_id and p.telegram_id = m.tg_user_id
                                and public.tg_allowed(p.id, m.chat_id))
            limit 50 loop
    v := public.tg_api('banChatMember', jsonb_build_object('chat_id', r.chat_id, 'user_id', r.tg_user_id,
                                                           'until_date', extract(epoch from now() + interval '1 minute')::bigint));
    if coalesce((v->>'ok')::boolean, false) or v->>'description' ilike any (array['%not found%', '%PARTICIPANT_ID_INVALID%', '%not a member%']) then
      perform public.tg_api('unbanChatMember', jsonb_build_object('chat_id', r.chat_id, 'user_id', r.tg_user_id, 'only_if_banned', true));
      update public.tg_members set status = 'removed', removed_at = now() where chat_id = r.chat_id and tg_user_id = r.tg_user_id;
      n_kick := n_kick + 1;
      if r.user_id is not null and exists (select 1 from public.profiles p where p.id = r.user_id and p.telegram_id = r.tg_user_id) then
        perform public.tg_send(r.tg_user_id,
          'Kurs kirish muddati tugagani uchun kanal/guruhdan chiqarildingiz. Kirishni uzaytirsangiz, havolalar qaytadan keladi.',
          public.tg_site_button('Kabinetni ochish', '/kabinet/'));
      end if;
    elsif v->>'description' ilike any (array['%chat not found%', '%not enough rights%', '%bot was kicked%', '%not a member of the%']) then
      -- Bot bu chatda endi admin emas — qayta-qayta urinmaslik uchun belgilab qo'yamiz
      update public.tg_members set status = 'removed', removed_at = now() where chat_id = r.chat_id and tg_user_id = r.tg_user_id;
    end if;
  end loop;

  -- 2) Yangi ochilgan kurslar: bog'langan o'quvchiga havolalar
  for r in select e.id, e.user_id from public.entitlements e
             join public.profiles p on p.id = e.user_id and p.telegram_id is not null
             join public.courses c on c.id = e.course_id and (c.tg_channel_id is not null or c.tg_group_id is not null)
            where e.status = 'active' and (e.expires_at is null or e.expires_at > now())
              and e.created_at > now() - interval '30 days'
              and not exists (select 1 from public.tg_notified t where t.entitlement_id = e.id)
            limit 30 loop
    insert into public.tg_notified (entitlement_id) values (r.id) on conflict do nothing;
    if public.tg_send_invites(r.user_id, '🎉 <b>Kurs ochildi!</b> Kurs kanali va guruhiga qo''shiling 👇') then n_new := n_new + 1; end if;
  end loop;

  -- 3) Tozalash
  delete from public.tg_link_tokens where expires_at < now() - interval '1 day';
  delete from public.tg_join_pending where requested_at < now() - interval '30 days';
  delete from public.tg_log where at < now() - interval '30 days';
  return json_build_object('kicked', n_kick, 'notified', n_new);
end $$;

create or replace function public.jobs_tick()
returns json language plpgsql security definer set search_path = public as $$
declare v_rec int := 0; v_rem int := 0; v_mail json; v_tg json;
begin
  begin
    v_rec := public.reconcile_test_payments();
    perform public.job_mark('reconcile_payments', true);
  exception when others then perform public.job_mark('reconcile_payments', false, sqlerrm); end;
  begin
    v_rem := public.enqueue_reminders();
    perform public.job_mark('reminders', true);
  exception when others then perform public.job_mark('reminders', false, sqlerrm); end;
  begin
    v_mail := public.send_emails_tick();
    perform public.job_mark('emails', true);
  exception when others then perform public.job_mark('emails', false, sqlerrm); end;
  begin
    v_tg := public.tg_sync();
    perform public.job_mark('telegram', true);
  exception when others then perform public.job_mark('telegram', false, sqlerrm); end;
  -- 1 soatdan beri navbatda qolib ketgan pullik buyurtmalar — e'tibor ro'yxatiga
  update public.orders set attention = 'Provayderdan javob kelmadi — to''lov holati noma''lum', attention_at = now()
   where status = 'pending' and provider <> 'test' and attention is null and created_at < now() - interval '1 hour';
  return json_build_object('reconciled', v_rec, 'reminders', v_rem, 'emails', v_mail, 'telegram', v_tg);
end $$;

-- ---------------------------------------------------------------------
-- 6. SAYT UCHUN RPC'LAR
-- ---------------------------------------------------------------------
-- Kabinet: Telegram holati va ochiq kanallar
create or replace function public.tg_status()
returns json language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_p public.profiles; v_bot text;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  select * into v_p from public.profiles where id = v_uid;
  select tg_bot_username into v_bot from public.app_settings where id = 1;
  return json_build_object(
    'bot', v_bot,
    'linked', v_p.telegram_id is not null,
    'username', v_p.telegram_username,
    'chats', (select coalesce(json_agg(json_build_object(
                'course', u.course_title, 'kind', u.kind, 'title', t.title, 'link', t.invite_link,
                'joined', exists (select 1 from public.tg_members m where m.chat_id = u.chat_id
                                    and m.tg_user_id = v_p.telegram_id and m.status = 'joined'))), '[]'::json)
              from public.tg_user_chats(v_uid) u left join public.tg_chats t on t.chat_id = u.chat_id)
  );
end $$;

-- Kabinet: bog'lash havolasi
create or replace function public.tg_link_start()
returns json language plpgsql security definer set search_path = public, extensions as $$
declare v_uid uuid := auth.uid(); v_bot text; v_tok text;
begin
  if v_uid is null then raise exception 'auth_required'; end if;
  select tg_bot_username into v_bot from public.app_settings where id = 1;
  if v_bot is null then raise exception 'tg_not_configured'; end if;
  if (select count(*) from public.tg_link_tokens where user_id = v_uid and created_at > now() - interval '1 hour') >= 10 then
    raise exception 'too_many_requests';
  end if;
  v_tok := translate(encode(extensions.gen_random_bytes(18), 'base64'), '+/=', '-_');
  insert into public.tg_link_tokens (token, user_id) values (v_tok, v_uid);
  return json_build_object('url', 'https://t.me/' || v_bot || '?start=' || v_tok);
end $$;

-- Kabinet: Telegramni uzish
create or replace function public.tg_unlink()
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'auth_required'; end if;
  update public.profiles set telegram_id = null where id = auth.uid();
end $$;

-- Admin: bot holati
create or replace function public.admin_tg_status()
returns json language plpgsql security definer set search_path = public as $$
declare v_s public.app_settings;
begin
  perform public.require_admin();
  select * into v_s from public.app_settings where id = 1;
  return json_build_object(
    'token', public.tg_token() is not null,
    'bot', v_s.tg_bot_username, 'admin_chat_id', v_s.tg_admin_chat_id,
    'last_poll_at', v_s.tg_last_poll_at, 'last_error', v_s.tg_last_error,
    'chats', (select coalesce(json_agg(row_to_json(t) order by t.type, t.title), '[]'::json)
                from (select chat_id, title, type, username, is_forum, bot_status, can_invite from public.tg_chats
                       where bot_status in ('administrator', 'creator')) t),
    'linked_users', (select count(*) from public.profiles where telegram_id is not null),
    'members', (select count(*) from public.tg_members where status = 'joined'),
    'pending', (select count(*) from public.tg_join_pending),
    'log', (select coalesce(json_agg(row_to_json(l) order by l.at desc), '[]'::json)
              from (select at, method, detail from public.tg_log order by at desc limit 15) l)
  );
end $$;

-- Admin: yordam guruhini tanlash
create or replace function public.admin_tg_set_admin_chat(p_chat bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_admin();
  update public.app_settings set tg_admin_chat_id = p_chat, updated_at = now() where id = 1;
end $$;

-- Admin: botni qayta tanish (token almashtirilganda)
create or replace function public.admin_tg_reset()
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public.require_admin();
  update public.app_settings set tg_bot_username = null, tg_update_offset = 0, tg_last_error = null where id = 1;
end $$;

-- ---------------------------------------------------------------------
-- 7. HUQUQLAR
-- ---------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public.tg_token()', 'public.tg_api(text,jsonb)', 'public.tg_send(bigint,text,jsonb)',
    'public.tg_user_chats(uuid)', 'public.tg_allowed(uuid,bigint)', 'public.tg_chat_link(bigint)',
    'public.tg_invite_buttons(uuid)', 'public.tg_send_invites(uuid,text)', 'public.tg_site_button(text,text)',
    'public.tg_review_join(bigint,bigint,bigint)', 'public.tg_link(text,jsonb)', 'public.tg_support_in(jsonb)',
    'public.tg_support_out(jsonb)', 'public.tg_handle(jsonb)', 'public.tg_poll()', 'public.tg_sync()'] loop
    execute 'revoke execute on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute 'revoke execute on function ' || f || ' from anon, authenticated';
    end if;
  end loop;
  foreach f in array array['public.tg_status()', 'public.tg_link_start()', 'public.tg_unlink()',
                           'public.admin_tg_status()', 'public.admin_tg_set_admin_chat(bigint)', 'public.admin_tg_reset()'] loop
    execute 'revoke execute on function ' || f || ' from public';
    if exists (select 1 from pg_roles where rolname = 'authenticated') then
      execute 'revoke execute on function ' || f || ' from anon';
      execute 'grant execute on function ' || f || ' to authenticated';
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 8. JADVAL (pg_cron)
-- ---------------------------------------------------------------------
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      perform cron.unschedule('ahalikov-tg') where exists (select 1 from cron.job where jobname = 'ahalikov-tg');
      perform cron.schedule('ahalikov-tg', '5 seconds', 'select public.tg_poll()');
    exception when others then
      perform cron.schedule('ahalikov-tg', '* * * * *', 'select public.tg_poll()');
    end;
  end if;
end $$;
