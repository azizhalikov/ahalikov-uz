// Supabase Edge Function: email navbatini yuboradi (Resend orqali).
// pg_cron har daqiqada chaqiradi (SOZLASH.md → "Email"). Xato bo'lsa xat navbatda qoladi va
// keyinroq qayta urinadi (eksponensial kutish); bir hodisaga bitta xat (dedupe_key) kafolatlangan.
// Kerakli maxfiy o'zgaruvchilar (Supabase → Edge Functions → Secrets):
//   RESEND_API_KEY, EMAIL_FROM (masalan: "Aziz Halikov <noreply@ahalikov.uz>")
// SUPABASE_URL va SUPABASE_SERVICE_ROLE_KEY Supabase tomonidan avtomatik beriladi.
import { createClient } from 'npm:@supabase/supabase-js@2';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);
const RESEND = Deno.env.get('RESEND_API_KEY');
const FROM = Deno.env.get('EMAIL_FROM') ?? 'Aziz Halikov <noreply@ahalikov.uz>';

const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]!));
const html = (m: { subject: string; body: string; link: string | null }) => `
<div style="font-family:Arial,sans-serif;max-width:560px;margin:auto;padding:24px;color:#0a1628">
  <p style="color:#b08a2e;font-weight:bold;letter-spacing:.1em;font-size:12px">AZIZ HALIKOV · TA'LIM PLATFORMASI</p>
  <h2 style="margin:8px 0 12px">${esc(m.subject)}</h2>
  <p style="font-size:15px;line-height:1.6">${esc(m.body)}</p>
  ${m.link ? `<p style="margin:24px 0"><a href="${esc(m.link)}" style="background:#d4a843;color:#0a1628;padding:12px 22px;border-radius:999px;text-decoration:none;font-weight:bold">Davom etish</a></p>` : ''}
  <p style="font-size:12px;color:#7d8ca5">Eslatmalardan voz kechish: kabinet → Profil → Eslatmalar.</p>
</div>`;

Deno.serve(async () => {
  if (!RESEND) return new Response(JSON.stringify({ skipped: 'RESEND_API_KEY yo\'q — xatlar navbatda qoladi' }), { status: 200 });
  const { data: batch, error } = await db.rpc('claim_emails', { p_limit: 20 });
  if (error) return new Response(JSON.stringify({ error: error.message }), { status: 500 });
  let sent = 0, failed = 0;
  for (const m of batch ?? []) {
    try {
      const r = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: { Authorization: `Bearer ${RESEND}`, 'Content-Type': 'application/json', 'Idempotency-Key': m.dedupe_key },
        body: JSON.stringify({ from: FROM, to: [m.to_email], subject: m.subject, html: html(m), text: `${m.body}\n\n${m.link ?? ''}` }),
      });
      if (!r.ok) throw new Error(`Resend ${r.status}`);
      await db.rpc('finish_email', { p_id: m.id, p_ok: true });
      sent++;
    } catch (e) {
      await db.rpc('finish_email', { p_id: m.id, p_ok: false, p_error: String((e as Error).message).slice(0, 300) });
      failed++;
    }
  }
  return new Response(JSON.stringify({ sent, failed }), { headers: { 'Content-Type': 'application/json' } });
});
