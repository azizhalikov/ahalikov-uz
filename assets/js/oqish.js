// Dars va test sahifasi: /oqish/?c=<slug>&dars=<id> | &test=<id>
// Progress serverda hisoblanadi: brauzer faqat "qaysi oraliqlar ko'rildi" degan signal yuboradi.
import { requireUser, renderHeader, esc, rpc, serverMsg, toast, fmtTime, fmtDuration, textToHTML, ICON_CHECK, SUPPORT_URL } from './app.js';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';
import { syllabusHTML, itemHref } from './syllabus.js';

const root = document.getElementById('root');
const params = new URLSearchParams(location.search);
const slug = params.get('c') || '';
let ctx, cp, tracker = null;

const isAdmin = () => ctx.profile?.role === 'admin';

// ------------------------------------------------------------ yordamchilar
async function signed(path, ttl) {
  const { data, error } = await ctx.client.storage.from('course-media').createSignedUrl(path, ttl);
  if (error) throw error;
  return data.signedUrl;
}

function shell(mainHTML, currentId) {
  root.innerHTML = `
    <div class="learn">
      <div class="learn-main">${mainHTML}</div>
      <aside class="learn-side panel" id="dastur" aria-label="Kurs dasturi">
        <div class="side-head">
          <a href="/kabinet/?kurs=${encodeURIComponent(cp.course.slug)}" class="muted small">← Mening kursim</a>
          <b>${esc(cp.course.title)}</b>
          <div class="progress" aria-label="Umumiy progress"><i style="width:${cp.percent}%"></i></div>
          <span class="muted small">${cp.done} / ${cp.total} bajarildi · ${cp.percent}%</span>
        </div>
        ${syllabusHTML(cp.course, cp.items.map((i) => (isAdmin() && i.status === 'locked' ? { ...i, status: 'available', lock_reason: null } : i)), currentId)}
      </aside>
    </div>`;
}

function lockedView(reason, currentId) {
  const n = cp.next;
  shell(`<section class="panel locked-panel">
      <div class="big-ic">${'<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V8a4 4 0 018 0v3"/></svg>'}</div>
      <h1>Bu bo'lim hozircha yopiq</h1>
      <p class="muted">${esc(reason || 'Oldingi darslarni tugating.')}</p>
      ${n ? `<a class="btn btn-gold" href="${itemHref(cp.course.slug, n)}">${esc(cp.action_label)} →</a>`
          : `<a class="btn btn-ghost" href="/kurs/?c=${encodeURIComponent(slug)}">Kurs sahifasi</a>`}
    </section>`, currentId);
}

async function refreshCourse() {
  cp = await rpc(ctx.client, 'my_course', { p_slug: slug });
}

// ------------------------------------------------------------ PROGRESS TRACKER
class Tracker {
  constructor(video, lesson, ui) {
    Object.assign(this, { video, lesson, ui, pending: [], segStart: null, lastT: null, inFlight: false, failed: 0, stopped: false });
    this.token = null;
    ctx.client.auth.getSession().then(({ data }) => { this.token = data.session?.access_token; });
    this.sub = ctx.client.auth.onAuthStateChange((_e, s) => { this.token = s?.access_token || this.token; });
    const v = video;
    this.h = {
      timeupdate: () => this.onTime(),
      seeking: () => this.closeSeg(),
      pause: () => { this.closeSeg(); this.flush(); },
      ended: () => { this.lastT = this.lesson.duration_sec; this.closeSeg(); this.flush(); },
      ratechange: () => this.closeSeg(),
    };
    for (const [k, fn] of Object.entries(this.h)) v.addEventListener(k, fn);
    this.timer = setInterval(() => this.flush(), 10000);
    this.onHide = () => { if (document.visibilityState === 'hidden') this.flushBeacon(); };
    this.onPageHide = () => this.flushBeacon();
    document.addEventListener('visibilitychange', this.onHide);
    window.addEventListener('pagehide', this.onPageHide);
    window.addEventListener('online', () => this.flush());
  }
  onTime() {
    const v = this.video;
    if (v.paused || v.seeking) return;
    const t = v.currentTime;
    if (this.segStart === null) { this.segStart = t; this.lastT = t; return; }
    const gap = t - this.lastT;
    if (gap >= 0 && gap <= 2.5 * Math.max(1, v.playbackRate)) this.lastT = t;
    else { this.closeSeg(); this.segStart = t; this.lastT = t; }
  }
  closeSeg() {
    if (this.segStart !== null && this.lastT - this.segStart > 0.25) this.pending.push([this.segStart, this.lastT]);
    this.segStart = null; this.lastT = null;
  }
  take() {
    // davom etayotgan segmentni ham yuboramiz, lekin uzmasdan
    const out = this.pending.splice(0);
    if (this.segStart !== null && this.lastT - this.segStart > 0.25) { out.push([this.segStart, this.lastT]); this.segStart = this.lastT; }
    return out;
  }
  body(ranges) {
    return { p_lesson: this.lesson.id, p_ranges: ranges.map(([a, b]) => [Math.floor(a), Math.ceil(b)]), p_position: Math.floor(this.video.currentTime || 0), p_rate: this.video.playbackRate || 1 };
  }
  async flush() {
    if (this.stopped || this.inFlight || !this.lesson.tracking) return;
    const ranges = this.take();
    if (!ranges.length && this.video.paused && this.lastSentPos === Math.floor(this.video.currentTime)) return;
    this.inFlight = true;
    try {
      const res = await rpc(ctx.client, 'report_progress', this.body(ranges));
      this.lastSentPos = Math.floor(this.video.currentTime);
      this.failed = 0;
      this.ui.saved(res);
    } catch (e) {
      this.pending.unshift(...ranges);          // yo'qolmaydi — keyingi urinishda yuboriladi
      this.failed++;
      this.ui.offline(this.failed, e);
    } finally { this.inFlight = false; }
  }
  flushBeacon() {
    if (!this.lesson.tracking || !this.token) return;
    const ranges = this.take();
    try {
      fetch(`${SUPABASE_URL}/rest/v1/rpc/report_progress`, {
        method: 'POST', keepalive: true,
        headers: { apikey: SUPABASE_ANON_KEY, Authorization: `Bearer ${this.token}`, 'Content-Type': 'application/json' },
        body: JSON.stringify(this.body(ranges)),
      }).catch(() => {});
    } catch (_) { /* sahifa yopilmoqda */ }
  }
  stop() {
    this.flush();
    this.stopped = true;
    clearInterval(this.timer);
    for (const [k, fn] of Object.entries(this.h)) this.video.removeEventListener(k, fn);
    document.removeEventListener('visibilitychange', this.onHide);
    window.removeEventListener('pagehide', this.onPageHide);
    this.sub?.data?.subscription?.unsubscribe();
  }
}

// ------------------------------------------------------------ DARS
async function showLesson(id) {
  let L;
  try { L = await rpc(ctx.client, 'get_lesson', { p_lesson: id }); }
  catch (e) { return lockedView(serverMsg(e), id); }
  document.title = `${L.title} — ${cp.course.title}`;
  const watchedSec = L.watched.reduce((s, [a, b]) => s + (b - a), 0);
  const pct = L.duration_sec ? Math.min(100, Math.floor((watchedSec * 100) / L.duration_sec)) : 0;
  const nextHref = L.next && L.next.status !== 'locked' ? itemHref(cp.course.slug, { item_type: L.next.type, item_id: L.next.id }) : null;

  shell(`
    ${L.preview ? '<div class="notice info">Admin ko\'rish rejimi — progress va statistika yozilmaydi.</div>' : ''}
    ${!L.tracking && !L.preview ? `<div class="notice info">Bu bepul tanishuv darsi. Progressni saqlash va keyingi darslar uchun <a class="link" href="/kurs/?c=${encodeURIComponent(slug)}">kursga yoziling</a>.</div>` : ''}
    <div class="player" id="player">${['storage', 'bunny'].includes(L.video_provider) && L.video_ref ? '<div class="loader"><div class="spin"></div></div>'
      : '<div class="player-empty">Video tez orada joylanadi</div>'}</div>
    <div class="lesson-head">
      <div class="lh-top">
        <span class="eyebrow">${esc(L.module_title || '')}${L.item_no ? ` · ${L.item_no}-dars` : ''}</span>
        <a class="lh-back" href="#dastur">Dastur ↓</a>
      </div>
      <h1 class="lesson-title">${esc(L.title)}</h1>
      <div class="lh-meta">
        ${L.duration_sec ? `<span>${fmtDuration(L.duration_sec)}</span>` : ''}
        <span id="saveState" class="save-state" aria-live="polite">${L.completed ? `${ICON_CHECK} Dars tugatilgan` : L.tracking ? 'Progress avtomatik saqlanadi' : ''}</span>
        <span class="muted" id="watchPct">${L.tracking && !L.completed ? `Ko'rildi: ${pct}%` : ''}</span>
      </div>
      ${L.tracking && !L.completed ? `<p class="lh-cond" id="lhCond"><b>Keyingi dars ochilishi uchun:</b> videoni kamida ${L.threshold}% ko'ring.</p>` : ''}
    </div>
    <section class="panel">
      ${L.body ? `<div class="lesson-body">${textToHTML(L.body)}</div>` : '<p class="muted small">Dars videoda.</p>'}
      ${L.attachments?.length ? `<div class="files"><b>Materiallar</b>${L.attachments.map((a, i) => `<button class="btn btn-ghost btn-sm" type="button" data-file="${i}">📄 ${esc(a.name || 'Fayl')}</button>`).join('')}</div>` : ''}
      <div class="lesson-nav" id="lessonNav">${navHTML(L, nextHref)}</div>
    </section>`, id);

  root.querySelectorAll('[data-file]').forEach((b) => (b.onclick = async () => {
    try { window.open(await signed(L.attachments[+b.dataset.file].path, 300), '_blank', 'noopener'); }
    catch (e) { toast('Faylni ochib bo\'lmadi', 'err'); }
  }));

  if (L.video_provider === 'storage' && L.video_ref) await mountVideo(L);
  else if (L.video_provider === 'bunny' && L.video_ref) await mountBunny(L);
}

function navHTML(L, nextHref) {
  if (!L.next) return L.completed ? `<a class="btn btn-gold" href="/kabinet/?kurs=${encodeURIComponent(slug)}">Kabinetga qaytish</a>` : '';
  if (nextHref) return `<a class="btn ${L.completed ? 'btn-gold' : 'btn-ghost'}" href="${nextHref}">${L.next.type === 'quiz' ? 'Mavzu testiga o\'tish' : 'Keyingi dars'} →</a>`;
  if (L.tracking && !L.completed) return '';   // shart videoning ostida bir marta ko'rsatilgan
  return `<span class="muted small">${esc(L.next.lock_reason || 'Keyingi dars shu darsni tugatgach ochiladi')}</span>`;
}

async function mountVideo(L) {
  const box = document.getElementById('player');
  const ttl = Math.min(4 * 3600, (L.duration_sec || 600) + 1800);
  let src, subs = null;
  try {
    src = await signed(L.video_ref, ttl);
    if (L.subtitle_ref) subs = await signed(L.subtitle_ref, ttl).catch(() => null);
  } catch (e) {
    box.innerHTML = `<div class="player-empty">Videoni yuklab bo'lmadi. <button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta urinish</button></div>`;
    return;
  }
  box.innerHTML = `<video id="vid" controls playsinline preload="metadata" controlslist="nodownload noremoteplayback" disablepictureinpicture
      oncontextmenu="return false" src="${esc(src)}">${subs ? `<track kind="subtitles" srclang="uz" label="O'zbekcha" src="${esc(subs)}" default>` : ''}</video>
    <div class="wm" id="wm" aria-hidden="true">${esc(ctx.profile.email || '')}</div>`;
  const v = document.getElementById('vid');

  startWatermark();

  v.addEventListener('loadedmetadata', () => {
    if (L.position_sec > 3 && L.position_sec < (v.duration || L.duration_sec) - 3) {
      v.currentTime = L.position_sec;
      toast(`${fmtTime(L.position_sec)} dan davom etmoqda`);
    }
  }, { once: true });

  // Token muddati tugasa — huquq qayta tekshirilib, yangi havola olinadi
  let retries = 0;
  v.addEventListener('error', async () => {
    if (retries++ > 3) return;
    const t = v.currentTime, wasPlaying = !v.paused;
    try {
      await rpc(ctx.client, 'get_lesson', { p_lesson: L.id });   // huquq hamon bormi
      v.src = await signed(L.video_ref, ttl);
      v.currentTime = t; if (wasPlaying) v.play().catch(() => {});
    } catch (e) { box.insertAdjacentHTML('beforeend', `<div class="notice err">${esc(serverMsg(e))}</div>`); }
  });

  attachTracker(v, L);
}

// Suv belgisi: o'quvchi emaili vaqti-vaqti bilan joyini o'zgartiradi (ekran yozuvida ham ko'rinadi)
function startWatermark() {
  const wm = document.getElementById('wm');
  const moveWm = () => { wm.style.left = `${5 + Math.random() * 60}%`; wm.style.top = `${8 + Math.random() * 70}%`; };
  moveWm(); const t = setInterval(moveWm, 12000);
  window.addEventListener('pagehide', () => clearInterval(t), { once: true });
}

function loadScript(src) {
  return new Promise((res, rej) => {
    if (document.querySelector(`script[src="${src}"]`)) return res();
    const s = document.createElement('script'); s.src = src; s.onload = res; s.onerror = rej; document.head.appendChild(s);
  });
}

// Bunny pleeri (iframe) uchun <video>ga o'xshash adapter — Tracker o'zgarishsiz ishlaydi
class EmbedVideo {
  constructor(player) {
    Object.assign(this, { player, currentTime: 0, paused: true, seeking: false, duration: 0, ls: {} });
    this.playbackRate = 2;   // pleerdagi tezlik noma'lum: server 2x gacha qabul qiladi
    const emit = (k) => (this.ls[k] || []).forEach((fn) => fn());
    player.on('timeupdate', (d) => { this.currentTime = +d.seconds || 0; this.duration = +d.duration || this.duration; emit('timeupdate'); });
    player.on('play', () => { this.paused = false; emit('play'); });
    player.on('pause', () => { this.paused = true; emit('pause'); });
    player.on('ended', () => { this.paused = true; emit('ended'); });
    player.on('seeked', () => emit('seeking'));
  }
  addEventListener(k, fn) { (this.ls[k] ||= []).push(fn); }
  removeEventListener(k, fn) { this.ls[k] = (this.ls[k] || []).filter((f) => f !== fn); }
}

async function mountBunny(L) {
  const box = document.getElementById('player');
  let E;
  try {
    [E] = await Promise.all([rpc(ctx.client, 'lesson_embed', { p_lesson: L.id }), loadScript('/assets/vendor/playerjs-0.1.0.js')]);
  } catch (e) {
    box.innerHTML = `<div class="player-empty">Videoni yuklab bo'lmadi. <button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta urinish</button></div>`;
    return;
  }
  box.innerHTML = `<div class="embed-wrap"><iframe id="bvid" src="${esc(E.url)}" loading="eager" title="${esc(L.title)}"
      allow="accelerometer; gyroscope; autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe></div>
    <div class="wm" id="wm" aria-hidden="true">${esc(ctx.profile.email || '')}</div>`;
  startWatermark();
  const player = new window.playerjs.Player(document.getElementById('bvid'));
  player.on('ready', () => {
    const v = new EmbedVideo(player);
    if (L.position_sec > 3 && L.position_sec < (L.duration_sec || 0) - 3) {
      player.setCurrentTime(L.position_sec); v.currentTime = L.position_sec;
      toast(`${fmtTime(L.position_sec)} dan davom etmoqda`);
    }
    attachTracker(v, L);
  });
}

function attachTracker(v, L) {
  if (!L.tracking) return;
  const state = document.getElementById('saveState'), pctEl = document.getElementById('watchPct');
  let completed = L.completed;
  tracker = new Tracker(v, L, {
    saved: async (res) => {
      if (!res.saved) return;
      if (!completed) pctEl.textContent = `Ko'rildi: ${res.percent}%`;
      state.innerHTML = completed ? `${ICON_CHECK} Dars tugatilgan` : `${ICON_CHECK} Saqlandi`;
      state.className = 'save-state ok';
      if (res.just_completed && !completed) {
        completed = true;
        pctEl.textContent = '';
        state.innerHTML = `${ICON_CHECK} Dars tugadi`;
        document.getElementById('lhCond')?.remove();
        toast('Ajoyib! Dars tugadi ✓', 'ok');
        await refreshCourse();
        const fresh = await rpc(ctx.client, 'get_lesson', { p_lesson: L.id });
        const nextHref = fresh.next && fresh.next.status !== 'locked' ? itemHref(cp.course.slug, { item_type: fresh.next.type, item_id: fresh.next.id }) : null;
        document.getElementById('lessonNav').innerHTML = navHTML(fresh, nextHref);
        const side = root.querySelector('.learn-side');
        if (side) side.outerHTML = (() => { const tmp = document.createElement('div'); shellSide(tmp, L.id); return tmp.innerHTML; })();
      }
    },
    offline: (n) => {
      state.textContent = n > 1 ? 'Internet yo\'q — progress saqlanmadi, qayta urinilmoqda…' : 'Saqlanmoqda…';
      state.className = 'save-state warn';
    },
  });
}

function shellSide(container, currentId) {
  container.innerHTML = `<aside class="learn-side panel" id="dastur" aria-label="Kurs dasturi">
    <div class="side-head">
      <a href="/kabinet/?kurs=${encodeURIComponent(cp.course.slug)}" class="muted small">← Mening kursim</a>
      <b>${esc(cp.course.title)}</b>
      <div class="progress"><i style="width:${cp.percent}%"></i></div>
      <span class="muted small">${cp.done} / ${cp.total} bajarildi · ${cp.percent}%</span>
    </div>${syllabusHTML(cp.course, cp.items, currentId)}</aside>`;
}

// ------------------------------------------------------------ TEST
async function showQuiz(id) {
  let Q;
  try { Q = await rpc(ctx.client, 'start_quiz', { p_quiz: id }); }
  catch (e) { return lockedView(serverMsg(e), id); }
  document.title = `${Q.quiz.title} — ${cp.course.title}`;
  const A = Q.attempt;
  const answers = { ...(A.answers || {}) };
  const total = A.questions.length;

  shell(`
    <section class="panel quiz">
      <span class="eyebrow">${esc(Q.quiz.module_title || '')}</span>
      <h1 class="lesson-title">${esc(Q.quiz.title)}</h1>
      <p class="muted small">${total} ta savol · o'tish bali ${A.pass_percent}%${A.required ? ' · keyingi mavzu uchun majburiy' : ' · mashq testi'}
        ${Q.history.length ? ` · oldingi urinishlar: ${Q.history.map((h) => `${h.percent}%`).join(', ')}` : ''}</p>
      <form id="quizForm">
        ${A.questions.map((q, i) => `
          <fieldset class="q">
            <legend><span class="muted">${i + 1}.</span> ${esc(q.text)}</legend>
            ${q.options.map((o) => `<label class="opt"><input type="radio" name="${esc(q.id)}" value="${esc(o.id)}" ${answers[q.id] === o.id ? 'checked' : ''}><span>${esc(o.text)}</span></label>`).join('')}
          </fieldset>`).join('')}
        <div class="quiz-foot">
          <span class="muted small" id="qCount" aria-live="polite"></span>
          <button class="btn btn-gold" type="submit" id="qSubmit">Yakunlash</button>
        </div>
      </form>
    </section>`, id);

  const count = () => {
    const n = Object.keys(answers).length;
    document.getElementById('qCount').textContent = `${n} / ${total} javob berildi · javoblar avtomatik saqlanadi`;
    document.getElementById('qSubmit').disabled = n < total;
  };
  count();
  const form = document.getElementById('quizForm');
  form.addEventListener('change', async (e) => {
    if (e.target.type !== 'radio') return;
    answers[e.target.name] = e.target.value; count();
    try { await rpc(ctx.client, 'save_quiz_answer', { p_attempt: A.attempt_id, p_question: e.target.name, p_option: e.target.value }); }
    catch (err) { toast('Javob saqlanmadi — internetni tekshiring', 'err'); }
  });
  form.onsubmit = async (e) => {
    e.preventDefault();
    const btn = document.getElementById('qSubmit'); btn.disabled = true; btn.textContent = 'Tekshirilmoqda…';
    try {
      const R = await rpc(ctx.client, 'submit_quiz', { p_attempt: A.attempt_id });
      await refreshCourse();
      showResult(id, R);
    } catch (err) { btn.disabled = false; btn.textContent = 'Yakunlash'; toast(serverMsg(err), 'err'); }
  };
}

function showResult(id, R) {
  const A = R.attempt;
  const nextHref = R.next ? itemHref(cp.course.slug, { item_type: R.next.type, item_id: R.next.id }) : null;
  const action = R.graduated
    ? (cp.certificate ? `<a class="btn btn-gold" href="/sertifikat/?kod=${encodeURIComponent(cp.certificate.code)}">Sertifikatni ko'rish →</a>`
                      : `<a class="btn btn-gold" href="/kabinet/?kurs=${encodeURIComponent(slug)}">Natijani ko'rish →</a>`)
    : A.passed ? (nextHref ? `<a class="btn btn-gold" href="${nextHref}">Keyingi darsga o'tish →</a>` : `<a class="btn btn-gold" href="/kabinet/?kurs=${encodeURIComponent(slug)}">Kabinetga qaytish</a>`)
    : `<button class="btn btn-gold" type="button" id="retryQuiz">Qayta topshirish</button>`;
  shell(`
    <section class="panel quiz-result ${A.passed ? 'ok' : 'err'}" aria-live="polite">
      <div class="score"><b>${A.percent}%</b><span>${A.score} / ${A.total} to'g'ri</span></div>
      <h1>${R.graduated ? 'Tabriklaymiz! Kursni tugatdingiz 🎉' : A.passed ? 'Testdan o\'tdingiz' : 'Bu safar o\'tish bali yetmadi'}</h1>
      <p class="muted">O'tish bali — ${A.pass_percent}%.${!A.passed ? ' Izohlarni ko\'rib chiqing va qayta urinib ko\'ring — urinishlar soni cheklanmagan.' : ''}</p>
      <div class="actions">${action}</div>
    </section>
    <section class="panel">
      <h2>Javoblar tahlili</h2>
      ${A.questions.map((q, i) => {
        const mine = A.answers[q.id], ok = mine === q.correct;
        const txt = (oid) => esc(q.options.find((o) => o.id === oid)?.text || '—');
        return `<div class="review ${ok ? 'ok' : 'err'}">
          <b>${i + 1}. ${esc(q.text)}</b>
          <p>Sizning javobingiz: <span class="${ok ? 'good' : 'bad'}">${txt(mine)}</span>${ok ? ' ✓' : ` · To'g'ri javob: <span class="good">${txt(q.correct)}</span>`}</p>
          ${q.explanation ? `<p class="muted small">${esc(q.explanation)}</p>` : ''}
        </div>`;
      }).join('')}
    </section>`, id);
  document.getElementById('retryQuiz')?.addEventListener('click', () => showQuiz(id));
}

// ------------------------------------------------------------ START
(async () => {
  try {
    ctx = await requireUser();
    if (!ctx) return;
    renderHeader(ctx.profile, 'kabinet');
    if (!/^[a-z0-9-]+$/.test(slug)) { root.innerHTML = '<div class="empty"><b>Kurs topilmadi</b></div>'; return; }
    await refreshCourse();
    if (!cp) { root.innerHTML = '<div class="empty"><b>Kurs topilmadi</b><br><a class="btn btn-ghost btn-sm" href="/kabinet/">Kabinetga</a></div>'; return; }
    const dars = params.get('dars'), test = params.get('test');
    if (dars) return showLesson(dars);
    if (test) return showQuiz(test);
    // Element tanlanmagan — server tanlagan keyingi amalga
    const target = cp.next || cp.items.find((i) => i.status !== 'locked');
    if (target) return location.replace(itemHref(slug, target));
    if (cp.certificate) return location.replace(`/sertifikat/?kod=${encodeURIComponent(cp.certificate.code)}`);
    lockedView(cp.action_label, null);
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Sahifani yuklab bo'lmadi</b>${esc(serverMsg(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button> <a class="btn btn-ghost btn-sm" href="${SUPPORT_URL}" target="_blank" rel="noopener">Yordam</a></div>`;
  }
})();
