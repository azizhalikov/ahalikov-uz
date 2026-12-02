-- =====================================================================
-- ahalikov.uz — 0023: Paylov to'lov provayderi
--
-- Oqim:
--   1) O'quvchi "Sotib olish" → create_order() → provider = 'paylov' (live rejimda)
--   2) /tolov/?order=…&go=1 → checkout_url() → Paylov to'lov sahifasi
--      (https://my.paylov.uz/checkout/create/<base64>)
--   3) Paylov serveri → Edge Function `paylov-webhook`
--      transaction.check   → buyurtma bormi, kutilmoqdami, summa to'g'rimi
--      transaction.perform → process_payment_event('paylov', …, 'paid') → kurs ochiladi
--   4) O'quvchi /tolov/?order=… ga qaytadi, sahifa holatni o'zi yangilaydi.
--
-- Paylov'ga buyurtmaning raqami (orders.number) account.order_id sifatida yuboriladi.
-- Summa har doim tiyin/sentda (amount_in_tiyin=True) — orders.amount_minor bilan bir xil.
--
-- Sozlash: Admin → Sozlamalar → "Paylov merchant ID" (UUID). Saqlangach live_provider = 'paylov'.
-- Qayta ishga tushirish xavfsiz.
-- =====================================================================

alter table public.app_settings add column if not exists paylov_merchant_id text
  check (paylov_merchant_id is null or paylov_merchant_id ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

-- Oddiy URL-kodlash (return_url qiymati uchun)
create or replace function public.url_encode(p text)
returns text language sql immutable as $$
  select string_agg(
    case when ch ~ '[A-Za-z0-9_.~-]' then ch
         else (select string_agg('%' || upper(lpad(to_hex(b), 2, '0')), '')
                 from (select get_byte(convert_to(ch, 'UTF8'), i) b
                         from generate_series(0, octet_length(convert_to(ch, 'UTF8')) - 1) i) x)
    end, '' order by ord)
  from regexp_split_to_table(p, '') with ordinality as t(ch, ord);
$$;

-- O'quvchining o'z kutilayotgan buyurtmasi uchun provayder to'lov sahifasi havolasi
create or replace function public.checkout_url(p_order uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare v_o public.orders; v_s public.app_settings; v_q text;
begin
  select * into v_o from public.orders where id = p_order and user_id = auth.uid();
  if v_o.id is null then raise exception 'order_not_found'; end if;
  if v_o.status <> 'pending' then return null; end if;
  select * into v_s from public.app_settings where id = 1;

  if v_o.provider = 'paylov' then
    if v_s.paylov_merchant_id is null then raise exception 'provider_not_configured'; end if;
    v_q := 'merchant_id=' || v_s.paylov_merchant_id
        || '&amount=' || v_o.amount_minor
        || '&amount_in_tiyin=True'
        || '&currency_id=' || case v_o.currency when 'USD' then '840' else '860' end
        || '&account.order_id=' || v_o.number
        || '&return_url=' || public.url_encode(rtrim(v_s.site_url, '/') || '/tolov/?order=' || v_o.id);
    return 'https://my.paylov.uz/checkout/create/'
        || replace(encode(convert_to(v_q, 'UTF8'), 'base64'), E'\n', '');
  end if;
  return null;
end $$;

revoke execute on function public.checkout_url(uuid) from public, anon;
grant execute on function public.checkout_url(uuid) to authenticated;
revoke execute on function public.url_encode(text) from public, anon;
