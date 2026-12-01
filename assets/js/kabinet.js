import { requireUser, renderHeader, esc, avatarHTML, firstName, fmtDate, toast, errText, ICON_CHECK } from './app.js';

const root = document.getElementById('root');
let ctx;            // { client, user, profile }
let state = {};     // courses, enrolled, waitlist, progress, lessonsByCourse, requal

const STATUS_BADGE = {
  soon: '<span class="badge soon">Tez kunda</span>',
  open: '<span class="badge">Ochiq</span>',
};

async function load() {
  const { client, user } = ctx;
  const [courses, enr, wl, lessons, prog, req] = await Promise.all([
    client.from('courses').select('id,slug,title,description,level,status,sort').neq('status', 'archived').order('sort'),
    client.from('enrollments').select('course_id,status,created_at').eq('user_id', user.id).eq('status', 'active'),
    client.from('waitlist').select('course_id').eq('user_id', user.id),
    client.from('lessons').select('id,course_id').eq('published', true),
    client.from('lesson_progress').select('lesson_id').eq('user_id', user.id),
    client.from('requal_applications').select('*').eq('user_id', user.id).order('created_at', { ascending: false }).limit(1),
  ]);
  for (const r of [courses, enr, wl, lessons, prog, req]) if (r.error) throw r.error;

  const lessonsByCourse = {};
  for (const l of lessons.data) (lessonsByCourse[l.course_id] ||= []).push(l.id);
  state = {
    courses: courses.data,
    enrolled: new Set(enr.data.map((e) => e.course_id)),
    waitlist: new Set(wl.data.map((w) => w.course_id)),
    done: new Set(prog.data.map((p) => p.lesson_id)),
    lessonsByCourse,
    requal: req.data[0] || null,
  };
}

function render() {
  const p = ctx.profile;

  root.innerHTML = `
    <div class="hello">
      ${avatarHTML(p)}
      <div>
        <h1>Xush kelibsiz, ${esc(firstName(p))}!</h1>
        <p>${p.role === 'admin' ? 'Administrator · ' : ''}${p.is_former_student ? 'Sobiq o\'quvchi · ' : ''}Platformada ${fmtDate(p.created_at)} dan beri</p>
      </div>
    </div>

    <div class="layout">
      <div>
        <section class="panel" id="kurslarim">
          <h2>Kurslarim</h2>
          <p class="sub">Sizga ochilgan kurslar va progressingiz.</p>
          <div id="myBody"></div>
        </section>

        <section class="panel" id="barcha-kurslar">
          <h2>Barcha yo'nalishlar</h2>
          <p class="sub">"Xabar berish"ni bosing — kurs ochilganda sizga birinchi bo'lib aytamiz.</p>
          <div id="othersBody"></div>
        </section>
      </div>

      <div>
        <section class="panel" id="qayta-talim">
          <h2>Qayta ta'lim</h2>
          <p class="sub">Ilgari kurslarimda o'qiganlar uchun yangi dastur — bepul.</p>
          <div id="requalBox">${requalHTML()}</div>
        </section>

        <section class="panel" id="profil">
          <h2>Profil</h2>
          <p class="sub">Telefon va Telegram — ixtiyoriy. Faqat muhim xabarlar uchun.</p>
          <form id="profileForm" autocomplete="on">
            <div class="field"><label for="pf_name">Ism familiya</label>
              <input class="input" id="pf_name" name="full_name" maxlength="120" value="${esc(p.full_name)}" autocomplete="name"></div>
            <div class="field"><label for="pf_email">Email</label>
              <input class="input" id="pf_email" value="${esc(p.email)}" readonly></div>
            <div class="field"><label for="pf_phone">Telefon <span class="muted">(ixtiyoriy)</span></label>
              <input class="input" id="pf_phone" name="phone" type="tel" maxlength="32" placeholder="+998 90 123 45 67" value="${esc(p.phone)}" autocomplete="tel"></div>
            <div class="field"><label for="pf_tg">Telegram <span class="muted">(ixtiyoriy)</span></label>
              <input class="input" id="pf_tg" name="telegram_username" maxlength="64" placeholder="@username" value="${p.telegram_username ? '@' + esc(p.telegram_username) : ''}"></div>
            <button class="btn btn-gold" type="submit" style="width:100%">Saqlash</button>
          </form>
        </section>
      </div>
    </div>`;

  renderCourses();
  bindForms();
  if (location.hash) {
    try { document.querySelector(location.hash)?.scrollIntoView({ block: 'start' }); } catch (_) { /* noto'g'ri hash */ }
  }
}

function renderCourses() {
  const my = state.courses.filter((c) => state.enrolled.has(c.id));
  const others = state.courses.filter((c) => !state.enrolled.has(c.id));
  document.getElementById('myBody').innerHTML = my.length
    ? `<div class="c-grid">${my.map(myCard).join('')}</div>`
    : `<div class="empty"><b>Hozircha ochilgan kurs yo'q</b>Quyidagi yo'nalishlardan qiziqqaningizni belgilang — ochilganda birinchi bo'lib xabar olasiz.</div>`;
  document.getElementById('othersBody').innerHTML = others.length
    ? `<div class="c-grid">${others.map(otherCard).join('')}</div>`
    : '<div class="empty">Barcha kurslar sizga ochiq 🎉</div>';
  bindWaitlist();
}

function myCard(c) {
  const ids = state.lessonsByCourse[c.id] || [];
  const done = ids.filter((id) => state.done.has(id)).length;
  const pct = ids.length ? Math.round((done / ids.length) * 100) : 0;
  return `
    <article class="c-card">
      <div class="top"><span class="lvl">${esc(c.level)}</span>${c.status === 'soon' ? '<span class="badge soon">Tayyorlanmoqda</span>' : '<span class="badge">Ochiq</span>'}</div>
      <h3>${esc(c.title)}</h3>
      <div class="progress" aria-label="Progress ${pct}%"><i style="width:${pct}%"></i></div>
      <p>${ids.length ? `${done} / ${ids.length} dars · ${pct}%` : 'Darslar tez orada joylanadi'}</p>
      <div class="act"><a class="btn btn-gold btn-sm" href="/kurs/?c=${encodeURIComponent(c.slug)}">${done ? 'Davom etish' : 'Boshlash'} →</a></div>
    </article>`;
}

function otherCard(c) {
  const on = state.waitlist.has(c.id);
  return `
    <article class="c-card">
      <div class="top"><span class="lvl">${esc(c.level)}</span>${STATUS_BADGE[c.status] || ''}</div>
      <h3>${esc(c.title)}</h3>
      <p>${esc(c.description)}</p>
      <div class="act">
        ${c.status === 'open' ? `<a class="btn btn-gold btn-sm" href="/kurs/?c=${encodeURIComponent(c.slug)}">Batafsil</a>` : ''}
        <button class="btn btn-sm ${on ? 'btn-ok' : 'btn-ghost'}" data-wl="${c.id}" type="button" aria-pressed="${on}">
          ${on ? ICON_CHECK + ' Xabar beramiz' : '🔔 Xabar berish'}
        </button>
      </div>
    </article>`;
}

function requalHTML() {
  const p = ctx.profile;
  const r = state.requal;
  if (p.is_former_student) {
    return `<div class="status-box ok"><span class="ic">${ICON_CHECK}</span><div><b>Siz tasdiqlangan sobiq o'quvchisiz</b><span>Yangi dasturlar ochilganda ular sizga bepul beriladi. Rahmat, ishonchingiz uchun!</span></div></div>`;
  }
  if (r && r.status === 'new') {
    return `<div class="status-box"><span class="ic"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"><circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/></svg></span><div><b>Arizangiz ko'rib chiqilmoqda</b><span>${fmtDate(r.created_at)} da yuborilgan · "${esc(r.previous_course)}". Administrator tez orada tekshiradi.</span></div></div>`;
  }
  const rejected = r && r.status === 'rejected'
    ? `<div class="notice err">Oldingi arizangiz tasdiqlanmadi${r.admin_note ? ': ' + esc(r.admin_note) : ''}. Ma'lumotlarni aniqlashtirib, qayta yuborishingiz mumkin.</div>` : '';
  return `${rejected}
    <form id="requalForm">
      <div class="field"><label for="rq_course">Qaysi kursda o'qigansiz?</label>
        <input class="input" id="rq_course" name="previous_course" required minlength="2" maxlength="200" placeholder="Masalan: Forex kursi, VIP guruh"></div>
      <div class="field"><label for="rq_when">Qachon? <span class="muted">(taxminan)</span></label>
        <input class="input" id="rq_when" name="studied_when" maxlength="60" placeholder="Masalan: 2019-yil bahor"></div>
      <div class="field"><label for="rq_note">Qo'shimcha <span class="muted">(ixtiyoriy)</span></label>
        <textarea class="input" id="rq_note" name="note" maxlength="1000" placeholder="O'sha paytdagi Telegram username, guruh nomi va h.k. — tekshirishni tezlashtiradi"></textarea></div>
      <button class="btn btn-gold" type="submit" style="width:100%">Ariza yuborish</button>
    </form>`;
}

function bindWaitlist() {
  const { client, user } = ctx;
  root.querySelectorAll('[data-wl]').forEach((b) => {
    b.onclick = async () => {
      const id = b.dataset.wl;
      const on = state.waitlist.has(id);
      b.disabled = true;
      const { error } = on
        ? await client.from('waitlist').delete().eq('user_id', user.id).eq('course_id', id)
        : await client.from('waitlist').insert({ user_id: user.id, course_id: id });
      if (error && !(error.code === '23505')) {
        b.disabled = false;
        toast(errText(error), 'err');
        return;
      }
      on ? state.waitlist.delete(id) : state.waitlist.add(id);
      toast(on ? 'Ro\'yxatdan olib tashlandi' : 'Kurs ochilganda sizga xabar beramiz', 'ok');
      renderCourses();
    };
  });
}

function bindForms() {
  const { client, user } = ctx;

  const rf = document.getElementById('requalForm');
  if (rf) rf.onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(rf);
    const row = {
      user_id: user.id,
      previous_course: fd.get('previous_course').trim(),
      studied_when: fd.get('studied_when').trim() || null,
      note: fd.get('note').trim() || null,
    };
    if (row.previous_course.length < 2) return toast('Qaysi kursda o\'qiganingizni yozing', 'err');
    const btn = rf.querySelector('button');
    btn.disabled = true;
    const { data, error } = await client.from('requal_applications').insert(row).select().single();
    if (error) {
      btn.disabled = false;
      return toast(error.code === '23505' ? 'Sizda ko\'rib chiqilayotgan ariza bor' : errText(error), 'err');
    }
    state.requal = data;
    document.getElementById('requalBox').innerHTML = requalHTML();
    toast('Ariza yuborildi! Administrator tez orada ko\'rib chiqadi.', 'ok');
  };

  const pf = document.getElementById('profileForm');
  pf.onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(pf);
    const phone = fd.get('phone').trim().replace(/[^\d+\s()-]/g, '');
    const tg = fd.get('telegram_username').trim().replace(/^@+/, '').replace(/^https?:\/\/t\.me\//i, '');
    if (tg && !/^[A-Za-z0-9_]{4,32}$/.test(tg)) return toast('Telegram username faqat harf, raqam va _ dan iborat bo\'ladi', 'err');
    if (phone && phone.replace(/\D/g, '').length < 9) return toast('Telefon raqam to\'liq emas', 'err');
    const patch = { full_name: fd.get('full_name').trim() || null, phone: phone || null, telegram_username: tg || null };
    const btn = pf.querySelector('button');
    btn.disabled = true;
    const { data, error } = await client.from('profiles').update(patch).eq('id', user.id).select().single();
    btn.disabled = false;
    if (error) return toast(errText(error), 'err');
    ctx.profile = data;
    renderHeader(data, 'kabinet');
    toast('Saqlandi', 'ok');
  };
}

(async () => {
  try {
    ctx = await requireUser();
    if (!ctx) return;
    renderHeader(ctx.profile, 'kabinet');
    await load();
    render();
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Ma'lumotlarni yuklab bo'lmadi</b>${esc(errText(e))} <br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button></div>`;
  }
})();
