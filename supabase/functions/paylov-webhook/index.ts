// Supabase Edge Function: Paylov merchant callback (JSON-RPC 2.0).
// Paylov serveri shu manzilga ikki xil so'rov yuboradi:
//   transaction.check   — to'lovdan oldin: buyurtma bormi, kutilmoqdami, summa to'g'rimi
//   transaction.perform — to'lov o'tgach: buyurtmani "to'landi" qilamiz → kurs ochiladi
// Paylov so'rovni Basic Auth bilan imzolaydi (login/parolni biz Paylov kabinetiga beramiz).
//
// Deploy: supabase functions deploy paylov-webhook --no-verify-jwt
// Secrets (Supabase → Edge Functions → Secrets):
//   PAYLOV_CALLBACK_LOGIN, PAYLOV_CALLBACK_PASSWORD
// SUPABASE_URL va SUPABASE_SERVICE_ROLE_KEY Supabase tomonidan avtomatik beriladi.
import { createClient } from 'npm:@supabase/supabase-js@2';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
const LOGIN = Deno.env.get('PAYLOV_CALLBACK_LOGIN') ?? '';
const PASSWORD = Deno.env.get('PAYLOV_CALLBACK_PASSWORD') ?? '';

// Paylov status kodlari: 0 OK, 3 texnik ishlar, 5 summa noto'g'ri, 303 buyurtma topilmadi, +1 o'z xabarimiz
type Status = '0' | '3' | '5' | '303' | '+1';
const reply = (id: unknown, status: Status, statusText: string, http = 200) =>
  new Response(JSON.stringify({ jsonrpc: '2.0', id: id ?? null, result: { status, statusText } }), {
    status: http, headers: { 'Content-Type': 'application/json' },
  });

function sameText(a: string, b: string) {
  // vaqtga bog'liq bo'lmagan taqqoslash
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

function authorized(req: Request) {
  if (!LOGIN || !PASSWORD) return false;
  const h = req.headers.get('Authorization') ?? '';
  if (!h.startsWith('Basic ')) return false;
  let decoded = '';
  try { decoded = atob(h.slice(6).trim()); } catch { return false; }
  return sameText(decoded, `${LOGIN}:${PASSWORD}`);
}

const CURRENCY: Record<string, string> = { '860': 'UZS', '840': 'USD' };

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('Method Not Allowed', { status: 405 });
  if (!authorized(req)) return new Response('Unauthorized', { status: 401, headers: { 'WWW-Authenticate': 'Basic' } });

  let body: any;
  try { body = await req.json(); } catch { return reply(null, '+1', 'invalid_json'); }
  const { id, method, params } = body ?? {};
  const p = params ?? {};

  const number = Number(p.account?.order_id);
  const amountMinor = Number(p.amount_tiyin ?? (p.amount != null ? Number(p.amount) * 100 : NaN));
  const currency = CURRENCY[String(p.currency ?? p.curreny ?? '860')];
  if (!Number.isInteger(number) || number <= 0) return reply(id, '303', 'order_not_found');
  if (!Number.isFinite(amountMinor) || !currency) return reply(id, '5', 'invalid_amount');

  const { data: order, error } = await db.from('orders')
    .select('id, status, provider, amount_minor, currency').eq('number', number).maybeSingle();
  if (error) return reply(id, '3', 'temporary_error');
  if (!order || order.provider !== 'paylov') return reply(id, '303', 'order_not_found');

  if (method === 'transaction.check') {
    if (order.status !== 'pending') return reply(id, '+1', order.status === 'paid' ? 'already_paid' : 'order_closed');
    if (order.amount_minor !== amountMinor || order.currency !== currency) return reply(id, '5', 'invalid_amount');
    return reply(id, '0', 'OK');
  }

  if (method === 'transaction.perform') {
    const txn = String(p.transaction_id ?? '');
    if (!txn) return reply(id, '+1', 'missing_transaction_id');
    const { data: result, error: e2 } = await db.rpc('process_payment_event', {
      p_provider: 'paylov', p_event_key: `paylov:${txn}`, p_order: order.id, p_type: 'paid',
      p_amount: amountMinor, p_currency: currency, p_txn: txn, p_payload: body,
    });
    if (e2) return reply(id, '3', 'temporary_error');
    if (result === 'paid' || result === 'already_paid' || result === 'duplicate') return reply(id, '0', 'OK');
    if (result === 'amount_mismatch') return reply(id, '5', 'invalid_amount');
    if (result === 'unknown_order' || result === 'provider_mismatch') return reply(id, '303', 'order_not_found');
    return reply(id, '+1', String(result ?? 'rejected'));
  }

  return reply(id, '+1', 'unknown_method');
});
