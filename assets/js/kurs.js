import { requireUser, renderHeader, esc, toast, errText, videoEmbed, textToHTML, ICON_CHECK } from './app.js';

const root = document.getElementById('root');
const params = new URLSearchParams(location.search);
const slug = params.get('c') || '';
let ctx, course, outline, full, done, hasAccess;

const LOCK = '<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>';

function notFound(msg = 'Kurs topilmadi') {
  root.innerHTML = `<div class="empty"><b>${esc(msg)}</b>Havola eskirgan bo'lishi mumkin.<br><br><a class="btn btn-ghost btn-sm" href="/kabinet/">← Kabinetga qaytish</a></div>`;
}

async function load() {
  const { client, user, profile } = ctx;
  const c = await client.from('courses').select('*').eq('slug', slug).maybeSingle();
  if (c.error) throw c.error;
  course = c.data;
  if (!course) return false;

  const [o, l, p, e] = await Promise.all([
    client.rpc('course_outline', { p_slug: slug }),
    client.from('lessons').select('*').eq('course_id', course.id).order('position').order('created_at'),
    client.from('lesson_progress').select('lesson_id').eq('user_id', user.id),
    client.from('enrollments').select('id').eq('user_id', user.id).eq('course_id', course.id).eq('status', 'active').maybeSingle(),
  ]);
  for (const r of [o, l, p, e]) if (r.error) throw r.error;

  hasAccess = profile.role === 'admin' || Boolean(e.data);
  full = new Map(l.data.filter((x) => x.published || profile.role === 'admin').map((x) => [x.id, x]));
  // Admin chop etilmagan darslarni ham ko'radi
  outline = profile.role === 'admin'
    ? l.data.map(({ id, module, title, position, duration_min, is_preview, published }) => ({ id, module, title, position, duration_min, is_preview, published }))
    : o.data;
  done = new Set(p.data.map((x) => x.lesson_id));
  return true;
}

function pickLesson() {
  const want = params.get('l');
  if (want && full.has(want)) return want;
  const open = outline.filter((x) => full.has(x.id));
  return (open.find((x) => !done.has(x.id)) || open[0])?.id || null;
}

function render(currentId) {
  const total = outline.length;
  const doneCount = outline.filter((x) => done.has(x.id)).length;
  const pct = total ? Math.round((doneCount / total) * 100) : 0;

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

  const banner = hasAccess ? '' : `
    <div class="notice info" style="margin-bottom:22px">Siz hali bu kursga yozilmagansiz. ${outline.some((x) => full.has(x.id)) ? 'Bepul darslarni ko\'rishingiz mumkin. ' : ''}Kursga yozilish uchun <a href="https://t.me/azizhalikov" target="_blank" rel="noopener" style="text-decoration:underline">Telegram orqali bog'laning</a>.</div>`;

  root.innerHTML = `
    <div style="margin-bottom:22px">
      <a href="/kabinet/" class="muted" style="font-size:.88rem">← Kabinet</a>
      <h1 style="font-size:clamp(1.6rem,3vw,2.2rem);margin:.4rem 0 .3rem">${esc(course.title)}</h1>
      <p class="muted">${esc(course.level)}${total ? ` · ${total} dars` : ''}${hasAccess && total ? ` · ${pct}% tugatildi` : ''}</p>
      ${hasAccess && total ? `<div class="progress" style="max-width:360px;margin-top:10px"><i style="width:${pct}%"></i></div>` : ''}
    </div>
    ${banner}
    ${total ? `
    <div class="course-layout">
      <aside class="panel lesson-list" aria-label="Darslar ro'yxati">${listHTML}</aside>
      <section id="lessonPane">${lessonHTML(currentId)}</section>
    </div>` : `
    <div class="panel">
      <p class="lesson-body">${esc(course.description)}</p>
      <div class="empty" style="margin-top:20px"><b>Darslar tayyorlanmoqda</b>Kurs ochilganda bu yerda darslar paydo bo'ladi.</div>
    </div>`}`;

  root.querySelectorAll('[data-l]').forEach((b) => (b.onclick = () => go(b.dataset.l)));
  bindLesson(currentId);
}

function lessonHTML(id) {
  if (!id) {
    return `<div class="panel"><div class="empty"><b>Darslar yopiq</b>Kursga yozilganingizdan keyin barcha darslar ochiladi.</div></div>`;
  }
  const l = full.get(id);
  const idx = outline.findIndex((x) => x.id === id);
  const nextOpen = outline.slice(idx + 1).find((x) => full.has(x.id));
  const video = videoEmbed(l.video_url);
  const isDone = done.has(id);
  return `
    ${video ? `<div class="video">${video}</div>` : ''}
    <div class="panel">
      ${l.module ? `<span class="eyebrow">${esc(l.module)}</span>` : ''}
      <h2 style="margin:.3rem 0 1rem">${esc(l.title)}</h2>
      <div class="lesson-body">${textToHTML(l.body) || (video ? '' : '<p class="muted">Bu dars uchun material hali joylanmagan.</p>')}</div>
      <div style="display:flex;gap:10px;flex-wrap:wrap;margin-top:26px;padding-top:20px;border-top:1px solid var(--line)">
        <button class="btn ${isDone ? 'btn-ok' : 'btn-gold'}" id="doneBtn" type="button">${isDone ? ICON_CHECK + ' Tugatilgan' : 'Darsni tugatdim'}</button>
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

function go(id) {
  params.set('l', id);
  history.replaceState(null, '', '?' + params.toString());
  render(id);
  window.scrollTo({ top: 0, behavior: 'smooth' });
}

(async () => {
  try {
    if (!/^[a-z0-9-]+$/.test(slug)) {
      ctx = await requireUser();
      if (!ctx) return;
      renderHeader(ctx.profile, 'kurs');
      return notFound();
    }
    ctx = await requireUser();
    if (!ctx) return;
    renderHeader(ctx.profile, 'kurs');
    if (!(await load())) return notFound();
    document.title = `${course.title} — Aziz Halikov`;
    render(pickLesson());
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Kursni yuklab bo'lmadi</b>${esc(errText(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button></div>`;
  }
})();
