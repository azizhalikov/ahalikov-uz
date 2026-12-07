// Ommaviy kurs sahifasi (sotuv sahifasi): /kurs/?c=<slug>
import { optionalUser, renderHeader, renderGuestHeader, esc, toast, rpc, serverMsg, fmtDuration, textToHTML, isConfigured, ICON_CHECK, SUPPORT_URL } from './app.js';

const root = document.getElementById('root');
const slug = new URLSearchParams(location.search).get('c') || '';
const here = () => location.pathname + location.search;
let ctx, page, pkg = null;  // pkg — paket bo'lsa uning tarkibi (package_info)

const LOCK = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" aria-hidden="true"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>';
const PLAY = '<svg width="13" height="13" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M8 5v14l11-7z"/></svg>';
const QUIZ = '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M9 11l3 3 8-8"/><path d="M20 12v7a2 2 0 01-2 2H6a2 2 0 01-2-2V5a2 2 0 012-2h9"/></svg>';

const lines = (t) => String(t || '').split('\n').map((x) => x.replace(/^[-•*]\s*/, '').trim()).filter(Boolean);
const loginUrl = (signup = true) => `/kirish/?next=${encodeURIComponent(here())}${signup ? '&mode=signup' : ''}`;

function notFound(msg = 'Kurs topilmadi') {
  root.innerHTML = `<div class="empty"><b>${esc(msg)}</b>Havola eskirgan bo'lishi mumkin.<br><br><a class="btn btn-ghost btn-sm" href="/#kurslar">← Barcha kurslar</a></div>`;
}

function ctaButton(extraClass = '') {
  const p = page;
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
        <div class="row-gap muted small" style="margin-top:1rem">
          ${pkg ? `<span>Paket · ${pkg.courses.length} ta kurs</span>${pkg.ai_ustoz ? '<span>· AI Ustoz</span>' : ''}` : p.lessons ? `<span>${p.lessons} ta video dars</span>` : '<span>Darslar tayyorlanmoqda</span>'}
          ${p.duration_sec ? `<span>· ${fmtDuration(p.duration_sec)}</span>` : ''}
          ${p.certificate_enabled ? '<span>· Sertifikat</span>' : ''}
        </div>
      </div>
      <aside class="buy-card" aria-label="Xarid">
        ${p.cover_url ? `<img class="cover" src="${esc(p.cover_url)}" alt="">` : ''}
        <div class="price">${esc(priceText)}</div>
        <dl class="facts">
          <dt>Kirish muddati</dt><dd>${accessText}</dd>
          <dt>Boshlanishi</dt><dd>${unpriced ? 'Tez orada e\'lon qilinadi' : startText}</dd>
          ${p.access ? `<dt>Sizda ochiq</dt><dd>${p.access.expires_at ? esc(p.access.expires_text) + ' gacha' : 'Doimiy'}</dd>` : ''}
        </dl>
        ${ctaButton('btn-block')}
        ${pkg?.upgrade?.available && p.cta !== 'enter' ? `<button class="btn btn-ghost btn-block" style="margin-top:10px" type="button" data-cta="upgrade">«${esc(pkg.upgrade.from_title)}» dan o'tish — ${esc(pkg.upgrade.price_text)}</button>
          <p class="muted small" style="margin-top:.4rem">Sizda «${esc(pkg.upgrade.from_title)}» bor: faqat farqini to'laysiz, muddat o'sha paket bilan bir kunda tugaydi.</p>` : ''}
        ${p.cta === 'pending' ? '<p class="muted small" style="margin-top:.6rem">To\'lovingiz tekshirilmoqda. Qayta to\'lash shart emas.</p>' : ''}
        ${p.cta === 'unavailable' ? `<p class="muted small" style="margin-top:.6rem">Onlayn to'lov tez orada yoqiladi. Savollar: <a href="${esc(p.support_url && !/azizhalikov/i.test(p.support_url) ? p.support_url : SUPPORT_URL)}" target="_blank" rel="noopener" class="link">Telegram</a></p>` : ''}
        ${firstFree && !p.access ? `<a class="btn btn-ghost btn-block" style="margin-top:10px" href="${ctx.user ? `/oqish/?c=${encodeURIComponent(p.slug)}&dars=${firstFree.id}` : loginUrl()}">${PLAY} Bepul darsni ko'rish</a>` : ''}
      </aside>
    </div>

    <div class="course-body">
      ${p.description ? `<section class="panel"><h2>Kurs haqida</h2><div class="lesson-body">${textToHTML(p.description)}</div></section>` : ''}
      ${audHTML()}
      ${out.length ? `<section class="panel"><h2>Kurs oxirida siz</h2><ul class="ticks">${out.map((x) => `<li>${ICON_CHECK}<span>${esc(x)}</span></li>`).join('')}</ul></section>` : ''}
      ${pkg ? `<section class="panel"><h2>Paket tarkibi</h2>
        <ul class="ticks">${pkg.courses.map((k) => `<li>${ICON_CHECK}<span><a class="link" href="/kurs/?c=${encodeURIComponent(k.slug)}">${esc(k.title)}</a>${k.subtitle ? ` <span class="muted small">— ${esc(k.subtitle)}</span>` : ''}</span></li>`).join('')}
          ${pkg.ai_ustoz ? `<li>${ICON_CHECK}<span><b>AI Ustoz</b> <span class="muted small">— savollaringizga faqat shu paketdagi darslar asosida javob beradi; Replay mashqlari, jurnal va savdo hisobi tahlili</span></span></li>` : ''}
          ${pkg.gives_optionsuz ? `<li>${ICON_CHECK}<span><b>options.uz'dan foydalanish huquqi</b> <span class="muted small">— kabinetingizda kirish kodi beriladi</span></span></li>` : ''}
        </ul></section>` : ''}
      ${pkg ? '' : `<section class="panel">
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
      </section>`}
    </div>
    <div class="sticky-cta">
      <div><b>${esc(priceText)}</b><span class="muted small">${accessText}</span></div>
      ${ctaButton()}
    </div>`;

  root.querySelectorAll('[data-cta]').forEach((b) => (b.onclick = () => act(b.dataset.cta, b)));
}

async function act(cta, btn) {
  const c = ctx.client;
  btn.disabled = true;
  try {
    if (cta === 'enter') return location.assign(pkg ? '/kabinet/' : `/oqish/?c=${encodeURIComponent(page.slug)}`);
    if (cta === 'pending') return location.assign(`/tolov/?order=${page.pending_order}`);
    if (cta === 'free') {
      await rpc(c, 'enroll_free', { p_course: page.id });
      return location.assign(`/oqish/?c=${encodeURIComponent(page.slug)}`);
    }
    if (cta === 'buy' || cta === 'renew' || cta === 'upgrade') {
      const order = await rpc(c, 'create_order', { p_course: page.id, p_kind: cta === 'renew' ? 'renewal' : cta === 'upgrade' ? 'upgrade' : 'purchase' });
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
    pkg = await rpc(ctx.client, 'package_info', { p_slug: slug }).catch(() => null);
    document.title = `${page.title} — Aziz Halikov`;
    document.querySelector('meta[name=description]')?.setAttribute('content', (page.subtitle || page.title).slice(0, 160));
    render();
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Kursni yuklab bo'lmadi</b>${esc(serverMsg(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button></div>`;
  }
})();
