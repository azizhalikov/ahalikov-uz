// O'quvchi kabineti: bitta asosiy tugma (server holatiga qarab), progress va dastur.
import { requireUser, renderHeader, esc, rpc, serverMsg, toast, fmtTime, SUPPORT_URL } from './app.js';
import { itemHref, syllabusHTML } from './syllabus.js';

const root = document.getElementById('root');
const params = new URLSearchParams(location.search);
let ctx, dash, current;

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
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Ma'lumotlarni yuklab bo'lmadi</b>${esc(serverMsg(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button> <a class="btn btn-ghost btn-sm" href="${SUPPORT_URL}" target="_blank" rel="noopener">Yordam</a></div>`;
  }
})();
