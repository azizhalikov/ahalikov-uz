-- =====================================================================
-- ahalikov.uz — 0009: Bunny Stream videolari
-- * O'quvchiga video faqat server imzolagan, muddati cheklangan havola orqali
--   ochiladi (Bunny "Embed view token authentication"). Kalit Vault'da:
--     bunny_token_key — kutubxonaning Token Authentication Key
--     bunny_api_key   — kutubxonaning API Key (admin: videolar ro'yxati, davomiylik)
-- * Kutubxona ID: app_settings.bunny_library_id
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;
create extension if not exists http with schema extensions;

alter table public.app_settings add column if not exists bunny_library_id text;

-- O'quvchi uchun pleer havolasi (huquq get_lesson bilan bir xil tekshiriladi)
create or replace function public.lesson_embed(p_lesson uuid)
returns json language plpgsql stable security definer set search_path = public, extensions as $$
declare
  v_l public.lessons; v_item record; v_uid uuid := auth.uid(); v_lib text; v_key text; v_exp bigint; v_url text;
begin
  select * into v_l from public.lessons where id = p_lesson;
  if v_l.id is null or v_l.archived_at is not null then raise exception 'not_found'; end if;
  if not public.is_admin() then
    select * into v_item from public.course_items(v_l.course_id, v_uid) ci where ci.item_type = 'lesson' and ci.item_id = p_lesson;
    if v_item.status is null or v_item.status = 'locked' then
      raise exception 'locked: %', coalesce(v_item.lock_reason, 'Dars yopiq');
    end if;
  end if;
  if v_l.video_provider <> 'bunny' or v_l.video_ref is null then raise exception 'no_video'; end if;

  select bunny_library_id into v_lib from public.app_settings limit 1;
  if v_lib is null then raise exception 'bunny_not_configured'; end if;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'bunny_token_key' limit 1;

  v_url := 'https://iframe.mediadelivery.net/embed/' || v_lib || '/' || v_l.video_ref;
  if v_key is not null and v_key <> '' then
    v_exp := extract(epoch from now())::bigint + coalesce(v_l.duration_sec, 3600) + 4 * 3600;
    v_url := v_url || '?token=' || encode(digest(v_key || v_l.video_ref || v_exp::text, 'sha256'), 'hex') || '&expires=' || v_exp
                   || '&autoplay=false&preload=true&responsive=true';
  else
    v_url := v_url || '?autoplay=false&preload=true&responsive=true';
  end if;
  return json_build_object('url', v_url, 'expires', v_exp);
end $$;

-- Admin: Bunny API'ga so'rov (sinxron, http kengaytmasi)
create or replace function public.bunny_api(p_path text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_lib text; v_key text; v_res extensions.http_response;
begin
  perform public.require_admin();
  select bunny_library_id into v_lib from public.app_settings limit 1;
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'bunny_api_key' limit 1;
  if v_lib is null or v_key is null then raise exception 'bunny_not_configured'; end if;
  v_res := extensions.http((
    'GET', 'https://video.bunnycdn.com/library/' || v_lib || p_path,
    array[extensions.http_header('AccessKey', v_key), extensions.http_header('Accept', 'application/json')],
    null, null)::extensions.http_request);
  if v_res.status >= 300 then raise exception 'bunny_error: %', v_res.status; end if;
  return v_res.content::jsonb;
end $$;

-- Admin: kutubxonadagi videolar (tanlash ro'yxati uchun)
create or replace function public.admin_bunny_videos(p_search text default null)
returns json language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  v := public.bunny_api('/videos?page=1&itemsPerPage=100&orderBy=date'
       || coalesce('&search=' || replace(p_search, ' ', '%20'), ''));
  return (select coalesce(json_agg(json_build_object(
            'guid', e->>'guid', 'title', e->>'title', 'length', (e->>'length')::int,
            'status', (e->>'status')::int, 'encode_progress', (e->>'encodeProgress')::int,
            'created', e->>'dateUploaded')), '[]'::json)
          from jsonb_array_elements(coalesce(v->'items', '[]'::jsonb)) e);
end $$;

-- Admin: bitta video ma'lumoti (davomiylikni avtomatik olish)
create or replace function public.admin_bunny_video(p_guid text)
returns json language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if p_guid !~ '^[0-9a-fA-F-]{36}$' then raise exception 'invalid_guid'; end if;
  v := public.bunny_api('/videos/' || p_guid);
  return json_build_object('guid', v->>'guid', 'title', v->>'title', 'length', (v->>'length')::int,
                           'status', (v->>'status')::int, 'encode_progress', (v->>'encodeProgress')::int);
end $$;

revoke all on function public.bunny_api(text) from public, anon, authenticated;
grant execute on function public.lesson_embed(uuid) to anon, authenticated;
grant execute on function public.admin_bunny_videos(text) to authenticated;
grant execute on function public.admin_bunny_video(text) to authenticated;
