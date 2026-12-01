import { optionalUser, renderHeader, renderGuestHeader, esc, toast, errText, videoEmbed, textToHTML, ICON_CHECK, isConfigured } from './app.js';

const root = document.getElementById('root');
const params = new URLSearchParams(location.search);
const slug = params.get('c') || '';
const here = () => location.pathname + location.search;
let ctx, course, outline, full, done, hasAccess, onWaitlist;

const LOCK = '<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>';
const STATUS = { soon: '<span class="badge soon">Tez kunda</span>', open: '<span class="badge">Ochiq</span>', draft: '<span class="badge gray">Qoralama</span>', archived: '<span class="badge red">Arxiv</span>' };
const loginHref = () => '/kirish/?next=' + encodeURIComponent(here());

function notFound(msg = 'Kurs topilmadi') {
  root.innerHTML = `<div class="empty"><b>${esc(msg)}</b>Havola eskirgan bo'lishi mumkin.<br><br><a class="btn btn-ghost btn-sm" href="/">← Bosh sahifa</a></div>`;
}

async function load() {
  const { client, user, profile } = ctx;
  const isAdmin = profile?.role === 'admin';
  const c = await client.from('courses').select('*').eq('slug', slug).maybeSingle();
  if (c.error) throw c.error;
  course = c.data;
  if (!course) return false;

  const jobs = [
    client.rpc('course_outline', { p_slug: slug }),
    client.from('lessons').select('*').eq('course_id', course.id).order('position').order('created_at'),
  ];
  if (user) {
    jobs.push(
      client.from('lesson_progress').select('lesson_id').eq('user_id', user.id),
      client.from('enrollments').select('id').eq('user_id', user.id).eq('course_id', course.id).eq('status', 'active').maybeSingle(),
      client.from('waitlist').select('course_id').eq('user_id', user.id).eq('course_id', course.id).maybeSingle(),
    );
  }
  const res = await Promise.all(jobs);
  for (const r of res) if (r.error) throw r.error;
  const [o, l, p, e, w] = res;

  hasAccess = isAdmin || Boolean(e?.data);
  onWaitlist = Boolean(w?.data);
  full = new Map(l.data.filter((x) => x.published || isAdmin).map((x) => [x.id, x]));
  outline = isAdmin
    ? l.data.map(({ id, module, title, position, duration_min, is_preview, published }) => ({ id, module, title, position, duration_min, is_preview, published }))
    : o.data;
  done = new Set(p ? p.data.map((x) => x.lesson_id) : []);
  return true;
}

function pickLesson() {
  const want = params.get('l');
  if (want && full.has(want)) return want;
  if (!hasAccess) return null; // mehmon/yozilmagan — avval kurs haqida sahifa
  const open = outline.filter((x) => full.has(x.id));
  return (open.find((x) => !done.has(x.id)) || open[0])?.id || null;
}

function ctaHTML() {
  if (hasAccess) return '';
  const user = ctx.user;
  const freeCount = outline.filter((x) => full.has(x.id)).length;
  let action;
  if (!user) {
    action = `<a class="btn btn-gold" href="${loginHref()}">Ro'yxatdan o'tish — bepul</a>`;
  } else if (course.status === 'soon') {
    action = `<button class="btn ${onWaitlist ? 'btn-ok' : 'btn-gold'}" id="wlBtn" type="button">${onWaitlist ? ICON_CHECK + ' Ochilganda xabar beramiz' : '🔔 Ochilganda xabar berish'}</button>`;
  } else {
    action = `<a class="btn btn-gold" href="https://t.me/azizhalikov" target="_blank" rel="noopener">Kursga yozilish (Telegram)</a>`;
  }
  const text = !user
    ? `Bir bosishda Google orqali ro'yxatdan o'ting${freeCount ? ` — ${freeCount} ta bepul dars darhol ochiladi` : ''}.${course.status === 'soon' ? ' Kurs ochilganda birinchi bo\'lib xabar olasiz.' : ' Progressingiz saqlanadi.'}`
    : course.status === 'soon'
      ? 'Kurs tayyorlanmoqda. Ochilishi bilan sizga birinchi bo\'lib xabar beramiz.'
      : `Siz hali bu kursga yozilmagansiz.${freeCount ? ' Bepul darslarni hozir ko\'rishingiz mumkin.' : ''}`;
  return `<div class="panel cta-box"><div><b>${!user ? 'Kursni boshlash uchun' : course.status === 'soon' ? 'Tez kunda' : 'Kursga kirish'}</b><p>${text}</p></div>${action}</div>`;
}

function render(currentId) {
  const total = outline.length;
  const doneCount = outline.filter((x) => done.has(x.id)).length;
  const pct = total ? Math.round((doneCount / total) * 100) : 0;
  const totalMin = outline.reduce((s, x) => s + (x.duration_min || 0), 0);
  const modules = new Set(outline.map((x) => x.module).filter(Boolean)).size;

  let lastMod = null;
  const listHTML = outline.map((x, i) => {
    const can = full.has(x.id);
    const mod = x.module && x.module !== lastMod ? `<div class="mod">${esc(x.module)}</div>` : '';
    lastMod = x.module || lastMod;
    const cls = ['l-item', can ? '' : 'locked', x.id === currentId ? 'on' : '', done.has(x.id) ? 'done' : ''].join(' ');
    return `${mod}<button class="${cls}" type="button" ${can ? `data-l="${x.id}"` : 'disabled'}>
      <span class="dot">${done.has(x.id) ? ICON_CHECK.replace(/16/g, '12') : can ? i + 1 : LOCK}</span>
      <span>${esc(x.title)}${x.published === false ? ' <span class="badge gray">draft</span>' : ''}${!hasAccess && x.is_preview ? ' <span class="badge blue">bepul</span>' : ''}</span>
      ${x.duration_min ? `<span class="dur">${x.duration_min} daq</span>` : ''}
    </button>`;
  }).join('');

  const meta = [esc(course.level), total ? `${total} dars` : '', modules > 1 ? `${modules} modul` : '', totalMin ? (totalMin < 60 ? `${totalMin} daqiqa video` : `${Math.floor(totalMin / 60)} soat ${totalMin % 60 ? (totalMin % 60) + ' daqiqa ' : ''}video`) : '']
    .filter(Boolean).join(' · ');

  root.innerHTML = `
    <div style="margin-bottom:22px">
      <a href="${ctx.user ? '/kabinet/' : '/#kurslar'}" class="muted" style="font-size:.88rem">← ${ctx.user ? 'Kabinet' : 'Barcha kurslar'}</a>
      <div style="display:flex;gap:12px;align-items:center;flex-wrap:wrap;margin:.5rem 0 .3rem">
        <h1 style="font-size:clamp(1.6rem,3vw,2.3rem)">${esc(course.title)}</h1>${STATUS[course.status] || ''}
      </div>
      <p class="muted">${meta}${hasAccess && total ? ` · ${pct}% tugatildi` : ''}</p>
      ${hasAccess && total ? `<div class="progress" style="max-width:360px;margin-top:10px"><i style="width:${pct}%"></i></div>` : ''}
      ${!currentId && course.description ? `<p class="lead-text">${esc(course.description)}</p>` : ''}
    </div>
    ${ctaHTML()}
    ${total ? `
    <div class="course-layout">
      <aside class="panel lesson-list" aria-label="Darslar ro'yxati"><div class="mod" style="margin-top:0">Kurs mundarijasi</div>${listHTML}</aside>
      <section id="lessonPane">${lessonHTML(currentId)}</section>
    </div>` : `
    <div class="panel"><div class="empty"><b>Darslar tayyorlanmoqda</b>Mundarija tez orada shu yerda paydo bo'ladi.</div></div>`}`;

  root.querySelectorAll('[data-l]').forEach((b) => (b.onclick = () => go(b.dataset.l)));
  bindLesson(currentId);
  bindCta();
}

function lessonHTML(id) {
  if (!id) {
    const free = outline.filter((x) => full.has(x.id));
    return `<div class="panel">
      <h2 style="margin-bottom:.6rem">Bu kursda nimalarni o'rganasiz</h2>
      <div class="lesson-body">${textToHTML(course.description) || '<p>Kurs tavsifi tez orada qo\'shiladi.</p>'}</div>
      ${free.length ? `<div style="margin-top:22px;padding-top:18px;border-top:1px solid var(--line)"><button class="btn btn-gold" type="button" data-l="${free[0].id}">▶ Bepul darsni ko'rish</button></div>`
        : `<p class="muted" style="margin-top:18px;font-size:.9rem">${LOCK} Darslar kursga yozilgandan keyin ochiladi.</p>`}
    </div>`;
  }
  const l = full.get(id);
  const idx = outline.findIndex((x) => x.id === id);
  const nextOpen = outline.slice(idx + 1).find((x) => full.has(x.id));
  const video = videoEmbed(l.video_url);
  const isDone = done.has(id);
  const doneBtn = ctx.user
    ? `<button class="btn ${isDone ? 'btn-ok' : 'btn-gold'}" id="doneBtn" type="button">${isDone ? ICON_CHECK + ' Tugatilgan' : 'Darsni tugatdim'}</button>`
    : `<a class="btn btn-gold" href="${loginHref()}">Progressni saqlash uchun kiring</a>`;
  return `
    ${video ? `<div class="video">${video}</div>` : ''}
    <div class="panel">
      ${l.module ? `<span class="eyebrow">${esc(l.module)}</span>` : ''}
      <h2 style="margin:.3rem 0 1rem">${esc(l.title)}</h2>
      <div class="lesson-body">${textToHTML(l.body) || (video ? '' : '<p class="muted">Bu dars uchun material hali joylanmagan.</p>')}</div>
      <div style="display:flex;gap:10px;flex-wrap:wrap;margin-top:26px;padding-top:20px;border-top:1px solid var(--line)">
        ${doneBtn}
        ${nextOpen ? `<button class="btn btn-ghost" type="button" data-next="${nextOpen.id}">Keyingi dars →</button>` : ''}
      </div>
    </div>`;
}

function bindLesson(id) {
  const btn = document.getElementById('doneBtn');
  if (btn) btn.onclick = async () => {
    const { client, user } = ctx;
    btn.disabled = true;
    const was = done.has(id);
    const { error } = was
      ? await client.from('lesson_progress').delete().eq('user_id', user.id).eq('lesson_id', id)
      : await client.from('lesson_progress').insert({ user_id: user.id, lesson_id: id });
    if (error && error.code !== '23505') {
      btn.disabled = false;
      return toast(errText(error), 'err');
    }
    was ? done.delete(id) : done.add(id);
    if (!was) toast('Ajoyib! Dars tugatildi ✓', 'ok');
    render(id);
  };
  root.querySelector('[data-next]')?.addEventListener('click', (e) => go(e.currentTarget.dataset.next));
}

function bindCta() {
  const b = document.getElementById('wlBtn');
  if (!b) return;
  b.onclick = async () => {
    const { client, user } = ctx;
    b.disabled = true;
    const { error } = onWaitlist
      ? await client.from('waitlist').delete().eq('user_id', user.id).eq('course_id', course.id)
      : await client.from('waitlist').insert({ user_id: user.id, course_id: course.id });
    if (error && error.code !== '23505') { b.disabled = false; return toast(errText(error), 'err'); }
    onWaitlist = !onWaitlist;
    toast(onWaitlist ? 'Kurs ochilganda sizga xabar beramiz' : 'Ro\'yxatdan olib tashlandi', 'ok');
    render(params.get('l'));
  };
}

function go(id) {
  params.set('l', id);
  history.replaceState(null, '', '?' + params.toString());
  render(id);
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

(async () => {
  try {
    if (!isConfigured()) { renderGuestHeader(here()); return notFound('Platforma tez orada ishga tushadi'); }
    ctx = await optionalUser();
    ctx.user ? renderHeader(ctx.profile, 'kurs') : renderGuestHeader(here());
    if (!/^[a-z0-9-]+$/.test(slug)) return notFound();
    if (!(await load())) return notFound();
    document.title = `${course.title} — Aziz Halikov`;
    document.querySelector('meta[name=description]')?.setAttribute('content', (course.description || course.title).slice(0, 160));
    render(pickLesson());
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Kursni yuklab bo'lmadi</b>${esc(errText(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button></div>`;
  }
})();
