-- Saytda shaxsiy Telegram (@azizhalikov) va emailni ochiq ko'rsatmaslik (spam/firibgarlikdan himoya).
-- Ommaviy aloqa: faqat @azcapital_info.
alter table public.app_settings alter column support_url set default 'https://t.me/azcapital_info';
update public.app_settings
   set support_url = 'https://t.me/azcapital_info'
 where support_url is null or support_url ilike '%t.me/azizhalikov%';
