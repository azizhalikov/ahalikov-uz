-- =====================================================================
-- ahalikov.uz — 0026: AI Ustoz faqat paket orqali (arxitektura: «alohida sotilmaydi»)
-- 0024 da ruxsat har qanday faol kurs huquqidan olinardi — endi faqat paketdan
-- kelgan (farzand) huquqlardan. Alohida sotib olingan kurs AI Ustozni ochmaydi.
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================
create or replace function public.ustoz_tracks_for(p_uid uuid)
returns text[] language sql stable security definer set search_path = public as $$
  select case
    when p_uid is null then array[]::text[]
    when exists (select 1 from public.profiles where id = p_uid and role = 'admin') then array['ax','free','options','stocks']
    else coalesce((
      select array_agg(distinct c.track order by c.track)
        from public.entitlements e join public.courses c on c.id = e.course_id
       where e.user_id = p_uid and e.parent_id is not null and e.status = 'active' and e.starts_at <= now()
         and (e.expires_at is null or e.expires_at > now())
         and c.kind = 'course' and c.track in ('ax','stocks','options')), array[]::text[])
  end;
$$;
revoke execute on function public.ustoz_tracks_for(uuid) from public, anon, authenticated;
