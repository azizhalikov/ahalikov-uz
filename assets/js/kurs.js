// Ommaviy kurs sahifasi (sotuv sahifasi): /kurs/?c=<slug>
import { optionalUser, renderHeader, renderGuestHeader, esc, toast, rpc, serverMsg, fmtDuration, textToHTML, isConfigured, ICON_CHECK } from './app.js';

const root = document.getElementById('root');
const slug = new URLSearchParams(location.search).get('c') || '';
const here = () => location.pathname + location.search;
let ctx, page;

const LOCK = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>';
const PLAY = '<svg width="13" height="13" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M8 5v14l11-7z"/></svg>';
const QUIZ = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M9 11l3 3 8-8"/><path d="M20 12v7a2 2 0 01-2 2H6a2 2 0 01-2-2V5a2 2 0 012-2h9"/></svg>';

const lines = (t) => String(t || '').split('\n').map((x) => x.replace(/^[-•*]\s*/, '').trim()).filter(Boolean);
const loginUrl = (signup = true) => `/kirish/?next=${encodeURIComponent(here())}${signup ? '&mode=signup' : ''}`;

function notFound(msg = 'Kurs topilmadi') {
  root.innerHTML = `<div class="empty"><b>${esc(msg)}</b>Havola eskirgan bo'lishi mumkin.<br><br><a class="btn btn-ghost btn-sm" href="/#kurslar">← Barcha kurslar</a></div>`;
}

// Kursga yozilgan o'quvchi uchun: davom ettirish yoki birinchi kirish (my_course — server holati)
let progress = null;
function ctaButton(extraClass = '') {
  const p = page;
  if (p.cta === 'enter' && progress) {
    const n = progress.next;
    const started = progress.done > 0 || progress.items.some((i) => i.status === 'in_progress');
    const href = n ? `/oqish/?c=${encodeURIComponent(p.slug)}&${n.item_type === 'quiz' ? 'test' : 'dars'}=${n.item_id}` : `/kabinet/?kurs=${encodeURIComponent(p.slug)}`;
    return `<a class="btn btn-gold ${extraClass}" href="${href}">${started ? 'Darsni davom ettirish' : 'Kursga kirish'}</a>`;
  }
  if ((p.cta === 'free' || p.cta === 'login') && p.price_minor === 0 && p.sale_status === 'on_sale') {
    return p.cta === 'login'
      ? `<a class="btn btn-gold ${extraClass}" href="${loginUrl()}">Bepul boshlash</a>`
      : `<button class="btn btn-gold ${extraClass}" type="button" data-cta="free">Bepul boshlash</button>`;
  }
  if (p.cta === 'closed' && p.lessons === 0) {
    return ctx.user
      ? `<button class="btn btn-gold ${extraClass}" type="button" data-cta="waitlist">🔔 Ochilganda xabar berish</button>`
      : `<a class="btn btn-gold ${extraClass}" href="${loginUrl()}">Ochilganda xabar olish</a>`;
  }
  const disabled = ['closed', 'unavailable', 'expired'].includes(p.cta);
  if (p.cta === 'login') return `<a class="btn btn-gold ${extraClass}" href="${loginUrl()}">${esc(p.cta_label)}</a>`;
  return `<button class="btn btn-gold ${extraClass}" type="button" data-cta="${p.cta}" ${disabled ? 'disabled' : ''}>${esc(p.cta_label)}</button>`;
}

// "Kimlar uchun": "> ..." qatori — kirish matni; "Sarlavha — izoh" qatori — karta; boshqa qatorlar — oddiy band
function audHTML() {
  const raw = String(page.audience || '').split('\n').map((x) => x.trim()).filter(Boolean);
  if (!raw.length) return '';
  const lead = raw.filter((x) => x.startsWith('>')).map((x) => x.replace(/^>\s*/, ''));
  const items = raw.filter((x) => !x.startsWith('>')).map((x) => x.replace(/^[-•*]\s*/, ''));
  return `<section class="panel aud-panel"><h2>Kimlar uchun?</h2>
    ${lead.map((x) => `<p class="aud-lead">${esc(x)}</p>`).join('')}
    <div class="aud-grid">${items.map((x) => {
      const i = x.indexOf(' — ');
      return i > 0
        ? `<div class="aud-card">${ICON_CHECK}<div><b>${esc(x.slice(0, i))}</b><p>${esc(x.slice(i + 3))}</p></div></div>`
        : `<div class="aud-card">${ICON_CHECK}<div><p>${esc(x)}</p></div></div>`;
    }).join('')}</div></section>`;
}

function render() {
  const p = page;
  const accessText = p.access_days ? `${p.access_days} kun` : 'Doimiy';
  const startText = p.start_mode === 'date'
    ? `${p.start_text} (${p.timezone === 'Asia/Tashkent' ? 'Toshkent vaqti' : esc(p.timezone)})` : (p.price_minor > 0 ? 'To\'lovdan keyin darhol' : 'Ro\'yxatdan o\'tgach darhol');
  const aud = lines(p.audience), out = lines(p.outcomes);
  // Narx hali qo'yilmagan, sotuvga chiqmagan kurs "Bepul" bo'lib ko'rinmasin
  const unpriced = p.price_minor === 0 && p.sale_status !== 'on_sale';
  const priceText = unpriced ? 'Narxi tez orada' : p.price_text;
  const firstFree = p.syllabus.flatMap((m) => m.items).find((i) => i.type === 'lesson' && i.free);
  const quizzes = p.syllabus.flatMap((m) => m.items).filter((i) => i.type === 'quiz').length;
  const forWhom = String(p.audience || '').split('\n').map((x) => x.trim()).find((x) => x.startsWith('>'))?.replace(/^>\s*/, '') || '';

  root.innerHTML = `
    <div class="course-hero">
      <div>
        <a href="/#kurslar" class="muted small">← Barcha kurslar</a>
        <div class="row-gap" style="margin:.7rem 0 .4rem">
          ${p.level ? `<span class="badge gray">${esc(p.level)}</span>` : ''}
          ${p.is_demo ? '<span class="badge blue">DEMO kurs</span>' : ''}
          ${p.graduated ? `<span class="badge">${ICON_CHECK} Tugatilgan</span>` : ''}
        </div>
        <h1 class="course-title">${esc(p.title)}</h1>
        ${p.subtitle ? `<p class="lead-text">${esc(p.subtitle)}</p>` : ''}
        ${forWhom ? `<p class="for-whom"><b>Kimga mos:</b> ${esc(forWhom)}</p>` : ''}
        ${out[0] ? `<p class="for-whom"><b>Natija:</b> ${esc(out[0])}</p>` : ''}
        <div class="course-meta">
          ${p.lessons ? `<span>${p.lessons} ta video</span>` : `<span>${p.syllabus.length} ta mavzu · darslar tayyorlanmoqda</span>`}
          ${quizzes ? `<span>${quizzes} ta test</span>` : ''}
          ${p.duration_sec ? `<span>${fmtDuration(p.duration_sec)}</span>` : ''}
        </div>
        <div class="hero-cta-m">${ctaButton('btn-block btn-lg')}</div>
      </div>
      <aside class="buy-card" aria-label="Xarid">
        ${p.cover_url ? `<img class="cover" src="${esc(p.cover_url)}" alt="">` : ''}
        <div class="price">${esc(priceText)}</div>
        <dl class="facts">
          ${p.access
            ? `<dt>Sizda ochiq</dt><dd>${p.access.expires_at ? esc(p.access.expires_text) + ' gacha' : 'Doimiy'}</dd>`
            : `<dt>Kirish muddati</dt><dd>${accessText}</dd>
               <dt>Boshlanishi</dt><dd>${unpriced ? 'Tez orada e\'lon qilinadi' : startText}</dd>`}
        </dl>
        <div class="buy-cta">${ctaButton('btn-block')}</div>
        ${p.cta === 'pending' ? '<p class="muted small" style="margin-top:.6rem">To\'lovingiz tekshirilmoqda. Qayta to\'lash shart emas.</p>' : ''}
        ${p.cta === 'unavailable' ? `<p class="muted small" style="margin-top:.6rem">Onlayn to'lov tez orada yoqiladi. Savollar: <a href="${esc(p.support_url)}" target="_blank" rel="noopener" class="link">Telegram</a></p>` : ''}
        ${firstFree && !p.access ? `<a class="btn btn-ghost btn-block" style="margin-top:10px" href="${ctx.user ? `/oqish/?c=${encodeURIComponent(p.slug)}&dars=${firstFree.id}` : loginUrl()}">${PLAY} Bepul darsni ko'rish</a>` : ''}
      </aside>
    </div>

    <div class="course-body">
      ${p.description ? `<section class="panel"><h2>Kurs haqida</h2><div class="lesson-body">${textToHTML(p.description)}</div></section>` : ''}
      ${audHTML()}
      ${out.length ? `<section class="panel"><h2>Kurs oxirida siz</h2><ul class="ticks">${out.map((x) => `<li>${ICON_CHECK}<span>${esc(x)}</span></li>`).join('')}</ul></section>` : ''}
      ${/option/i.test(p.slug + ' ' + p.title) ? `<section class="panel risk-note">
        <h2>Risk haqida</h2>
        <p>Kursda faqat <b>maksimal zarari savdoga kirishdan oldin aniq hisoblanadigan</b> strategiyalar o'rgatiladi: Call va Put sotib olish, vertikal spredlar, iron condor va butterfly, aksiya bilan himoyalangan pozitsiyalar (covered call, cash-secured put, protective put). Himoyasiz (naked) option sotish kabi zarari cheklanmagan strategiyalar dasturga kirmaydi.</p>
      </section>` : ''}
      <section class="panel">
        <h2>Dars dasturi</h2>
        ${p.syllabus.length ? p.syllabus.map((m, i) => `
          <details class="syl-mod" ${i === 0 ? 'open' : ''}>
            <summary><span>${esc(m.title)}</span><span class="muted small">${m.items.length ? `${m.items.filter((x) => x.type === 'lesson').length} dars` : 'tayyorlanmoqda'}</span></summary>
            ${!m.items.length && m.summary ? `<ul class="syl-plan">${lines(m.summary).map((t) => `<li><span class="ic">${LOCK}</span><span class="t">${esc(t)}</span></li>`).join('')}</ul>` : ''}
            <ul>${m.items.map((it) => `<li>
                <span class="ic">${it.type === 'quiz' ? QUIZ : it.free ? PLAY : LOCK}</span>
                <span class="t">${esc(it.title)}${it.type === 'quiz' ? ` <span class="muted small">· ${it.questions} savol${it.required ? '' : ' · mashq'}</span>` : ''}</span>
                ${it.free ? '<span class="badge blue">bepul</span>' : ''}
                ${it.duration_sec ? `<span class="muted small">${fmtDuration(it.duration_sec)}</span>` : ''}
              </li>`).join('')}</ul>
          </details>`).join('') : '<div class="empty">Dastur tez orada e\'lon qilinadi.</div>'}
      </section>
    </div>
    <div class="sticky-cta">
      <div><b>${esc(p.access ? p.title : priceText)}</b></div>
      ${ctaButton()}
    </div>`;

  root.querySelectorAll('[data-cta]').forEach((b) => (b.onclick = () => act(b.dataset.cta, b)));
  // Pastki tugma faqat yuqoridagi asosiy tugma ko'rinmay qolganda chiqadi (ikki tugma bir vaqtda ko'rinmasin)
  const top = root.querySelector('.hero-cta-m'), sticky = root.querySelector('.sticky-cta');
  if (top && sticky && 'IntersectionObserver' in window) {
    new IntersectionObserver(([e]) => sticky.classList.toggle('off', e.isIntersecting)).observe(top);
  }
}

async function act(cta, btn) {
  const c = ctx.client;
  btn.disabled = true;
  try {
    if (cta === 'enter') return location.assign(`/oqish/?c=${encodeURIComponent(page.slug)}`);
    if (cta === 'pending') return location.assign(`/tolov/?order=${page.pending_order}`);
    if (cta === 'free') {
      await rpc(c, 'enroll_free', { p_course: page.id });
      return location.assign(`/oqish/?c=${encodeURIComponent(page.slug)}`);
    }
    if (cta === 'buy' || cta === 'renew') {
      const order = await rpc(c, 'create_order', { p_course: page.id, p_kind: cta === 'renew' ? 'renewal' : 'purchase' });
      if (order.provider === 'test') return location.assign(`/tolov/test/?order=${order.id}`);
      return location.assign(`/tolov/?order=${order.id}&go=1`);
    }
    if (cta === 'waitlist') {
      const { error } = await c.from('waitlist').insert({ user_id: ctx.user.id, course_id: page.id });
      if (error && error.code !== '23505') throw error;
      btn.innerHTML = `${ICON_CHECK} Ochilganda xabar beramiz`;
      btn.classList.replace('btn-gold', 'btn-ok');
      return toast('Kurs ochilganda sizga xabar beramiz', 'ok');
    }
  } catch (e) {
    toast(serverMsg(e), 'err');
    btn.disabled = false;
  }
}

(async () => {
  try {
    if (!isConfigured()) { renderGuestHeader(here()); return notFound('Platforma tez orada ishga tushadi'); }
    ctx = await optionalUser();
    ctx.user ? renderHeader(ctx.profile, '') : renderGuestHeader(here());
    if (!/^[a-z0-9-]+$/.test(slug)) return notFound();
    page = await rpc(ctx.client, 'course_page', { p_slug: slug });
    if (!page) return notFound();
    if (page.cta === 'enter') progress = await rpc(ctx.client, 'my_course', { p_slug: slug }).catch(() => null);
    document.title = `${page.title} — Aziz Halikov`;
    document.querySelector('meta[name=description]')?.setAttribute('content', (page.subtitle || page.title).slice(0, 160));
    render();
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Kursni yuklab bo'lmadi</b>${esc(serverMsg(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button></div>`;
  }
})();
