-- =====================================================================
-- ahalikov.uz — 0004: email navbatini baza ichidan yuborish (pg_net + Resend)
-- Edge Function shart emas: pg_cron har daqiqada jobs_tick() ni chaqiradi,
-- u esa send_emails_tick() orqali navbatdagi xatlarni Resend API'ga jo'natadi.
-- Kalit Supabase Vault'da saqlanadi (nomi: resend_api_key). Kalit bo'lmasa
-- xatlar navbatda kutib turadi — hech narsa yo'qolmaydi.
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

create extension if not exists pg_net with schema extensions;

alter table public.email_outbox add column if not exists http_request_id bigint;

-- Yuboruvchi nomi (o'zgartirish: update app_settings set email_from = '...')
alter table public.app_settings add column if not exists email_from text
  not null default 'Aziz Halikov <noreply@ahalikov.uz>';

create or replace function public.html_esc(p text)
returns text language sql immutable as $$
  select replace(replace(replace(replace(coalesce(p, ''), '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), '"', '&quot;')
$$;

create or replace function public.email_html(p_subject text, p_body text, p_link text)
returns text language sql immutable set search_path = public as $$
  select '<div style="font-family:Arial,sans-serif;max-width:560px;margin:auto;padding:24px;color:#0a1628">'
      || '<p style="color:#b08a2e;font-weight:bold;letter-spacing:.1em;font-size:12px">AZIZ HALIKOV · TA''LIM PLATFORMASI</p>'
      || '<h2 style="margin:8px 0 12px">' || html_esc(p_subject) || '</h2>'
      || '<p style="font-size:15px;line-height:1.6">' || replace(html_esc(p_body), E'\n', '<br>') || '</p>'
      || case when p_link is not null then
           '<p style="margin:24px 0"><a href="' || html_esc(p_link) || '" style="background:#d4a843;color:#0a1628;padding:12px 22px;border-radius:999px;text-decoration:none;font-weight:bold">Davom etish</a></p>'
         else '' end
      || '<p style="font-size:12px;color:#7d8ca5">Eslatmalardan voz kechish: kabinet → Profil → Eslatmalar.</p>'
      || '</div>'
$$;

create or replace function public.send_emails_tick(p_limit int default 20)
returns json language plpgsql security definer set search_path = public, extensions as $$
declare
  v_key text; v_from text; m public.email_outbox; r record;
  v_sent int := 0; v_failed int := 0; v_queued int := 0;
begin
  -- 1) Avval yuborilgan so'rovlarning javobini o'qiymiz
  for r in select o.id, o.http_request_id, o.updated_at_req, h.status_code, h.error_msg, h.timed_out, left(h.content, 300) content
             from (select id, http_request_id, next_attempt_at updated_at_req from public.email_outbox
                    where http_request_id is not null) o
             left join net._http_response h on h.id = o.http_request_id loop
    if r.status_code between 200 and 299 then
      update public.email_outbox set http_request_id = null where id = r.id;
      perform public.finish_email(r.id, true);
      v_sent := v_sent + 1;
    elsif r.status_code is not null or r.timed_out or r.error_msg is not null then
      update public.email_outbox set http_request_id = null where id = r.id;
      perform public.finish_email(r.id, false,
        left(coalesce('Resend ' || r.status_code || ': ' || r.content, r.error_msg, 'timeout'), 300));
      v_failed := v_failed + 1;
    elsif r.updated_at_req < now() then
      -- javob 10 daqiqada kelmadi (claim_emails next_attempt_at = +10 daq) — qayta urinish
      update public.email_outbox set http_request_id = null where id = r.id;
      perform public.finish_email(r.id, false, 'Javob kelmadi');
      v_failed := v_failed + 1;
    end if;
  end loop;

  -- 2) Kalit yo'q bo'lsa — xatlar navbatda qoladi
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'resend_api_key' limit 1;
  if v_key is null or v_key = '' then
    return json_build_object('skipped', 'resend_api_key yo''q', 'sent', v_sent, 'failed', v_failed);
  end if;
  select email_from into v_from from public.app_settings limit 1;

  -- 3) Yangi xatlarni jo'natamiz (claim_emails: attempts+1, 10 daqiqa band qiladi)
  for m in select * from public.claim_emails(p_limit) loop
    update public.email_outbox set http_request_id = net.http_post(
      url     := 'https://api.resend.com/emails',
      headers := jsonb_build_object('Authorization', 'Bearer ' || v_key,
                                    'Content-Type', 'application/json',
                                    'Idempotency-Key', left(m.dedupe_key, 256)),
      body    := jsonb_build_object('from', coalesce(v_from, 'Aziz Halikov <noreply@ahalikov.uz>'),
                                    'to', jsonb_build_array(m.to_email),
                                    'subject', m.subject,
                                    'html', public.email_html(m.subject, m.body, m.link),
                                    'text', m.body || coalesce(E'\n\n' || m.link, '')),
      timeout_milliseconds := 10000)
     where id = m.id;
    v_queued := v_queued + 1;
  end loop;
  return json_build_object('sent', v_sent, 'failed', v_failed, 'dispatched', v_queued);
end $$;

revoke all on function public.send_emails_tick(int) from public, anon, authenticated;
grant execute on function public.send_emails_tick(int) to service_role;

-- jobs_tick: emailni ham har daqiqada yuboradi
create or replace function public.jobs_tick()
returns json language plpgsql security definer set search_path = public as $$
declare v_rec int := 0; v_rem int := 0; v_mail json;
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
  -- 1 soatdan beri navbatda qolib ketgan pullik buyurtmalar — e'tibor ro'yxatiga
  update public.orders set attention = 'Provayderdan javob kelmadi — to''lov holati noma''lum', attention_at = now()
   where status = 'pending' and provider <> 'test' and attention is null and created_at < now() - interval '1 hour';
  return json_build_object('reconciled', v_rec, 'reminders', v_rem, 'emails', v_mail);
end $$;
