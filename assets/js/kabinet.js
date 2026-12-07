// O'quvchi kabineti: bitta asosiy tugma (server holatiga qarab), progress va dastur.
import { requireUser, renderHeader, esc, rpc, serverMsg, toast, fmtTime, fmtDate, SUPPORT_URL } from './app.js';
import { itemHref, syllabusHTML } from './syllabus.js';

const root = document.getElementById('root');
const params = new URLSearchParams(location.search);
let ctx, dash, current, tg = null;

function heroHTML(cp) {
  const n = cp.next;
  const where = n ? (n.item_type === 'quiz' ? `${n.module_no}-mavzu · Mavzu testi` : `${n.module_no}-mavzu · ${n.item_no}-dars`) : '';
  let meta = '';
  if (n && n.item_type === 'lesson') {
    meta = [n.duration_sec ? `${Math.max(1, Math.round(n.duration_sec / 60))} daqiqalik dars` : '',
            n.position_sec > 5 && n.status === 'in_progress' ? `${fmtTime(n.position_sec)} da to'xtagansiz` : ''].filter(Boolean).join(' · ');
  } else if (n && n.item_type === 'quiz') {
    meta = n.status === 'failed' ? 'Oldingi urinishda o\'tish bali yetmadi' : n.required ? 'Keyingi mavzuni ochish uchun majburiy' : 'Mashq testi';
  }
  let href = '#', disabled = false;
  if (cp.action === 'lesson' || cp.action === 'quiz') href = itemHref(cp.course.slug, n);
  else if (cp.action === 'certificate') href = `/sertifikat/?kod=${encodeURIComponent(cp.certificate.code)}`;
  else if (cp.action === 'result') href = `/oqish/?c=${encodeURIComponent(cp.course.slug)}`;
  else if (cp.action !== 'renew') disabled = true;

  const headline = cp.action === 'certificate' || cp.action === 'result' ? 'Kursni muvaffaqiyatli tugatdingiz 🎉'
    : cp.action === 'wait' ? 'Kurs hali boshlanmagan'
    : cp.action === 'wait_content' ? 'Barcha mavjud darslarni tugatdingiz'
    : cp.action === 'expired' || cp.action === 'renew' ? 'Kirish muddati tugagan'
    : n ? n.title : '';

  return `
    <section class="hero-learn" aria-labelledby="heroTitle">
      <div class="hl-top"><span class="eyebrow">${esc(cp.course.title)}</span>${where && ['lesson', 'quiz'].includes(cp.action) ? `<span class="muted small">${where}</span>` : ''}</div>
      <h1 id="heroTitle">${esc(headline)}</h1>
      ${meta && ['lesson', 'quiz'].includes(cp.action) ? `<p class="muted">${meta}</p>` : ''}
      ${cp.action === 'wait' ? `<p class="muted">Darslar ${esc(cp.access.starts_text)} da ochiladi. O'sha kuni emailingizga havola yuboramiz.</p>` : ''}
      ${cp.action === 'wait_content' ? '<p class="muted">Yangi darslar qo\'shilishi bilan sizga xabar beramiz.</p>' : ''}
      ${cp.action === 'renew' ? `<p class="muted">Progressingiz saqlangan. Uzaytirish: ${esc(cp.course.renewal_text)}.</p>` : ''}
      ${cp.action === 'certificate' ? `<p class="muted">Sertifikat kodi: <b>${esc(cp.certificate.code)}</b> · ${esc(cp.certificate.completed_text)}</p>` : ''}
      <div class="hl-cta">
        ${cp.action === 'renew'
          ? `<button class="btn btn-gold btn-lg" id="renewBtn" type="button">${esc(cp.action_label)}</button>`
          : `<a class="btn btn-gold btn-lg ${disabled ? 'is-disabled' : ''}" ${disabled ? 'aria-disabled="true" tabindex="-1"' : `href="${href}"`}>${esc(cp.action_label)}</a>`}
      </div>
      <div class="hl-progress">
        <div class="progress" role="progressbar" aria-valuemin="0" aria-valuemax="100" aria-valuenow="${cp.percent}" aria-label="Umumiy progress"><i style="width:${cp.percent}%"></i></div>
        <span class="muted small">${cp.done} / ${cp.total} bajarildi · ${cp.percent}%${cp.access.active && cp.access.expires_at ? ` · Kirish ${esc(cp.access.expires_text)} gacha${cp.access.days_left <= 7 ? ` (${cp.access.days_left} kun qoldi)` : ''}` : ''}</span>
      </div>
    </section>`;
}

// ---------- Telegram: kanal, guruh va yordam
function tgHTML() {
  if (!tg) return '';
  if (!tg.eligible || !tg.bot) {
    const c = tg.contact_url || 'https://t.me/azcapital_info';
    return `<section class="panel tg-panel">
      <div class="tg-ic" aria-hidden="true">${TG_ICON}</div>
      <div class="tg-body">
        <h2>Savollaringiz bormi?</h2>
        <p class="sub">Kurslar, to'lov yoki o'qish bo'yicha menejerimiz Telegram'da javob beradi. Kurs kanali, o'quvchilar guruhi va mentor bilan aloqa kursni sotib olgandan keyin shu yerda ochiladi.</p>
        <a class="btn btn-ghost" href="${esc(c)}" target="_blank" rel="noopener">💬 @${esc(c.replace(/^.*t\.me\//, ''))} ga yozish</a>
      </div></section>`;
  }
  const bot = `https://t.me/${encodeURIComponent(tg.bot)}`;
  if (!tg.linked) {
    return `<section class="panel tg-panel">
      <div class="tg-ic" aria-hidden="true">${TG_ICON}</div>
      <div class="tg-body">
        <h2>Telegramni ulang</h2>
        <p class="sub">Kurs kanali, o'quvchilar guruhi va mentor bilan aloqa Telegram orqali. Bir marta ulang — havolalar va yangiliklar o'zi keladi.</p>
        <button class="btn btn-gold" type="button" data-tg="link">📲 Telegramni ulash</button>
      </div></section>`;
  }
  const chats = tg.chats.filter((c) => c.link || c.joined);
  return `<section class="panel tg-panel">
    <div class="tg-ic" aria-hidden="true">${TG_ICON}</div>
    <div class="tg-body">
      <h2>Telegram ulangan${tg.username ? ` <span class="muted small">@${esc(tg.username)}</span>` : ''}</h2>
      ${chats.length ? `<ul class="tg-chats">${chats.map((c) => `<li>
          <span>${c.kind === 'channel' ? '📢' : '💬'} <b>${esc(c.title || c.course)}</b> <span class="muted small">${c.kind === 'channel' ? 'kanal' : 'guruh'} · ${esc(c.course)}</span></span>
          ${c.joined
            ? `<span class="row-gap"><span class="badge">a'zosiz</span>${c.link ? `<a class="btn btn-ghost btn-sm" href="${esc(c.link)}" target="_blank" rel="noopener">Ochish</a>` : ''}</span>`
            : `<a class="btn btn-ghost btn-sm" href="${esc(c.link)}" target="_blank" rel="noopener">Qo'shilish</a>`}
        </li>`).join('')}</ul>
        <p class="sub">"Qo'shilish" bosilgach Telegram'da so'rov yuboring — bot uni darhol tasdiqlaydi.</p>`
      : '<p class="sub">Kurs kanali va guruhi ochilganda havolalar shu yerda va botda paydo bo\'ladi.</p>'}
      <div class="row-gap">
        <a class="btn btn-ghost btn-sm" href="${bot}?start=yordam" target="_blank" rel="noopener">💬 Mentorga yozish</a>
        <button class="link small" type="button" data-tg="link">Boshqa akkauntni ulash</button>
      </div>
    </div></section>`;
}

const TG_ICON = '<svg width="26" height="26" viewBox="0 0 24 24" fill="currentColor"><path d="M21.9 4.3 18.7 19.4c-.2 1.1-.9 1.3-1.8.8l-4.9-3.6-2.4 2.3c-.3.3-.5.5-1 .5l.3-5 9.1-8.2c.4-.4-.1-.6-.6-.2L6.2 13.1l-4.8-1.5c-1-.3-1.1-1 .2-1.5L20.5 2.8c.9-.3 1.7.2 1.4 1.5z"/></svg>';

async function loadTg() {
  try { tg = await rpc(ctx.client, 'tg_status'); } catch { tg = null; }
  const box = document.getElementById('tgBox');
  if (box) { box.innerHTML = tgHTML(); bindTg(); }
}

function bindTg() {
  document.querySelectorAll('[data-tg="link"]').forEach((b) => (b.onclick = async () => {
    b.disabled = true;
    try {
      const r = await rpc(ctx.client, 'tg_link_start');
      location.href = r.url;   // Telegram ilovasi ochiladi → "Start"
    } catch (err) { toast(err.message?.includes('too_many') ? 'Juda ko\'p urinish. Birozdan keyin qayta bosing.' : err.message?.includes('tg_not_eligible') ? 'Telegram orqali ulanish faqat kurs xaridorlari uchun' : serverMsg(err), 'err'); }
    finally { setTimeout(() => (b.disabled = false), 1500); }
  }));
}

// AI Ustoz va paketlar bloki (0024): AI Ustoz paket bilan ochiladi; Paket 2 da options.uz kodi
function ustozHTML() {
  const u = dash.ustoz, pk = dash.packages || [], code = dash.optionsuz_code;
  if (!u?.enabled && !pk.length) return '';
  return `<section class="panel ustoz-panel">
    <div class="panel-head"><div><h2>AI Ustoz</h2>
      <p class="sub">${pk.length ? pk.map((x) => `${esc(x.title)}${x.expires_at ? ` · ${esc(fmtDate(x.expires_at))} gacha` : ''}`).join(' · ') : ''}</p></div>
      ${u?.enabled ? '<a class="btn btn-gold btn-sm" href="/ustoz/">AI Ustozni ochish</a>' : ''}</div>
    <p class="muted small">Replay mashqlari, jurnal, savdo hisobi tahlili va savollaringizga ${u?.tracks?.includes('options') ? 'AX, Stocks va Options' : 'AX'} darslari asosida javob.</p>
    ${code ? `<div class="code-box"><span class="muted small">options.uz kirish kodi (${esc(code.plan)}, ${code.months} oy):</span> <b class="mono">${esc(code.code)}</b>
      <p class="muted small">options.uz'da ro'yxatdan o'tib, shu kodni kiriting.</p></div>` : ''}
  </section>`;
}

function render() {
  if (!dash.courses.length) {
    root.innerHTML = `
      <section class="hero-learn">
        <span class="eyebrow">Mening kursim</span>
        <h1>Hali kursingiz yo'q</h1>
        <p class="muted">Kursni tanlang — to'lovdan keyin u shu yerda darhol ochiladi.</p>
        <div class="hl-cta"><a class="btn btn-gold btn-lg" href="/#kurslar">Kurslarni ko'rish</a></div>
      </section>`;
    return;
  }
  const want = params.get('kurs');
  current = dash.courses.find((c) => c.course.slug === want) || dash.courses[0];

  root.innerHTML = `
    ${dash.courses.length > 1 ? `<nav class="course-switch" aria-label="Kurslarim"><span class="muted small">Kurslarim:</span>
      ${dash.courses.map((c) => `<a href="?kurs=${encodeURIComponent(c.course.slug)}" class="pill ${c === current ? 'on' : ''}" ${c === current ? 'aria-current="page"' : ''}>${esc(c.course.title)} <span class="muted">${c.percent}%</span></a>`).join('')}
    </nav>` : ''}
    ${heroHTML(current)}
    ${ustozHTML()}
    <div id="tgBox">${tgHTML()}</div>
    <section class="panel">
      <div class="panel-head"><div><h2>Kurs dasturi</h2><p class="sub">Har bir dars oldingisini tugatgach ochiladi.</p></div></div>
      ${current.items.length ? syllabusHTML(current.course, current.items, current.next?.item_id) : '<div class="empty">Darslar tez orada qo\'shiladi.</div>'}
    </section>
    <p class="small muted center">Savol yoki muammo bormi? <a class="link" href="${SUPPORT_URL}" target="_blank" rel="noopener">Yordam</a></p>`;

  document.getElementById('renewBtn')?.addEventListener('click', async (e) => {
    e.target.disabled = true;
    try {
      const o = await rpc(ctx.client, 'create_order', { p_course: current.course.id, p_kind: 'renewal' });
      location.assign(o.provider === 'test' ? `/tolov/test/?order=${o.id}` : `/tolov/?order=${o.id}&go=1`);
    } catch (err) { e.target.disabled = false; toast(serverMsg(err), 'err'); }
  });
}

(async () => {
  try {
    ctx = await requireUser();
    if (!ctx) return;
    renderHeader(ctx.profile, 'kabinet');
    dash = await rpc(ctx.client, 'my_dashboard');
    render();
    loadTg();
    // Telegram'dan qaytganda holatni yangilash
    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible' && tg?.eligible) loadTg(); });
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Ma'lumotlarni yuklab bo'lmadi</b>${esc(serverMsg(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button> <a class="btn btn-ghost btn-sm" href="${SUPPORT_URL}" target="_blank" rel="noopener">Yordam</a></div>`;
  }
})();
