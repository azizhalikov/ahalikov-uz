-- ahalikov.uz — 0017: Telegram API — uzunroq ulanish vaqti va bitta qayta urinish
-- `http` kengaytmasining standart ulanish vaqti 1 soniya — tarmoq sekinlashsa xabar yo'qolishi mumkin edi.
-- Ulanish o'rnatilmagan bo'lsa (so'rov Telegram'ga yetib bormagan) — xavfsiz qayta urinamiz.

create or replace function public.tg_api(p_method text, p_payload jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare v_token text := public.tg_token(); v_res extensions.http_response; v jsonb; v_err text;
begin
  if v_token is null then return jsonb_build_object('ok', false, 'description', 'tg_not_configured'); end if;
  begin
    perform extensions.http_set_curlopt('CURLOPT_CONNECTTIMEOUT_MS', '5000');
    perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '15000');
  exception when others then null;
  end;
  for i in 1..2 loop
    v_err := null;
    begin
      v_res := extensions.http((
        'POST', 'https://api.telegram.org/bot' || v_token || '/' || p_method,
        null, 'application/json', p_payload::text)::extensions.http_request);
      v := v_res.content::jsonb;
    exception when others then
      v_err := sqlerrm;
      v := jsonb_build_object('ok', false, 'description', 'http: ' || v_err);
    end;
    -- faqat ulanish bosqichidagi xatoda qayta urinamiz (so'rov yuborilmagan — takrorlanish xavfi yo'q)
    exit when v_err is null or not (v_err ilike '%connect%' or v_err ilike '%resolve%');
  end loop;
  if coalesce((v->>'ok')::boolean, false) is false then
    insert into public.tg_log (method, detail) values (p_method, left(coalesce(v->>'description', v::text), 500));
  end if;
  return v;
end $$;

revoke execute on function public.tg_api(text, jsonb) from public;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    execute 'revoke execute on function public.tg_api(text, jsonb) from anon, authenticated';
  end if;
end $$;
