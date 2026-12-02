// Admin panel: Kurslar · O'quvchilar · Sotuvlar (+ Sozlamalar profil menyusida)
import { requireUser, renderHeader, esc, avatarHTML, fmtDate, toast, errText, rpc, serverMsg, fmtDuration } from './app.js';

const root = document.getElementById('root');
let ctx, client;
const state = { courses: [] };

const SALE = { draft: ['Qoralama', 'gray'], on_sale: ['Sotuvda', ''], closed: ['Qabul yopiq', 'soon'], archived: ['Arxiv', 'red'] };
const ORDER = { pending: ['Kutilmoqda', 'soon'], paid: ['To\'langan', ''], failed: ['Muvaffaqiyatsiz', 'red'], canceled: ['Bekor', 'gray'],
  refunded: ['Qaytarilgan', 'gray'], partially_refunded: ['Qisman qaytarilgan', 'soon'], disputed: ['Nizoli', 'red'] };
const badge = (map, k) => `<span class="badge ${(map[k] || ['', 'gray'])[1]}">${esc((map[k] || [k])[0])}</span>`;
const minorToInput = (m) => (m == null ? '' : String(Math.round(m / 100)));
const inputToMinor = (v) => (v === '' || v == null ? null : Math.round(Number(String(v).replace(/\s/g, '')) * 100));
const money = (m, cur) => (cur === 'UZS' ? `${Math.round(m / 100).toLocaleString('ru-RU').replace(/,/g, ' ')} so'm` : `$${(m / 100).toFixed(2)}`);
const q = (sel, el = root) => el.querySelector(sel);

async function db(promise) {
  const { data, error } = await promise;
  if (error) { const e = new Error(error.message); e.code = error.code; throw e; }
  return data;
}

// ------------------------------------------------------------------ modal
function openModal(html, wide = false, onClose = null) {
  const bg = document.createElement('div');
  bg.className = 'modal-bg';
  bg.innerHTML = `<div class="modal ${wide ? 'wide' : ''}" role="dialog" aria-modal="true"><button class="x" type="button" aria-label="Yopish">×</button><div class="mbody">${html}</div></div>`;
  const prev = document.activeElement;
  const close = () => { bg.remove(); document.removeEventListener('keydown', onKey); prev?.focus?.(); onClose?.(); };
  const onKey = (e) => { if (e.key === 'Escape') close(); };
  bg.addEventListener('mousedown', (e) => { if (e.target === bg) close(); });
  bg.querySelector('.x').onclick = close;
  document.addEventListener('keydown', onKey);
  document.body.appendChild(bg);
  setTimeout(() => bg.querySelector('input,select,textarea,button:not(.x)')?.focus(), 30);
  return { el: bg.querySelector('.mbody'), close };
}

function askReason(title, extraHTML = '') {
  return new Promise((resolve) => {
    const { el, close } = openModal(`<h3>${esc(title)}</h3>
      <form id="rf" style="margin-top:14px">${extraHTML}
        <div class="field"><label for="rf_reason">Sabab (audit jurnaliga yoziladi)</label><input class="input" id="rf_reason" required maxlength="300"></div>
        <button class="btn btn-gold" type="submit">Tasdiqlash</button></form>`);
    el.querySelector('#rf').onsubmit = (e) => {
      e.preventDefault();
      const fd = Object.fromEntries(new FormData(e.target));
      fd.reason = el.querySelector('#rf_reason').value.trim();
      if (!fd.reason) return;
      close(); resolve(fd);
    };
  });
}

// ------------------------------------------------------------------ router
const NAV = [['kurslar', 'Kurslar'], ['oquvchilar', 'O\'quvchilar'], ['sotuvlar', 'Sotuvlar']];
function route() {
  const [sec, id] = (location.hash.slice(1) || 'kurslar').split('/');
  const top = sec === 'kurs' ? 'kurslar' : sec === 'oquvchi' ? 'oquvchilar' : sec;
  root.innerHTML = `
    <div class="admin-head">
      <div><span class="eyebrow">Boshqaruv paneli</span><h1 class="page-title" style="margin:.2rem 0 0">Admin</h1></div>
      <nav class="tabs" aria-label="Admin bo'limlari">${NAV.map(([k, v]) => `<a href="#${k}" class="${top === k ? 'on' : ''}" ${top === k ? 'aria-current="page"' : ''}>${v}</a>`).join('')}</nav>
    </div>
    <div id="pane"><div class="loader"><div class="spin"></div></div></div>`;
  const pane = q('#pane');
  const fn = { kurslar: pageCourses, kurs: pageCourse, oquvchilar: pageStudents, oquvchi: pageStudent, sotuvlar: pageSales, sozlamalar: pageSettings }[sec] || pageCourses;
  Promise.resolve(fn(pane, id)).catch((e) => { console.error(e); pane.innerHTML = `<div class="empty"><b>Yuklab bo'lmadi</b>${esc(serverMsg(e))}</div>`; });
}

// ================================================================== KURSLAR
async function loadCourses() { state.courses = await db(client.from('courses').select('*').order('sort').order('created_at')); }

async function pageCourses(pane) {
  await loadCourses();
  pane.innerHTML = `
    <div class="toolbar"><button class="btn btn-gold btn-sm" id="newCourse" type="button">+ Yangi kurs</button></div>
    <div class="tbl-wrap"><table class="tbl">
      <thead><tr><th>Kurs</th><th>Narx</th><th>Kirish</th><th>Holat</th><th></th></tr></thead>
      <tbody>${state.courses.map((c) => `<tr class="click" data-id="${c.id}">
        <td><b>${esc(c.title)}</b>${c.is_demo ? ' <span class="badge blue">DEMO</span>' : ''}<div class="muted small">/kurs/?c=${esc(c.slug)}</div></td>
        <td>${c.price_minor ? money(c.price_minor, c.currency) : 'Bepul'}</td>
        <td>${c.access_days ? c.access_days + ' kun' : 'Doimiy'}</td>
        <td>${badge(SALE, c.sale_status)}${c.content_complete ? '' : ' <span class="badge gray">nashr davom etmoqda</span>'}</td>
        <td class="nowrap"><a class="btn btn-ghost btn-sm" href="#kurs/${c.id}">Boshqarish →</a></td></tr>`).join('') || '<tr><td colspan="5" class="muted center">Kurs yo\'q</td></tr>'}</tbody>
    </table></div>`;
  pane.querySelectorAll('tr[data-id]').forEach((tr) => (tr.onclick = (e) => { if (!e.target.closest('a')) location.hash = `kurs/${tr.dataset.id}`; }));
  q('#newCourse', pane).onclick = async () => {
    const { el, close } = openModal(`<h3>Yangi kurs</h3><form id="nc" style="margin-top:14px">
      <div class="field"><label for="nc_t">Kurs nomi</label><input class="input" id="nc_t" required maxlength="160"></div>
      <div class="field"><label for="nc_s">Havola (slug)</label><input class="input" id="nc_s" required pattern="[a-z0-9\\-]{2,80}"><span class="hint">ahalikov.uz/kurs/?c=<b id="nc_prev">…</b></span></div>
      <button class="btn btn-gold" type="submit">Yaratish</button></form>`);
    const t = q('#nc_t', el), s = q('#nc_s', el);
    t.oninput = () => { if (!s.dataset.touched) s.value = slugify(t.value); q('#nc_prev', el).textContent = s.value || '…'; };
    s.oninput = () => { s.dataset.touched = '1'; q('#nc_prev', el).textContent = s.value; };
    q('#nc', el).onsubmit = async (e) => {
      e.preventDefault();
      try {
        const [c] = await db(client.from('courses').insert({ title: t.value.trim(), slug: s.value.trim(), sort: (state.courses.length + 1) * 10 }).select());
        close(); location.hash = `kurs/${c.id}`;
      } catch (err) { toast(err.code === '23505' ? 'Bu havola band' : serverMsg(err), 'err'); }
    };
  };
}

function slugify(s) {
  return s.toLowerCase().replace(/[ʻʼ'’`]/g, '').replace(/[^a-z0-9\s-]/g, '').trim().replace(/\s+/g, '-').replace(/-+/g, '-').slice(0, 80);
}

async function pageCourse(pane, id) {
  await loadCourses();
  const c = state.courses.find((x) => x.id === id);
  if (!c) { pane.innerHTML = '<div class="empty"><b>Kurs topilmadi</b></div>'; return; }
  const tab = sessionStorage.getItem('ctab') || 'dastur';
  pane.innerHTML = `
    <div class="course-head">
      <div><a href="#kurslar" class="muted small">← Kurslar</a><h2 style="margin:.3rem 0">${esc(c.title)}</h2>
        <div class="row-gap">${badge(SALE, c.sale_status)}${c.is_demo ? '<span class="badge blue">DEMO</span>' : ''}
          <a class="link small" href="/kurs/?c=${esc(c.slug)}" target="_blank" rel="noopener">Kurs sahifasi ↗</a>
          <a class="link small" href="/oqish/?c=${esc(c.slug)}" target="_blank" rel="noopener">O'quvchi sifatida ko'rish ↗</a></div></div>
    </div>
    <nav class="subtabs" aria-label="Kurs bo'limlari">${[['dastur', 'Dastur'], ['asosiy', 'Sozlamalar va narx'], ['tekshiruv', 'E\'lon qilish'], ['natijalar', 'O\'quv natijalari']]
      .map(([k, v]) => `<button type="button" data-t="${k}" class="${tab === k ? 'on' : ''}">${v}</button>`).join('')}</nav>
    <div id="cpane"></div>`;
  pane.querySelectorAll('[data-t]').forEach((b) => (b.onclick = () => { sessionStorage.setItem('ctab', b.dataset.t); pageCourse(pane, id); }));
  const cp = q('#cpane', pane);
  await ({ dastur: tabStructure, asosiy: tabDetails, tekshiruv: tabPublish, natijalar: tabStats }[tab] || tabStructure)(cp, c);
}

// ---------- Kurs: asosiy sozlamalar
function tgSelect(name, val, list) {
  return `<select class="input" name="${name}"><option value="">— ulanmagan —</option>${list.map((x) =>
    `<option value="${x.chat_id}" ${Number(val) === Number(x.chat_id) ? 'selected' : ''}>${esc(x.title || x.chat_id)}${x.can_invite ? '' : ' (taklif huquqi yo\'q!)'}</option>`).join('')}</select>`;
}

async function tabDetails(el, c) {
  const [tgChats, tgSet] = await Promise.all([
    db(client.from('tg_chats').select('chat_id,title,type,can_invite,bot_status').order('title'))
      .then((r) => r.filter((x) => ['administrator', 'creator'].includes(x.bot_status))).catch(() => []),
    db(client.from('app_settings').select('tg_admin_chat_id').eq('id', 1)).catch(() => [{}]),
  ]);
  const tgAdminChat = tgSet[0]?.tg_admin_chat_id;
  const local = (ts) => (ts ? new Date(ts).toISOString().slice(0, 16) : '');
  el.innerHTML = `<form id="cf" class="panel">
    <div class="grid2">
      <div class="field"><label>Kurs nomi</label><input class="input" name="title" required maxlength="160" value="${esc(c.title)}"></div>
      <div class="field"><label>Havola (slug)</label><input class="input" name="slug" required pattern="[a-z0-9\\-]{2,80}" value="${esc(c.slug)}"></div>
    </div>
    <div class="field"><label>Qisqa tavsif</label><input class="input" name="subtitle" maxlength="300" value="${esc(c.subtitle)}"></div>
    <div class="field"><label>Batafsil tavsif</label><textarea class="input" name="description" rows="4">${esc(c.description)}</textarea></div>
    <div class="grid2">
      <div class="field"><label>Kimlar uchun <span class="muted">(har qator — alohida band)</span></label><textarea class="input" name="audience" rows="4">${esc(c.audience)}</textarea></div>
      <div class="field"><label>O'quv natijasi <span class="muted">(har qator — alohida band)</span></label><textarea class="input" name="outcomes" rows="4">${esc(c.outcomes)}</textarea></div>
    </div>
    <div class="grid2">
      <div class="field"><label>Muqova</label><div class="row-gap">${c.cover_url ? `<img src="${esc(c.cover_url)}" alt="" style="height:48px;border-radius:8px">` : ''}<input type="file" accept="image/*" id="coverFile"></div></div>
      <div class="field"><label>Daraja</label><input class="input" name="level" maxlength="60" value="${esc(c.level)}" placeholder="Boshlang'ich"></div>
    </div>
    <h3 class="sec">Narx va kirish</h3>
    <div class="grid3">
      <div class="field"><label>Narx <span class="muted">(0 — bepul)</span></label><input class="input" name="price" inputmode="numeric" value="${minorToInput(c.price_minor)}"></div>
      <div class="field"><label>Valyuta</label><select class="input" name="currency">${['UZS', 'USD'].map((x) => `<option ${c.currency === x ? 'selected' : ''}>${x}</option>`).join('')}</select></div>
      <div class="field"><label>Kirish muddati, kun <span class="muted">(bo'sh — doimiy)</span></label><input class="input" name="access_days" type="number" min="1" value="${c.access_days ?? ''}"></div>
    </div>
    <div class="grid3">
      <div class="field"><label>Boshlanish</label><select class="input" name="start_mode"><option value="immediate" ${c.start_mode === 'immediate' ? 'selected' : ''}>To'lovdan keyin darhol</option><option value="date" ${c.start_mode === 'date' ? 'selected' : ''}>Belgilangan sanada (guruh)</option></select></div>
      <div class="field"><label>Boshlanish sanasi</label><input class="input" name="start_at" type="datetime-local" value="${local(c.start_at)}"><span class="hint">UTC'da kiriting; o'quvchiga kurs vaqt zonasida ko'rsatiladi</span></div>
      <div class="field"><label>Vaqt zonasi</label><select class="input" name="timezone">${['Asia/Tashkent', 'Asia/Dubai', 'Europe/Moscow', 'UTC'].map((x) => `<option ${c.timezone === x ? 'selected' : ''}>${x}</option>`).join('')}</select></div>
    </div>
    <div class="grid3">
      <label class="check"><input type="checkbox" name="renewal_enabled" ${c.renewal_enabled ? 'checked' : ''}> Uzaytirish mumkin</label>
      <div class="field"><label>Uzaytirish narxi</label><input class="input" name="renewal_price" inputmode="numeric" value="${minorToInput(c.renewal_price_minor)}"></div>
      <div class="field"><label>Uzaytirish, kun</label><input class="input" name="renewal_days" type="number" min="1" value="${c.renewal_days ?? ''}"></div>
    </div>
    <div class="grid3">
      <div class="field"><label>To'liq refundda</label><select class="input" name="refund_policy"><option value="revoke" ${c.refund_policy === 'revoke' ? 'selected' : ''}>Kirish yopiladi</option><option value="keep" ${c.refund_policy === 'keep' ? 'selected' : ''}>Kirish saqlanadi</option></select></div>
      <label class="check"><input type="checkbox" name="is_demo" ${c.is_demo ? 'checked' : ''}> Demo kurs (test to'lov)</label>
    </div>
    <h3 class="sec">Telegram</h3>
    ${tgChats.length ? `<div class="grid2">
      <div class="field"><label>Kurs kanali</label>${tgSelect('tg_channel_id', c.tg_channel_id, tgChats.filter((x) => x.type === 'channel'))}</div>
      <div class="field"><label>O'quvchilar guruhi</label>${tgSelect('tg_group_id', c.tg_group_id, tgChats.filter((x) => x.type !== 'channel' && Number(x.chat_id) !== Number(tgAdminChat)))}</div>
    </div><p class="hint">To'lagan o'quvchi bot orqali shu kanal va guruhga qabul qilinadi, muddati tugaganda chiqariladi.</p>`
      : '<p class="hint">Bot hali birorta kanal yoki guruhga admin qilinmagan. Sozlamalar → Telegram bo\'limiga qarang.</p>'}
    <button class="btn btn-gold" type="submit">Saqlash</button>
  </form>`;
  q('#cf', el).onsubmit = async (e) => {
    e.preventDefault();
    const f = e.target, v = (n) => f.elements[n].value.trim();
    const row = {
      title: v('title'), slug: v('slug'), subtitle: v('subtitle') || null, description: v('description') || null,
      audience: v('audience') || null, outcomes: v('outcomes') || null, level: v('level') || null,
      price_minor: inputToMinor(v('price')) || 0, currency: v('currency'),
      access_days: v('access_days') ? Number(v('access_days')) : null, start_mode: v('start_mode'),
      start_at: v('start_at') ? new Date(v('start_at') + 'Z').toISOString() : null, timezone: v('timezone'),
      renewal_enabled: f.elements.renewal_enabled.checked, renewal_price_minor: inputToMinor(v('renewal_price')),
      renewal_days: v('renewal_days') ? Number(v('renewal_days')) : null,
      certificate_enabled: false, refund_policy: v('refund_policy'), is_demo: f.elements.is_demo.checked,
      ...(f.elements.tg_channel_id ? { tg_channel_id: v('tg_channel_id') || null, tg_group_id: v('tg_group_id') || null } : {}),
      updated_at: new Date().toISOString(),
    };
    if (row.start_mode === 'date' && !row.start_at) return toast('Guruhli kurs uchun boshlanish sanasini kiriting', 'err');
    if (row.renewal_enabled && (!row.renewal_price_minor || !row.renewal_days)) return toast('Uzaytirish narxi va kunlarini kiriting', 'err');
    try {
      const file = q('#coverFile', el).files[0];
      if (file) {
        const path = `covers/${c.id}-${Date.now()}.${(file.name.split('.').pop() || 'jpg').toLowerCase()}`;
        await db(client.storage.from('public-assets').upload(path, file, { upsert: true, contentType: file.type }));
        row.cover_url = client.storage.from('public-assets').getPublicUrl(path).data.publicUrl;
      }
      await db(client.from('courses').update(row).eq('id', c.id));
      toast('Saqlandi', 'ok');
      route();
    } catch (err) { toast(err.code === '23505' ? 'Bu havola band' : serverMsg(err), 'err'); }
  };
}

// ---------- Kurs: dastur (mavzu → darslar → test)
async function tabStructure(el, c) {
  const [allMods, allLessons, allQuizzes] = await Promise.all([
    db(client.from('modules').select('*').eq('course_id', c.id).order('position').order('created_at')),
    db(client.from('lessons').select('*').eq('course_id', c.id).order('position').order('created_at')),
    db(client.from('quizzes').select('*, questions(id, active)').eq('course_id', c.id)),
  ]);
  // Arxivdagilar alohida — asosiy ro'yxatda faqat faol elementlar
  const mods = allMods.filter((m) => !m.archived_at);
  const lessons = allLessons.filter((l) => !l.archived_at);
  const quizzes = allQuizzes.filter((z) => !z.archived_at);
  const arcMods = allMods.filter((m) => m.archived_at);
  const arcLessons = allLessons.filter((l) => l.archived_at && !arcMods.some((m) => m.id === l.module_id));
  const arcQuizzes = allQuizzes.filter((z) => z.archived_at && !arcMods.some((m) => m.id === z.module_id));
  const modTitle = (id) => allMods.find((m) => m.id === id)?.title || '—';
  el.innerHTML = `
    ${c.is_demo ? '<div class="notice info row-gap">Demo kurs videolari Storage\'ga yuklanmagan bo\'lsa: <button class="btn btn-ghost btn-sm" id="demoUp" type="button">Demo videolarni yuklash</button></div>' : ''}
    <div class="toolbar"><button class="btn btn-gold btn-sm" id="addMod" type="button">+ Mavzu qo'shish</button>
      <span class="muted small">Qoralama elementlar o'quvchiga ko'rinmaydi. Tartibni ↑↓ bilan o'zgartiring — o'quvchilar natijasi o'z darsida qoladi.</span></div>
    ${mods.map((m, mi) => {
      const ls = lessons.filter((l) => l.module_id === m.id);
      const z = quizzes.find((x) => x.module_id === m.id);
      const qn = z ? z.questions.filter((x) => x.active).length : 0;
      return `<section class="panel mod-card">
        <div class="mod-head">
          <div><b>${mi + 1}. ${esc(m.title)}</b> ${m.published ? '<span class="badge">e\'lon qilingan</span>' : '<span class="badge gray">qoralama</span>'}</div>
          <div class="row-gap">
            <button class="icon-btn" data-mup="${m.id}" ${mi === 0 ? 'disabled' : ''} aria-label="Yuqoriga">↑</button>
            <button class="icon-btn" data-mdown="${m.id}" ${mi === mods.length - 1 ? 'disabled' : ''} aria-label="Pastga">↓</button>
            <button class="btn btn-ghost btn-sm" data-mpub="${m.id}">${m.published ? 'Qoralamaga' : 'E\'lon qilish'}</button>
            <button class="btn btn-ghost btn-sm" data-medit="${m.id}">Nomi</button>
            <button class="btn btn-ghost btn-sm" data-marc="${m.id}">Arxivlash</button>
          </div>
        </div>
        <ul class="item-list">
          ${ls.map((l, li) => `<li>
            <span class="muted">${li + 1}.</span>
            <span class="t"><b>${esc(l.title)}</b>
              <span class="muted small">${l.duration_sec ? fmtDuration(l.duration_sec) : 'davomiylik yo\'q'} · ${l.video_ref ? '🎬 video bor' : '⚠ video yo\'q'}${l.is_free_preview ? ' · bepul' : ''}${l.attachments?.length ? ` · 📄 ${l.attachments.length}` : ''}</span></span>
            ${l.published ? '<span class="badge">e\'lon</span>' : '<span class="badge gray">qoralama</span>'}
            <button class="icon-btn" data-lup="${l.id}" ${li === 0 ? 'disabled' : ''} aria-label="Yuqoriga">↑</button>
            <button class="icon-btn" data-ldown="${l.id}" ${li === ls.length - 1 ? 'disabled' : ''} aria-label="Pastga">↓</button>
            <button class="btn btn-ghost btn-sm" data-ledit="${l.id}">Tahrirlash</button>
          </li>`).join('')}
          <li class="quiz-row">${z ? `<span class="muted">✎</span><span class="t"><b>${esc(z.title)}</b>
              <span class="muted small">${qn} savol · o'tish ${z.pass_percent}% · ${z.required ? 'majburiy' : 'mashq'}</span></span>
              ${z.published ? (qn ? '<span class="badge">e\'lon</span>' : '<span class="badge red">savol yo\'q</span>') : '<span class="badge gray">qoralama</span>'}
              <button class="btn btn-ghost btn-sm" data-qedit="${z.id}">Testni tahrirlash</button>`
            : allQuizzes.some((x) => x.module_id === m.id && x.archived_at)
              ? `<span class="t muted small">Mavzu testi arxivda</span><button class="btn btn-ghost btn-sm" data-qrestore="${allQuizzes.find((x) => x.module_id === m.id).id}">Testni tiklash</button>`
              : `<span class="t muted small">Mavzu testi yo'q</span><button class="btn btn-ghost btn-sm" data-qadd="${m.id}">+ Test qo'shish</button>`}</li>
        </ul>
        <button class="btn btn-ghost btn-sm" data-ladd="${m.id}">+ Dars qo'shish</button>
        <details class="mod-plan"><summary class="muted small">Mavzu rejasi${m.summary ? ` · ${m.summary.split('\n').filter((x) => x.trim()).length} band` : ''} — darslar yuklanmaguncha kurs sahifasida ko'rinadi</summary>
          <textarea class="input" rows="5" data-mplantext="${m.id}" placeholder="Har qatorga bitta mavzu">${esc(m.summary || '')}</textarea>
          <button class="btn btn-ghost btn-sm" data-mplan="${m.id}" style="margin-top:6px">Rejani saqlash</button>
        </details>
      </section>`;
    }).join('') || '<div class="empty">Hali mavzu yo\'q. Birinchi mavzuni qo\'shing.</div>'}
    ${arcMods.length + arcLessons.length + arcQuizzes.length ? `<section class="panel mod-card arc-panel">
      <div class="mod-head"><div><b>🗄 Arxiv</b> <span class="muted small">o'quvchilarga ko'rinmaydi · progress va natijalar saqlangan · tiklangach qoralama holatida qaytadi</span></div></div>
      <ul class="item-list">
        ${arcMods.map((m) => `<li><span class="muted">📁</span><span class="t"><b>${esc(m.title)}</b><span class="muted small">mavzu · ${allLessons.filter((l) => l.module_id === m.id).length} ta dars · arxivlangan ${fmtDate(m.archived_at)}</span></span><button class="btn btn-ghost btn-sm" data-mrestore="${m.id}">Tiklash</button></li>`).join('')}
        ${arcLessons.map((l) => `<li><span class="muted">🎬</span><span class="t"><b>${esc(l.title)}</b><span class="muted small">dars · «${esc(modTitle(l.module_id))}» · arxivlangan ${fmtDate(l.archived_at)}</span></span><button class="btn btn-ghost btn-sm" data-lrestore="${l.id}">Tiklash</button></li>`).join('')}
        ${arcQuizzes.map((z) => `<li><span class="muted">✎</span><span class="t"><b>${esc(z.title)}</b><span class="muted small">test · «${esc(modTitle(z.module_id))}» · arxivlangan ${fmtDate(z.archived_at)}</span></span><button class="btn btn-ghost btn-sm" data-qrestore="${z.id}">Tiklash</button></li>`).join('')}
      </ul></section>` : ''}`;

  const reload = () => tabStructure(el, c);
  // Butun ro'yxat qayta raqamlanadi (ID'lar o'zgarmaydi — natijalar o'z darsida qoladi)
  const swap = async (table, list, idx, dir) => {
    if (!list[idx] || !list[idx + dir]) return;
    const order = [...list];
    [order[idx], order[idx + dir]] = [order[idx + dir], order[idx]];
    for (let i = 0; i < order.length; i++) {
      if (order[i].position !== i + 1) await db(client.from(table).update({ position: i + 1 }).eq('id', order[i].id));
    }
    reload();
  };
  const normalize = (list) => [...list];
  const on = (attr, fn) => el.querySelectorAll(`[${attr}]`).forEach((b) => (b.onclick = () => fn(b.getAttribute(attr)).catch((e) => toast(serverMsg(e), 'err'))));

  q('#demoUp', el)?.addEventListener('click', async (e) => {
    e.target.disabled = true;
    try {
      const ls = lessons.filter((l) => /\/demo\.mp4$/.test(l.video_ref || ''));
      for (let i = 0; i < ls.length; i++) {
        const n = ls[i].id.slice(-1);   // seed: ...0101 → demo1.mp4 ... ...0104 → demo4.mp4
        // Javobni tekshiramiz: video bo'lmasa (masalan, CDN xato sahifasi) — qayta urinamiz
        let blob = null;
        for (let a = 0; a < 3 && !blob; a++) {
          const r = await fetch(`/supabase/demo-media/demo${n}.mp4?v=${Date.now()}`, { cache: 'no-store' });
          const b = r.ok ? await r.blob() : null;
          const head = b ? new Uint8Array(await b.slice(4, 8).arrayBuffer()) : null;
          const isMp4 = head && String.fromCharCode(...head) === 'ftyp';
          if (isMp4) blob = new Blob([b], { type: 'video/mp4' });
          else await new Promise((res) => setTimeout(res, 1500));
        }
        if (!blob) throw new Error(`demo${n}.mp4 faylini yuklab bo'lmadi — qayta urinib ko'ring`);
        await db(client.storage.from('course-media').upload(ls[i].video_ref, blob, { upsert: true, contentType: 'video/mp4' }));
      }
      toast(`${ls.length} ta demo video yuklandi`, 'ok');
    } catch (err) { toast(serverMsg(err), 'err'); e.target.disabled = false; }
  });
  q('#addMod', el).onclick = async () => {
    const title = prompt('Mavzu nomi:', `${mods.length + 1}-mavzu`);
    if (!title) return;
    await db(client.from('modules').insert({ course_id: c.id, title: title.trim(), position: mods.length + 1 }));
    reload();
  };
  on('data-medit', async (id) => {
    const m = mods.find((x) => x.id === id); const t = prompt('Mavzu nomi:', m.title);
    if (t) { await db(client.from('modules').update({ title: t.trim() }).eq('id', id)); reload(); }
  });
  on('data-mplan', async (id) => {
    const t = el.querySelector(`[data-mplantext="${id}"]`).value.trim();
    await db(client.from('modules').update({ summary: t || null }).eq('id', id)); toast('Reja saqlandi', 'ok'); reload();
  });
  on('data-mpub', async (id) => { const m = mods.find((x) => x.id === id); await db(client.from('modules').update({ published: !m.published }).eq('id', id)); reload(); });
  on('data-marc', async (id) => {
    const n = lessons.filter((l) => l.module_id === id).length;
    if (!confirm(`Mavzu${n ? ` va undagi ${n} ta dars` : ''} arxivga o'tkazilsinmi?\n\nO'quvchilarga ko'rinmay qoladi. Progress va natijalar saqlanadi — pastdagi "Arxiv" bo'limidan istalgan vaqt tiklash mumkin.`)) return;
    await db(client.from('modules').update({ archived_at: new Date().toISOString() }).eq('id', id));
    toast('Mavzu arxivlandi', 'ok'); reload();
  });
  const endPos = (list) => list.reduce((mx, x) => Math.max(mx, x.position || 0), 0) + 1;
  on('data-mrestore', async (id) => {
    await db(client.from('modules').update({ archived_at: null, position: endPos(mods) }).eq('id', id));
    toast('Mavzu tiklandi (qoralama holatida)', 'ok'); reload();
  });
  on('data-lrestore', async (id) => {
    const l = allLessons.find((x) => x.id === id);
    await db(client.from('lessons').update({ archived_at: null, position: endPos(lessons.filter((x) => x.module_id === l.module_id)) }).eq('id', id));
    toast('Dars tiklandi (qoralama holatida)', 'ok'); reload();
  });
  on('data-qrestore', async (id) => {
    await db(client.from('quizzes').update({ archived_at: null }).eq('id', id));
    toast('Test tiklandi (qoralama holatida)', 'ok'); reload();
  });
  on('data-mup', async (id) => { const l = normalize(mods); await swap('modules', l, l.findIndex((x) => x.id === id), -1); });
  on('data-mdown', async (id) => { const l = normalize(mods); await swap('modules', l, l.findIndex((x) => x.id === id), 1); });
  on('data-lup', async (id) => { const mid = lessons.find((x) => x.id === id).module_id; const l = normalize(lessons.filter((x) => x.module_id === mid)); await swap('lessons', l, l.findIndex((x) => x.id === id), -1); });
  on('data-ldown', async (id) => { const mid = lessons.find((x) => x.id === id).module_id; const l = normalize(lessons.filter((x) => x.module_id === mid)); await swap('lessons', l, l.findIndex((x) => x.id === id), 1); });
  on('data-ladd', async (mid) => {
    const n = lessons.filter((l) => l.module_id === mid).length;
    const [l] = await db(client.from('lessons').insert({ module_id: mid, course_id: c.id, title: `${n + 1}-dars`, position: n + 1 }).select());
    lessonEditor(l, reload);
  });
  on('data-ledit', async (id) => lessonEditor(lessons.find((x) => x.id === id), reload));
  on('data-qadd', async (mid) => {
    const [z] = await db(client.from('quizzes').insert({ module_id: mid, course_id: c.id, title: 'Mavzu testi' }).select());
    quizEditor(z, reload);
  });
  on('data-qedit', async (id) => quizEditor(quizzes.find((x) => x.id === id), reload));
}

function readDuration(file) {
  return new Promise((resolve) => {
    const v = document.createElement('video');
    v.preload = 'metadata';
    v.onloadedmetadata = () => { URL.revokeObjectURL(v.src); resolve(Math.round(v.duration)); };
    v.onerror = () => resolve(null);
    v.src = URL.createObjectURL(file);
  });
}

function lessonEditor(l, onDone) {
  const atts = [...(l.attachments || [])];
  const { el, close } = openModal(`<h3>Dars</h3>
    <form id="lf" style="margin-top:14px">
      <div class="field"><label for="lf_t">Dars nomi</label><input class="input" id="lf_t" required maxlength="200" value="${esc(l.title)}"></div>
      <div class="field"><label>Video</label>
        <div class="row-gap"><select class="input" id="lf_p" style="max-width:220px">
          <option value="bunny" ${l.video_provider !== 'storage' ? 'selected' : ''}>Bunny Stream (tavsiya)</option>
          <option value="storage" ${l.video_provider === 'storage' ? 'selected' : ''}>Fayl yuklash (kichik videolar)</option></select>
          <span class="muted small" id="lf_cur">${l.video_ref ? `Joriy: ${esc(l.video_ref.split('/').pop())}` : 'Video yo\'q'}</span></div>
        <input type="file" accept="video/mp4,video/webm" id="lf_file" style="margin-top:8px">
        <div id="lf_bunnybox" hidden style="margin-top:8px">
          <div class="row-gap"><select class="input" id="lf_bsel" style="flex:1"><option value="">Bunny kutubxonasidan videoni tanlang…</option></select>
            <button type="button" class="btn btn-ghost btn-sm" id="lf_brefresh">↻</button></div>
          <input class="input" id="lf_bunny" placeholder="yoki video ID (GUID) ni qo'lda kiriting" value="${l.video_provider === 'bunny' ? esc(l.video_ref || '') : ''}" style="margin-top:8px">
          <span class="hint" id="lf_bhint">Videoni avval Bunny panelida yuklang: dash.bunny.net → Stream → kutubxona → Upload. Davomiylik avtomatik olinadi.</span>
        </div>
        <div class="upbar" id="lf_up" hidden><i></i></div>
        ${(l.video_history || []).length ? `<details class="vhist" style="margin-top:10px"><summary class="muted small">Avvalgi videolar (${l.video_history.length})</summary>
          ${l.video_history.map((v, i) => `<div class="list-row"><span class="small">🎬 ${esc(String(v.ref).split('/').pop())} <span class="muted">· ${v.duration_sec ? fmtDuration(v.duration_sec) : '—'} · ${fmtDate(v.replaced_at)} gacha</span></span><button type="button" class="btn btn-ghost btn-sm" data-vrestore="${i}">Qaytarish</button></div>`).join('')}
        </details>` : ''}
      </div>
      <div class="grid2">
        <div class="field"><label for="lf_d">Davomiyligi (soniya)</label><input class="input" id="lf_d" type="number" min="1" value="${l.duration_sec ?? ''}"><span class="hint">Fayl yuklanganda avtomatik aniqlanadi</span></div>
        <div class="field"><label>Subtitr (.vtt)</label><input type="file" accept=".vtt,text/vtt" id="lf_sub">${l.subtitle_ref ? '<span class="hint">Subtitr bor</span>' : ''}</div>
      </div>
      <div class="field"><label>Dars matni / konspekt</label><textarea class="input" id="lf_b" rows="5">${esc(l.body)}</textarea></div>
      <div class="field"><label>PDF va fayllar</label><div id="lf_atts"></div><input type="file" id="lf_att" accept=".pdf,.xlsx,.docx,.zip,.png,.jpg"></div>
      <div class="row-gap" style="margin:4px 0 16px">
        <label class="check"><input type="checkbox" id="lf_free" ${l.is_free_preview ? 'checked' : ''}> Bepul tanishuv darsi</label>
        <label class="check"><input type="checkbox" id="lf_pub" ${l.published ? 'checked' : ''}> E'lon qilingan</label>
      </div>
      <div class="row-gap"><button class="btn btn-gold" type="submit" id="lf_save">Saqlash</button>
        <button class="btn btn-ghost btn-sm" type="button" id="lf_arc" style="margin-left:auto">Darsni arxivlash</button></div>
    </form>`, true);
  const prov = q('#lf_p', el);
  const syncProv = () => { q('#lf_file', el).hidden = prov.value !== 'storage'; q('#lf_bunnybox', el).hidden = prov.value !== 'bunny'; if (prov.value === 'bunny') loadBunny(); };
  const bstatus = (v) => v.status === 4 ? '' : v.status === 5 ? ' · ⚠ xato' : ` · tayyorlanmoqda ${v.encode_progress || 0}%`;
  let bunnyLoaded = false;
  const loadBunny = async (force) => {
    if (bunnyLoaded && !force) return;
    const sel = q('#lf_bsel', el), hint = q('#lf_bhint', el);
    try {
      const list = await rpc(client, 'admin_bunny_videos', {});
      bunnyLoaded = true;
      const cur = q('#lf_bunny', el).value.trim();
      sel.innerHTML = '<option value="">Bunny kutubxonasidan videoni tanlang…</option>' + list.map((v) =>
        `<option value="${esc(v.guid)}" data-len="${v.length || ''}" ${v.guid === cur ? 'selected' : ''}>${esc(v.title)} · ${v.length ? fmtDuration(v.length) : '—'}${bstatus(v)}</option>`).join('');
      if (!list.length) hint.textContent = 'Kutubxonada hali video yo\'q. dash.bunny.net → Stream → kutubxona → Upload.';
    } catch (e) {
      hint.textContent = String(e.message || '').includes('bunny_not_configured')
        ? 'Bunny hali ulanmagan (kutubxona ID yoki API kalit yo\'q). Video ID ni qo\'lda kiritishingiz mumkin.'
        : 'Bunny ro\'yxatini olib bo\'lmadi: ' + serverMsg(e);
    }
  };
  q('#lf_brefresh', el).onclick = () => loadBunny(true);
  q('#lf_bsel', el).onchange = (e) => {
    const o = e.target.selectedOptions[0]; if (!o?.value) return;
    q('#lf_bunny', el).value = o.value;
    if (o.dataset.len) q('#lf_d', el).value = o.dataset.len;
    if (!q('#lf_t', el).value.trim() || /^\d+-dars$/.test(q('#lf_t', el).value.trim())) q('#lf_t', el).value = o.textContent.split(' · ')[0];
  };
  q('#lf_bunny', el).onchange = async (e) => {
    const g = e.target.value.trim(); if (!/^[0-9a-f-]{36}$/i.test(g)) return;
    try { const v = await rpc(client, 'admin_bunny_video', { p_guid: g }); if (v.length) q('#lf_d', el).value = v.length; } catch (_) {}
  };
  prov.onchange = syncProv; syncProv();
  const drawAtts = () => {
    q('#lf_atts', el).innerHTML = atts.map((a, i) => `<div class="list-row"><span>📄 ${esc(a.name)}</span><button type="button" class="btn btn-danger btn-sm" data-ad="${i}">×</button></div>`).join('');
    el.querySelectorAll('[data-ad]').forEach((b) => (b.onclick = () => { atts.splice(+b.dataset.ad, 1); drawAtts(); }));
  };
  drawAtts();
  q('#lf_file', el).onchange = async (e) => { const d = await readDuration(e.target.files[0]); if (d) q('#lf_d', el).value = d; };
  q('#lf_att', el).onchange = async (e) => {
    const f = e.target.files[0]; if (!f) return;
    const path = `lessons/${l.id}/files/${Date.now()}-${f.name.replace(/[^\w.\-]/g, '_')}`;
    try { await db(client.storage.from('course-media').upload(path, f, { contentType: f.type || 'application/octet-stream' })); atts.push({ name: f.name, path }); drawAtts(); toast('Fayl yuklandi', 'ok'); }
    catch (err) { toast(serverMsg(err), 'err'); }
    e.target.value = '';
  };
  q('#lf_arc', el).onclick = async () => {
    if (!confirm('Dars arxivga o\'tkazilsinmi?\n\nO\'quvchilarga ko\'rinmay qoladi. Progress saqlanadi — "Arxiv" bo\'limidan istalgan vaqt tiklash mumkin.')) return;
    try { await db(client.from('lessons').update({ archived_at: new Date().toISOString() }).eq('id', l.id)); toast('Dars arxivlandi', 'ok'); close(); onDone(); }
    catch (err) { toast(serverMsg(err), 'err'); }
  };
  el.querySelectorAll('[data-vrestore]').forEach((b) => (b.onclick = async () => {
    const v = l.video_history[+b.dataset.vrestore];
    if (!confirm(`"${String(v.ref).split('/').pop()}" videosi qaytarilsinmi? Joriy video ham tarixda saqlanadi.`)) return;
    try {
      await db(client.from('lessons').update({ video_provider: v.provider || 'storage', video_ref: v.ref, duration_sec: v.duration_sec ?? l.duration_sec }).eq('id', l.id));
      toast('Avvalgi video qaytarildi', 'ok'); close(); onDone();
    } catch (err) { toast(serverMsg(err), 'err'); }
  }));
  q('#lf', el).onsubmit = async (e) => {
    e.preventDefault();
    const btn = q('#lf_save', el); btn.disabled = true;
    try {
      const row = { title: q('#lf_t', el).value.trim(), body: q('#lf_b', el).value.trim() || null, is_free_preview: q('#lf_free', el).checked,
                    duration_sec: q('#lf_d', el).value ? Number(q('#lf_d', el).value) : null, attachments: atts };
      const file = q('#lf_file', el).files[0];
      if (prov.value === 'storage' && file) {
        const path = `lessons/${l.id}/video-${Date.now()}.${(file.name.split('.').pop() || 'mp4').toLowerCase()}`;
        q('#lf_up', el).hidden = false; q('#lf_up i', el).style.width = '35%';
        await db(client.storage.from('course-media').upload(path, file, { contentType: file.type || 'video/mp4' }));
        q('#lf_up i', el).style.width = '100%';
        row.video_provider = 'storage'; row.video_ref = path;
      } else if (prov.value === 'bunny' && q('#lf_bunny', el).value.trim()) {
        row.video_provider = 'bunny'; row.video_ref = q('#lf_bunny', el).value.trim();
      }
      const sub = q('#lf_sub', el).files[0];
      if (sub) {
        const sp = `lessons/${l.id}/subs-${Date.now()}.vtt`;
        await db(client.storage.from('course-media').upload(sp, sub, { contentType: 'text/vtt' }));
        row.subtitle_ref = sp;
      }
      await db(client.from('lessons').update(row).eq('id', l.id));
      const wantPub = q('#lf_pub', el).checked;
      if (wantPub !== l.published) {
        try { await db(client.from('lessons').update({ published: wantPub }).eq('id', l.id)); }
        catch (err) { if (String(err.message).includes('publish_blocked')) { toast('E\'lon qilinmadi: avval video yuklang va davomiylikni kiriting', 'err'); btn.disabled = false; return; } throw err; }
      }
      toast('Dars saqlandi', 'ok'); close(); onDone();
    } catch (err) { toast(serverMsg(err), 'err'); btn.disabled = false; }
  };
}

async function quizEditor(z, onDone) {
  let qs = await db(client.from('questions').select('*').eq('quiz_id', z.id).eq('active', true).order('position').order('created_at'));
  const { el, close } = openModal('<div class="loader"><div class="spin"></div></div>', true, onDone);
  const draw = () => {
    el.innerHTML = `<h3>Mavzu testi</h3>
      <form id="qf" style="margin-top:14px">
        <div class="grid3">
          <div class="field"><label>Nomi</label><input class="input" name="title" value="${esc(z.title)}" maxlength="120"></div>
          <div class="field"><label>O'tish bali, %</label><input class="input" name="pass" type="number" min="1" max="100" value="${z.pass_percent}"></div>
          <div class="field"><label>Turi</label><select class="input" name="req"><option value="1" ${z.required ? 'selected' : ''}>Majburiy (keyingi mavzuni ochadi)</option><option value="0" ${!z.required ? 'selected' : ''}>Mashq</option></select></div>
        </div>
        <label class="check"><input type="checkbox" name="pub" ${z.published ? 'checked' : ''}> E'lon qilingan</label>
        <button class="btn btn-gold btn-sm" type="submit" style="margin-top:10px">Test sozlamalarini saqlash</button>
      </form>
      <h4 class="sec">Savollar (${qs.length})</h4>
      <div id="qlist">${qs.map((x, i) => `<div class="qcard"><b>${i + 1}. ${esc(x.text)}</b>
        <ul>${x.options.map((o) => `<li class="${o.id === x.correct_option ? 'good' : ''}">${o.id === x.correct_option ? '✓ ' : ''}${esc(o.text)}</li>`).join('')}</ul>
        ${x.explanation ? `<p class="muted small">${esc(x.explanation)}</p>` : ''}
        <div class="row-gap"><button type="button" class="btn btn-ghost btn-sm" data-qe="${x.id}">Tahrirlash</button><button type="button" class="btn btn-danger btn-sm" data-qd="${x.id}">O'chirish</button></div></div>`).join('') || '<div class="empty">Savol yo\'q</div>'}</div>
      <button type="button" class="btn btn-gold btn-sm" id="qadd">+ Savol qo'shish</button>
      <button type="button" class="btn btn-ghost btn-sm" id="qdel" style="float:right">Testni arxivlash</button>`;
    q('#qf', el).onsubmit = async (e) => {
      e.preventDefault(); const f = e.target;
      try {
        await db(client.from('quizzes').update({ title: f.title.value.trim() || 'Mavzu testi', pass_percent: Number(f.pass.value) || 80, required: f.req.value === '1', published: f.pub.checked }).eq('id', z.id));
        Object.assign(z, { title: f.title.value, pass_percent: Number(f.pass.value), required: f.req.value === '1', published: f.pub.checked });
        toast('Saqlandi', 'ok');
      } catch (err) { toast(serverMsg(err), 'err'); }
    };
    q('#qadd', el).onclick = () => questionForm(null);
    el.querySelectorAll('[data-qe]').forEach((b) => (b.onclick = () => questionForm(qs.find((x) => x.id === b.dataset.qe))));
    el.querySelectorAll('[data-qd]').forEach((b) => (b.onclick = async () => {
      if (!confirm('Savol o\'chirilsinmi? Avvalgi urinishlar natijasi saqlanadi.')) return;
      await db(client.from('questions').update({ active: false }).eq('id', b.dataset.qd)); await refresh();
    }));
    q('#qdel', el).onclick = async () => {
      if (!confirm('Test arxivga o\'tkazilsinmi?\n\nO\'quvchilarga ko\'rinmay qoladi, urinishlar tarixi saqlanadi. Istalgan vaqt tiklash mumkin.')) return;
      try { await db(client.from('quizzes').update({ archived_at: new Date().toISOString() }).eq('id', z.id)); toast('Test arxivlandi', 'ok'); close(); }
      catch (err) { toast(serverMsg(err), 'err'); }
    };
  };
  const refresh = async () => { qs = await db(client.from('questions').select('*').eq('quiz_id', z.id).eq('active', true).order('position').order('created_at')); draw(); };
  const questionForm = (x) => {
    const opts = x ? x.options.map((o) => ({ ...o })) : [{ id: 'a', text: '' }, { id: 'b', text: '' }, { id: 'c', text: '' }];
    let correct = x ? x.correct_option : 'a';
    const box = document.createElement('div');
    box.className = 'qform panel';
    const render = () => {
      box.innerHTML = `<div class="field"><label>Savol</label><textarea class="input" id="qt" rows="2">${esc(x?.text)}</textarea></div>
        <label class="small muted">Variantlar (to'g'ri javobni belgilang)</label>
        ${opts.map((o, i) => `<div class="row-gap" style="margin:6px 0"><input type="radio" name="corr" value="${o.id}" ${correct === o.id ? 'checked' : ''} aria-label="To'g'ri javob">
          <input class="input" data-oi="${i}" value="${esc(o.text)}" placeholder="Variant ${i + 1}" style="flex:1">
          ${opts.length > 2 ? `<button type="button" class="icon-btn" data-or="${i}" aria-label="Olib tashlash">×</button>` : ''}</div>`).join('')}
        ${opts.length < 6 ? '<button type="button" class="btn btn-ghost btn-sm" id="oadd">+ Variant</button>' : ''}
        <div class="field" style="margin-top:10px"><label>Izoh (natijadan keyin ko'rsatiladi)</label><input class="input" id="qx" value="${esc(x?.explanation)}"></div>
        <div class="row-gap"><button type="button" class="btn btn-gold btn-sm" id="qsave">Saqlash</button><button type="button" class="btn btn-ghost btn-sm" id="qcancel">Bekor</button></div>`;
      box.querySelectorAll('[data-oi]').forEach((inp) => (inp.oninput = () => { opts[+inp.dataset.oi].text = inp.value; }));
      box.querySelectorAll('[name=corr]').forEach((r) => (r.onchange = () => { correct = r.value; }));
      box.querySelectorAll('[data-or]').forEach((b) => (b.onclick = () => { const [rm] = opts.splice(+b.dataset.or, 1); if (rm.id === correct) correct = opts[0].id; render(); }));
      box.querySelector('#oadd')?.addEventListener('click', () => { const used = new Set(opts.map((o) => o.id)); const id = 'abcdefgh'.split('').find((ch) => !used.has(ch)); opts.push({ id, text: '' }); render(); });
      box.querySelector('#qcancel').onclick = () => box.remove();
      box.querySelector('#qsave').onclick = async () => {
        const text = box.querySelector('#qt').value.trim(), clean = opts.map((o) => ({ id: o.id, text: o.text.trim() })).filter((o) => o.text);
        if (!text) return toast('Savol matnini kiriting', 'err');
        if (clean.length < 2) return toast('Kamida 2 ta variant kerak', 'err');
        if (!clean.some((o) => o.id === correct)) return toast('To\'g\'ri javobni belgilang', 'err');
        const row = { quiz_id: z.id, text, options: clean, correct_option: correct, explanation: box.querySelector('#qx').value.trim() || null };
        try {
          if (x) {
            // Tarixni saqlash uchun eski savol nofaol qilinadi, yangisi qo'shiladi
            await db(client.from('questions').update({ active: false }).eq('id', x.id));
            await db(client.from('questions').insert({ ...row, position: x.position }));
          } else {
            await db(client.from('questions').insert({ ...row, position: qs.length + 1 }));
          }
          toast('Savol saqlandi', 'ok'); await refresh();
        } catch (err) { toast(serverMsg(err), 'err'); }
      };
    };
    render();
    q('#qlist', el).after(box);
    box.querySelector('#qt').focus();
  };
  draw();
}

// ---------- Kurs: e'lon qilish
async function tabPublish(el, c) {
  const issues = await rpc(client, 'admin_course_check', { p_course: c.id });
  const errors = issues.filter((i) => i.level === 'error');
  el.innerHTML = `
    <section class="panel">
      <h3>Tekshiruv</h3>
      ${issues.length ? `<ul class="issues">${issues.map((i) => `<li class="${i.level}"><b>${esc(i.where)}</b> — ${esc(i.text)}</li>`).join('')}</ul>`
        : '<div class="status-box ok"><span class="ic">✓</span><div><b>Hammasi joyida</b><span>E\'lon qilingan barcha darslarda video bor, testlarda savollar bor.</span></div></div>'}
      <p class="muted small" style="margin-top:10px">Qoralama mavzu yoki dars tayyor qismlarni chiqarishga xalaqit bermaydi — u shunchaki ko'rinmaydi.</p>
    </section>
    <section class="panel">
      <h3>Sotuv holati</h3>
      <div class="row-gap" style="margin:10px 0">${Object.entries(SALE).map(([k, [v]]) => `<button type="button" class="btn btn-sm ${c.sale_status === k ? 'btn-gold' : 'btn-ghost'}" data-sale="${k}">${v}</button>`).join('')}</div>
      <p class="muted small">"Qabul yopiq" — yangi xarid to'xtaydi, mavjud o'quvchilar o'qishda davom etadi. "Arxiv" — sahifa ochiladi, sotuv yo'q.</p>
    </section>
    <section class="panel">
      <h3>Kurs nashri</h3>
      <label class="check"><input type="checkbox" id="cc" ${c.content_complete ? 'checked' : ''}> Barcha darslar chiqarildi (nashr yakunlangan)</label>
      <p class="muted small" style="margin-top:8px">Belgilanmaguncha hech kim kursni "tugatdi" deb hisoblanmaydi — bosqichma-bosqich chiqarilayotgan kursda o'quvchi oxirgi mavjud darsga yetgani uchun muddatidan oldin bitirmaydi. Belgilaganingizda barcha talablarni bajarganlar avtomatik bitiradi.</p>
    </section>`;
  el.querySelectorAll('[data-sale]').forEach((b) => (b.onclick = async () => {
    if (b.dataset.sale === 'on_sale' && errors.length && !confirm(`${errors.length} ta muammo bor. Baribir sotuvga chiqarilsinmi? (Muammoli elementlar o'quvchiga ko'rinmaydi)`)) return;
    try { await db(client.from('courses').update({ sale_status: b.dataset.sale }).eq('id', c.id)); toast('Holat yangilandi', 'ok'); route(); }
    catch (err) { toast(serverMsg(err), 'err'); }
  }));
  q('#cc', el).onchange = async (e) => {
    try {
      await db(client.from('courses').update({ content_complete: e.target.checked }).eq('id', c.id));
      if (e.target.checked) await rpc(client, 'admin_run_jobs');
      toast(e.target.checked ? 'Nashr yakunlandi' : 'Nashr davom etmoqda', 'ok');
    } catch (err) { e.target.checked = !e.target.checked; toast(serverMsg(err), 'err'); }
  };
}

async function tabStats(el, c) {
  const s = await rpc(client, 'admin_course_stats', { p_course: c.id });
  const max = Math.max(1, s.enrolled);
  el.innerHTML = `
    <div class="stats">
      <div class="stat"><b>${s.enrolled}</b><span>Yozilgan o'quvchilar</span></div>
      <div class="stat"><b>${s.started}</b><span>O'qishni boshlagan</span></div>
      <div class="stat"><b>${s.quiz_passed}</b><span>Kamida bitta testdan o'tgan</span></div>
      <div class="stat"><b>${s.completed}</b><span>Kursni tugatgan</span></div>
    </div>
    <section class="panel" style="margin-top:22px"><h3>Darslar bo'yicha</h3>
      <p class="sub">"To'xtab qolgan" — hozir aynan shu element ularning navbatdagi qadami. Demo va admin faolligi hisobga olinmaydi.</p>
      <div class="tbl-wrap"><table class="tbl"><thead><tr><th>Element</th><th>Bajarganlar</th><th>To'xtab qolgan</th></tr></thead>
      <tbody>${s.items.map((i) => `<tr><td>${i.type === 'quiz' ? '✎ ' : ''}${esc(i.title)}<div class="muted small">${esc(i.module)}</div></td>
        <td><div class="bar"><i style="width:${(i.done / max) * 100}%"></i></div> ${i.done}</td><td>${i.stuck ? `<b>${i.stuck}</b>` : '0'}</td></tr>`).join('')}</tbody></table></div>
    </section>`;
}

// ================================================================== O'QUVCHILAR
async function pageStudents(pane) {
  await loadCourses();
  const qs = new URLSearchParams(sessionStorage.getItem('sq') || '');
  pane.innerHTML = `
    <div class="toolbar">
      <input class="input" id="sq" placeholder="Ism, email, telefon yoki Telegram" value="${esc(qs.get('q') || '')}" style="max-width:300px">
      <select class="input" id="sc" style="max-width:240px"><option value="">Barcha kurslar</option>${state.courses.map((c) => `<option value="${c.id}" ${qs.get('c') === c.id ? 'selected' : ''}>${esc(c.title)}</option>`).join('')}</select>
      <span class="muted small" id="scount"></span>
      <button class="btn btn-gold btn-sm" id="imp" type="button" style="margin-left:auto">⬆ Import / biriktirish</button>
    </div>
    <div class="tbl-wrap"><table class="tbl"><thead><tr><th>O'quvchi</th><th>Kurslar</th><th>Oxirgi faollik</th><th>Ro'yxatdan</th></tr></thead><tbody id="sbody"></tbody></table></div>`;
  let t;
  const load = async () => {
    const p = { p_query: q('#sq', pane).value.trim() || null, p_course: q('#sc', pane).value || null };
    sessionStorage.setItem('sq', new URLSearchParams({ q: p.p_query || '', c: p.p_course || '' }).toString());
    const rows = await rpc(client, 'admin_students', p);
    q('#scount', pane).textContent = `${rows.length} ta`;
    q('#sbody', pane).innerHTML = rows.map((u) => `<tr class="click" data-u="${u.id}">
      <td><div class="who">${avatarHTML(u)}<div><b>${esc(u.full_name || '—')}</b>${u.role === 'admin' ? ' <span class="badge soon">admin</span>' : ''}<div class="muted small">${esc(u.email)}</div></div></div></td>
      <td>${(u.courses || []).map((c) => `<span class="badge ${c.active ? '' : 'gray'}">${esc(c.title)}</span>`).join(' ') || '<span class="muted">—</span>'}</td>
      <td>${u.last_activity ? fmtDate(u.last_activity, true) : '—'}</td><td>${fmtDate(u.created_at)}</td></tr>`).join('') || '<tr><td colspan="4" class="muted center">Topilmadi</td></tr>';
    pane.querySelectorAll('[data-u]').forEach((tr) => (tr.onclick = () => { location.hash = `oquvchi/${tr.dataset.u}`; }));
  };
  q('#sq', pane).oninput = () => { clearTimeout(t); t = setTimeout(load, 300); };
  q('#sc', pane).onchange = load;
  q('#imp', pane).onclick = importModal;
  await load();
}

function importModal() {
  const { el, close } = openModal(`<h3>O'quvchilarni biriktirish</h3>
    <p class="muted small">Sovg'a, stipendiya yoki oldin sotilgan kurslarni ko'chirish uchun. Ro'yxatdan o'tmaganlarga kurs ular ro'yxatdan o'tganda avtomatik beriladi.</p>
    <form id="imf" style="margin-top:12px">
      <div class="grid3">
        <div class="field"><label>Kurs</label><select class="input" name="course" required>${state.courses.map((c) => `<option value="${c.id}">${esc(c.title)}</option>`).join('')}</select></div>
        <div class="field"><label>Kirish, kun <span class="muted">(bo'sh — doimiy)</span></label><input class="input" name="days" type="number" min="1"></div>
        <div class="field"><label>Turi</label><select class="input" name="source"><option value="import">Ko'chirish (import)</option><option value="gift">Sovg'a / stipendiya</option><option value="admin">Admin</option></select></div>
      </div>
      <div class="field"><label>Emaillar (har qatorda bittadan) yoki CSV fayl</label><textarea class="input" name="emails" rows="6" placeholder="ali@gmail.com&#10;vali@mail.ru"></textarea><input type="file" accept=".csv,.txt" id="imfile" style="margin-top:6px"></div>
      <button class="btn btn-ghost" type="button" id="imprev">Oldindan ko'rish</button>
      <div id="imres"></div>
    </form>`, true);
  q('#imfile', el).onchange = async (e) => {
    const txt = await e.target.files[0].text();
    const emails = (txt.match(/[^\s,;"'<>]+@[^\s,;"'<>]+\.[^\s,;"'<>]+/g) || []);
    el.querySelector('[name=emails]').value = emails.join('\n');
  };
  q('#imprev', el).onclick = async () => {
    const f = q('#imf', el), emails = f.emails.value.split(/[\n,;]+/).map((x) => x.trim()).filter(Boolean);
    if (!emails.length) return toast('Emaillarni kiriting', 'err');
    const rows = await rpc(client, 'admin_import_preview', { p_course: f.course.value, p_emails: emails });
    const ok = rows.filter((r) => r.valid && !r.has_access);
    q('#imres', el).innerHTML = `
      <div class="tbl-wrap" style="margin:12px 0;max-height:280px;overflow:auto"><table class="tbl"><thead><tr><th>Email</th><th>Holat</th></tr></thead><tbody>
      ${rows.map((r) => `<tr><td>${esc(r.email)}${r.dup ? ' <span class="badge soon">dublikat — birlashtirildi</span>' : ''}</td>
        <td>${!r.valid ? '<span class="badge red">noto\'g\'ri email</span>' : r.has_access ? '<span class="badge gray">kurs allaqachon bor — o\'tkazib yuboriladi</span>'
          : r.user_id ? `<span class="badge">mavjud o'quvchi: ${esc(r.name || '')}</span>` : r.pending ? '<span class="badge gray">kutishda</span>' : '<span class="badge blue">yangi — ro\'yxatdan o\'tganda beriladi</span>'}</td></tr>`).join('')}
      </tbody></table></div>
      <div class="field"><label for="imreason">Sabab</label><input class="input" id="imreason" placeholder="Masalan: 2024 yilgi guruh" required></div>
      <button class="btn btn-gold" type="button" id="imgo" ${ok.length ? '' : 'disabled'}>${ok.length} ta o'quvchini biriktirish</button>`;
    q('#imgo', el).onclick = async () => {
      const reason = q('#imreason', el).value.trim();
      if (!reason) return toast('Sababni yozing', 'err');
      try {
        const r = await rpc(client, 'admin_import_commit', { p_course: f.course.value, p_emails: emails, p_days: f.days.value ? Number(f.days.value) : null, p_source: f.source.value, p_reason: reason });
        toast(`Biriktirildi: ${r.granted}, kutishda: ${r.pending}, o'tkazildi: ${r.skipped}`, 'ok'); close(); route();
      } catch (err) { toast(serverMsg(err), 'err'); }
    };
  };
}

async function tgUserPanel(el, uid) {
  let t;
  try { t = await rpc(client, 'admin_tg_user', { p_uid: uid }); } catch (e) { el.innerHTML = `<h3>Telegram</h3><div class="muted small">${esc(serverMsg(e))}</div>`; return; }
  const ST = { joined: '<span class="badge">a\'zo</span>', removed: '<span class="badge gray">chiqqan / chiqarilgan</span>' };
  el.innerHTML = `<div class="panel-head"><h3>Telegram</h3>${t.telegram_id ? '<button class="btn btn-danger btn-sm" id="tgUnlink" type="button">Telegramni uzish</button>' : ''}</div>
    ${t.telegram_id ? `<p class="small">Ulangan: ${t.username ? `<a class="link" href="https://t.me/${esc(t.username)}" target="_blank" rel="noopener">@${esc(t.username)}</a>` : 'username yo\'q'} · ID <code>${t.telegram_id}</code>${t.has_topic ? ' · yordam guruhida mavzusi bor' : ''}</p>`
      : '<p class="small muted">Telegram ulanmagan.</p>'}
    ${t.chats.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>Kanal / guruh</th><th>Holat</th><th>Sana</th></tr></thead><tbody>
      ${t.chats.map((c) => `<tr><td>${c.type === 'channel' ? '📢' : '💬'} ${esc(c.title)}</td><td>${ST[c.status] || esc(c.status)}</td><td>${fmtDate(c.removed_at || c.joined_at, true)}</td></tr>`).join('')}
      </tbody></table></div>` : ''}
    <p class="hint">Kursni "Yopish" bilan yopsangiz, bot o'quvchini 1 daqiqa ichida shu kursning kanal va guruhidan o'zi chiqaradi. "Telegramni uzish" esa uni barcha kurs chatlaridan chiqaradi — o'quvchi kabinetdan qayta ulashi mumkin.</p>`;
  const b = q('#tgUnlink', el);
  if (b) b.onclick = async () => {
    if (!confirm('Telegram akkaunt profildan uziladi va bot 1 daqiqada uni barcha kurs kanal/guruhlaridan chiqaradi. Davom etilsinmi?')) return;
    try { await rpc(client, 'admin_tg_unlink', { p_uid: uid }); toast('Uzildi — bot 1 daqiqada chiqaradi', 'ok'); tgUserPanel(el, uid); }
    catch (err) { toast(serverMsg(err), 'err'); }
  };
}

async function pageStudent(pane, uid) {
  await loadCourses();
  const d = await rpc(client, 'admin_student', { p_uid: uid });
  const p = d.profile;
  if (!p) { pane.innerHTML = '<div class="empty"><b>O\'quvchi topilmadi</b></div>'; return; }
  pane.innerHTML = `
    <a href="#oquvchilar" class="muted small">← O'quvchilar</a>
    <section class="panel" style="margin-top:10px"><div class="who big">${avatarHTML(p)}<div><h2 style="margin:0">${esc(p.full_name || '—')}</h2>
      <div class="muted small">${esc(p.email)}${p.phone ? ' · ' + esc(p.phone) : ''}${p.telegram_username ? ' · @' + esc(p.telegram_username) : ''} · ro'yxatdan: ${fmtDate(p.created_at)}</div></div></div></section>

    <section class="panel" id="tgUser"><h3>Telegram</h3><div class="muted small">Yuklanmoqda…</div></section>
    <section class="panel"><div class="panel-head"><h3>Kirish huquqlari</h3><button class="btn btn-gold btn-sm" id="grant" type="button">+ Kurs berish</button></div>
      ${d.entitlements.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>Kurs</th><th>Manba</th><th>Muddat</th><th>Holat</th><th></th></tr></thead><tbody>
      ${d.entitlements.map((e) => `<tr><td>${esc(e.course_title)}</td><td>${esc(e.source)}${e.order ? ` · ${esc(e.order)}` : ''}</td>
        <td>${fmtDate(e.starts_at)} → ${e.expires_at ? fmtDate(e.expires_at) : 'doimiy'}</td>
        <td>${e.status === 'revoked' ? '<span class="badge red">yopilgan</span>' : e.active ? '<span class="badge">faol</span>' : '<span class="badge gray">muddati tugagan</span>'}</td>
        <td class="nowrap"><button class="btn btn-ghost btn-sm" data-ext="${e.id}">Uzaytirish</button>${e.status !== 'revoked' ? ` <button class="btn btn-danger btn-sm" data-rev="${e.id}">Yopish</button>` : ''}</td></tr>`).join('')}
      </tbody></table></div>` : '<div class="empty">Kirish huquqi yo\'q</div>'}</section>

    ${d.courses.map((cp) => `<section class="panel">
      <div class="panel-head"><div><h3>${esc(cp.course.title)}</h3><p class="sub">${cp.done}/${cp.total} bajarildi · ${cp.percent}% · keyingi qadam: <b>${esc(cp.action_label)}</b></p></div></div>
      <div class="tbl-wrap"><table class="tbl"><thead><tr><th>Element</th><th>Holat</th><th>Nega ochilmagan?</th><th></th></tr></thead><tbody>
      ${cp.items.map((i) => `<tr><td>${i.item_type === 'quiz' ? '✎ ' : ''}${esc(i.title)}<div class="muted small">${esc(i.module_title)}</div></td>
        <td>${esc(({ completed: 'tugatilgan', passed: 'o\'tilgan', in_progress: `davom etmoqda (${Math.floor((i.watched_sec || 0) * 100 / (i.duration_sec || 1))}%)`, available: 'ochiq', failed: 'o\'tmagan', locked: 'yopiq', preview: 'bepul' })[i.status] || i.status)}</td>
        <td class="small">${esc(i.lock_reason || '')}</td>
        <td class="nowrap">${i.item_type === 'lesson' ? (i.status === 'completed' ? `<button class="btn btn-ghost btn-sm" data-unmark="${i.item_id}">Bekor qilish</button>` : `<button class="btn btn-ghost btn-sm" data-mark="${i.item_id}">Tugatilgan deb belgilash</button>`) : ''}</td></tr>`).join('')}
      </tbody></table></div></section>`).join('')}

    <section class="panel"><h3>Test urinishlari</h3>${d.attempts.length ? `<div class="tbl-wrap"><table class="tbl"><thead><tr><th>Test</th><th>Natija</th><th>Sana</th><th>Versiya</th></tr></thead><tbody>
      ${d.attempts.map((a) => `<tr><td>${esc(a.quiz)}</td><td>${a.status === 'in_progress' ? 'davom etmoqda' : `${a.percent}% ${a.passed ? '<span class="badge">o\'tdi</span>' : '<span class="badge red">o\'tmadi</span>'}`}</td><td>${fmtDate(a.at, true)}</td><td>v${a.version}</td></tr>`).join('')}
      </tbody></table></div>` : '<div class="empty">Urinish yo\'q</div>'}</section>

    <section class="panel"><h3>Buyurtmalar</h3>${d.orders.length ? d.orders.map((o) => `<div class="list-row"><span><b>${esc(o.number)}</b> · ${esc(o.course)} · ${esc(o.amount_text)}</span>${badge(ORDER, o.status)}</div>`).join('') : '<div class="empty">Buyurtma yo\'q</div>'}</section>
    <section class="panel"><h3>O'zgarishlar jurnali</h3>${d.audit.length ? d.audit.map((a) => `<div class="list-row"><span><b>${esc(a.action)}</b> — ${esc(a.reason || '')} <span class="muted small">${esc(a.by || 'tizim')}</span></span><span class="muted small">${fmtDate(a.at, true)}</span></div>`).join('') : '<div class="empty">Yozuv yo\'q</div>'}</section>`;

  const reload = () => pageStudent(pane, uid);
  q('#grant', pane).onclick = async () => {
    const r = await askReason('Kurs berish', `<div class="grid2"><div class="field"><label>Kurs</label><select class="input" name="course">${state.courses.map((c) => `<option value="${c.id}">${esc(c.title)}</option>`).join('')}</select></div>
      <div class="field"><label>Kun <span class="muted">(bo'sh — doimiy)</span></label><input class="input" name="days" type="number" min="1"></div></div>
      <div class="field"><label>Turi</label><select class="input" name="source"><option value="gift">Sovg'a / stipendiya</option><option value="admin">Admin</option><option value="import">Ko'chirish</option></select></div>`);
    try { await rpc(client, 'admin_grant', { p_uid: uid, p_course: r.course, p_source: r.source, p_days: r.days ? Number(r.days) : null, p_reason: r.reason }); toast('Kurs berildi', 'ok'); reload(); }
    catch (e) { toast(serverMsg(e), 'err'); }
  };
  pane.querySelectorAll('[data-ext]').forEach((b) => (b.onclick = async () => {
    const r = await askReason('Kirishni uzaytirish', '<div class="field"><label>Necha kun? <span class="muted">(bo\'sh — doimiy)</span></label><input class="input" name="days" type="number" min="1" value="30"></div>');
    try { await rpc(client, 'admin_extend', { p_entitlement: b.dataset.ext, p_days: r.days ? Number(r.days) : null, p_reason: r.reason }); toast('Uzaytirildi', 'ok'); reload(); }
    catch (e) { toast(serverMsg(e), 'err'); }
  }));
  tgUserPanel(q('#tgUser', pane), uid);
  pane.querySelectorAll('[data-rev]').forEach((b) => (b.onclick = async () => {
    const r = await askReason('Kirishni yopish');
    try { await rpc(client, 'admin_revoke', { p_entitlement: b.dataset.rev, p_reason: r.reason }); toast('Yopildi', 'ok'); reload(); }
    catch (e) { toast(serverMsg(e), 'err'); }
  }));
  const mark = (val) => async (b) => {
    const r = await askReason(val ? 'Darsni tugatilgan deb belgilash' : 'Tugatilganni bekor qilish');
    try { await rpc(client, 'admin_set_lesson_complete', { p_uid: uid, p_lesson: b, p_complete: val, p_reason: r.reason }); toast('Saqlandi', 'ok'); reload(); }
    catch (e) { toast(serverMsg(e), 'err'); }
  };
  pane.querySelectorAll('[data-mark]').forEach((b) => (b.onclick = () => mark(true)(b.dataset.mark)));
  pane.querySelectorAll('[data-unmark]').forEach((b) => (b.onclick = () => mark(false)(b.dataset.unmark)));
}

// ================================================================== SOTUVLAR
async function pageSales(pane) {
  await loadCourses();
  pane.innerHTML = `
    <div id="att"></div>
    <div id="sum" class="stats"></div>
    <section class="panel" style="margin-top:22px">
      <div class="toolbar">
        <input class="input" id="oq" placeholder="Email yoki buyurtma raqami" style="max-width:240px">
        <select class="input" id="os" style="max-width:180px"><option value="">Barcha holatlar</option>${Object.entries(ORDER).map(([k, [v]]) => `<option value="${k}">${v}</option>`).join('')}</select>
        <select class="input" id="oc" style="max-width:200px"><option value="">Barcha kurslar</option>${state.courses.map((c) => `<option value="${c.id}">${esc(c.title)}</option>`).join('')}</select>
        <input class="input" type="date" id="of" style="max-width:160px" aria-label="Sanadan"><input class="input" type="date" id="ot" style="max-width:160px" aria-label="Sanagacha">
      </div>
      <div class="tbl-wrap"><table class="tbl"><thead><tr><th>Buyurtma</th><th>O'quvchi</th><th>Kurs</th><th>Summa</th><th>Holat</th><th>Sana</th></tr></thead><tbody id="obody"></tbody></table></div>
    </section>`;
  const f = () => ({ p_query: q('#oq', pane).value.trim() || null, p_status: q('#os', pane).value || null, p_course: q('#oc', pane).value || null, p_from: q('#of', pane).value || null, p_to: q('#ot', pane).value || null });
  const load = async () => {
    const p = f();
    const [rows, sum] = await Promise.all([rpc(client, 'admin_orders', p), rpc(client, 'admin_sales_summary', { p_from: p.p_from, p_to: p.p_to, p_course: p.p_course })]);
    q('#sum', pane).innerHTML = sum.length ? sum.map((s) => `
      <div class="stat"><b>${esc(s.net)}</b><span>Sof tushum (${esc(s.currency)}) · ${s.paid_count} ta to'lov</span></div>
      <div class="stat"><b>${esc(s.refunds)}</b><span>Qaytarilgan (${esc(s.currency)}) · ${s.refund_count} ta</span></div>`).join('')
      : '<div class="stat"><b>0</b><span>Haqiqiy tushum hali yo\'q (demo va admin xaridlari hisoblanmaydi)</span></div>';
    q('#obody', pane).innerHTML = rows.map((o) => `<tr class="click" data-o="${o.id}">
      <td><b>${esc(o.number)}</b>${o.is_test ? ' <span class="badge blue">test</span>' : ''}${o.attention && !o.attention_resolved ? ' <span class="badge red">e\'tibor</span>' : ''}</td>
      <td>${esc(o.full_name || '')}<div class="muted small">${esc(o.email)}</div></td><td>${esc(o.course_title)}${o.kind === 'renewal' ? ' <span class="muted small">uzaytirish</span>' : ''}</td>
      <td>${esc(o.amount_text)}</td><td>${badge(ORDER, o.status)}</td><td>${fmtDate(o.created_at, true)}</td></tr>`).join('') || '<tr><td colspan="6" class="muted center">Buyurtma yo\'q</td></tr>';
    pane.querySelectorAll('[data-o]').forEach((tr) => (tr.onclick = () => orderModal(rows.find((x) => x.id === tr.dataset.o), load)));
  };
  ['#os', '#oc', '#of', '#ot'].forEach((s) => (q(s, pane).onchange = load));
  let t; q('#oq', pane).oninput = () => { clearTimeout(t); t = setTimeout(load, 300); };
  await Promise.all([load(), drawAttention(q('#att', pane), load)]);
}

async function drawAttention(box, reloadOrders) {
  const a = await rpc(client, 'admin_attention');
  const total = a.orders.length + a.emails.length;
  box.innerHTML = `<section class="panel attention ${total ? 'has' : ''}">
    <div class="panel-head"><div><h3>E'tibor talab qiladi ${total ? `<span class="badge red">${total}</span>` : ''}</h3>
      <p class="sub">Faqat avtomatik hal bo'lmagan holatlar. Navbatdagi xatlar: ${a.queued_emails}.</p></div>
      <button class="btn btn-ghost btn-sm" id="runjobs" type="button">↻ Holatlarni qayta tekshirish</button></div>
    ${a.orders.map((o) => `<div class="att-row"><div><b>${esc(o.number)}</b> · ${esc(o.email)} · ${esc(o.course)} · ${esc(o.amount_text)}<div class="small">${esc(o.reason)}</div><div class="muted small">${fmtDate(o.at, true)}</div></div>
      <button class="btn btn-ghost btn-sm" data-res="${o.id}">Hal qilindi</button></div>`).join('')}
    ${a.emails.map((e) => `<div class="att-row"><div><b>Xat yuborilmadi</b> · ${esc(e.to)} · ${esc(e.subject)}<div class="small">${esc(e.error || '')} (${e.attempts} urinish)</div></div></div>`).join('')}
    ${!total ? '<p class="muted small">Hammasi joyida ✓</p>' : ''}
    <details style="margin-top:10px"><summary class="muted small">Fon vazifalari holati</summary>${a.jobs.map((j) => `<div class="list-row small"><span>${esc(j.name)}</span><span>oxirgi muvaffaqiyat: ${j.last_success_at ? fmtDate(j.last_success_at, true) : '—'}${j.last_error ? ` · <span class="bad">${esc(j.last_error)}</span>` : ''}</span></div>`).join('') || '<p class="muted small">Hali ishga tushmagan</p>'}</details>
  </section>`;
  box.querySelector('#runjobs').onclick = async () => { try { const r = await rpc(client, 'admin_run_jobs'); toast(`Tekshirildi: ${r.reconciled} ta to'lov tiklandi`, 'ok'); await drawAttention(box, reloadOrders); reloadOrders(); } catch (e) { toast(serverMsg(e), 'err'); } };
  box.querySelectorAll('[data-res]').forEach((b) => (b.onclick = async () => {
    const r = await askReason('Muammo hal qilindi');
    try { await rpc(client, 'admin_resolve_attention', { p_order: b.dataset.res, p_note: r.reason }); toast('Belgilandi', 'ok'); drawAttention(box, reloadOrders); } catch (e) { toast(serverMsg(e), 'err'); }
  }));
}

function orderModal(o, reload) {
  const { el, close } = openModal(`<h3>Buyurtma ${esc(o.number)}</h3>
    <dl class="kv">
      <dt>O'quvchi</dt><dd>${esc(o.full_name || '')} · ${esc(o.email)}</dd><dt>Kurs</dt><dd>${esc(o.course_title)} (${o.kind === 'renewal' ? 'uzaytirish' : 'xarid'})</dd>
      <dt>Summa</dt><dd>${esc(o.amount_text)}${o.refunded_minor ? ` · qaytarilgan: ${money(o.refunded_minor, o.currency)}` : ''}</dd>
      <dt>Holat</dt><dd>${badge(ORDER, o.status)}</dd><dt>Provayder</dt><dd>${esc(o.provider)}${o.provider_txn_id ? ' · ' + esc(o.provider_txn_id) : ''}</dd>
      <dt>Yaratilgan</dt><dd>${fmtDate(o.created_at, true)}</dd><dt>To'langan</dt><dd>${o.paid_at ? fmtDate(o.paid_at, true) : '—'}</dd>
      ${o.attention ? `<dt>E'tibor</dt><dd>${esc(o.attention)}</dd>` : ''}
    </dl>
    ${o.provider === 'test' && ['paid', 'partially_refunded'].includes(o.status) ? `<div class="notice info">Test provayderi: refund va nizoni simulyatsiya qilish (real provayderda bu provayder kabinetidan keladi).</div>
      <div class="row-gap"><button class="btn btn-danger btn-sm" data-tr="full">To'liq refund</button><button class="btn btn-ghost btn-sm" data-tr="partial">Qisman refund (10%)</button><button class="btn btn-ghost btn-sm" data-tr="dispute">Nizo (chargeback)</button></div>` : ''}`);
  el.querySelectorAll('[data-tr]').forEach((b) => (b.onclick = async () => {
    if (!confirm('Simulyatsiya qilinsinmi?')) return;
    try {
      const r = await rpc(client, 'admin_test_refund', { p_order: o.id, p_amount: b.dataset.tr === 'partial' ? Math.round(o.amount_minor * 0.1) : null, p_dispute: b.dataset.tr === 'dispute' });
      toast(`Natija: ${r}`, 'ok'); close(); reload(); route();
    } catch (e) { toast(serverMsg(e), 'err'); }
  }));
}

// ---------- Sozlamalar: Telegram bot
const VAULT_URL = 'https://supabase.com/dashboard/project/notnclejeygtfdvfjtql/integrations/vault/secrets';
async function tgSettings(el) {
  let t;
  try { t = await rpc(client, 'admin_tg_status'); } catch (e) { el.innerHTML = `<h3>Telegram bot</h3><div class="empty">${esc(serverMsg(e))}</div>`; return; }
  const alive = t.last_poll_at && Date.now() - new Date(t.last_poll_at) < 120000;
  const forums = t.chats.filter((c) => c.type === 'supergroup' && c.is_forum);
  const step = (ok, html) => `<li class="${ok ? 'ok' : ''}"><span>${ok ? '✅' : '⬜'}</span><div>${html}</div></li>`;
  el.innerHTML = `<h3>Telegram bot ${t.bot ? `<a class="link small" href="https://t.me/${esc(t.bot)}" target="_blank" rel="noopener">@${esc(t.bot)}</a>` : ''}
      ${t.token ? (alive && !t.last_error ? '<span class="badge">ishlayapti</span>' : `<span class="badge red">${t.last_error ? 'xato' : 'kutilmoqda'}</span>`) : '<span class="badge gray">ulanmagan</span>'}</h3>
    <ol class="tg-steps">
      ${step(t.token, `<b>Bot tokeni.</b> <a class="link" href="https://t.me/BotFather" target="_blank" rel="noopener">@BotFather</a> → /newbot → tokenni nusxalang → <a class="link" href="${VAULT_URL}" target="_blank" rel="noopener">Supabase Vault</a> → Add new secret, nomi: <code>telegram_bot_token</code>.`)}
      ${step(!!t.bot, '<b>Bot ishga tushdi.</b> Token qo\'yilgach 5–10 soniyada bot nomi shu yerda paydo bo\'ladi.')}
      ${step(t.chats.some((c) => c.type === 'channel'), '<b>Kurs kanali.</b> Yopiq kanal oching → Administratorlar → botni qo\'shing ("Foydalanuvchilarni taklif qilish" huquqi bilan).')}
      ${step(t.chats.some((c) => c.type !== 'channel' && !c.is_forum), '<b>O\'quvchilar guruhi.</b> Guruh oching → botni admin qiling. Keyin kurs → "Sozlamalar va narx" → Telegram bo\'limida kanal va guruhni tanlang.')}
      ${step(!!t.admin_chat_id, '<b>Yordam guruhi.</b> Alohida yopiq guruh oching → Sozlamalar → "Topics" (Mavzular)ni yoqing → botni admin qiling → pastda tanlang. Har bir o\'quvchiga alohida mavzu ochiladi.')}
    </ol>
    <div class="grid2">
      <div class="field"><label>Yordam guruhi (Topics yoqilgan)</label><select class="input" id="tgAdmin"><option value="">— tanlanmagan —</option>
        ${forums.map((c) => `<option value="${c.chat_id}" ${Number(c.chat_id) === Number(t.admin_chat_id) ? 'selected' : ''}>${esc(c.title)}</option>`).join('')}
        ${t.admin_chat_id && !forums.some((c) => Number(c.chat_id) === Number(t.admin_chat_id)) ? `<option value="${t.admin_chat_id}" selected>${t.admin_chat_id} (bot admin emas yoki Topics o'chiq!)</option>` : ''}
      </select><span class="hint">${forums.length ? '' : 'Ro\'yxat bo\'sh: guruhda Topics yoqilmagan yoki bot admin emas.'}</span></div>
      <div class="field"><label>Statistika</label><div class="small">Ulangan o'quvchilar: <b>${t.linked_users}</b> · Kanal/guruh a'zolari: <b>${t.members}</b> · Kutayotgan so'rovlar: <b>${t.pending}</b></div>
        <div class="small muted">Oxirgi aloqa: ${t.last_poll_at ? fmtDate(t.last_poll_at, true) : '—'}</div></div>
    </div>
    ${t.last_error ? `<p class="small bad">Xato: ${esc(t.last_error)}</p>` : ''}
    ${t.chats.length ? `<details class="mail"><summary class="small">Bot admin bo'lgan chatlar (${t.chats.length})</summary><ul class="small">${t.chats.map((c) => `<li>${c.type === 'channel' ? '📢' : c.is_forum ? '🗂' : '💬'} ${esc(c.title)} <span class="muted">${c.chat_id}${c.can_invite ? '' : ' · taklif huquqi yo\'q'}</span></li>`).join('')}</ul></details>` : ''}
    ${t.log.length ? `<details class="mail"><summary class="small">Oxirgi xatolar (${t.log.length})</summary><ul class="small">${t.log.map((l) => `<li><span class="muted">${fmtDate(l.at, true)} · ${esc(l.method)}</span> ${esc(l.detail)}</li>`).join('')}</ul></details>` : ''}
    ${t.token ? `<div class="field" style="margin-top:8px"><label>Chatni ID bo'yicha qo'shish <span class="muted">(bot admin bo'lsa-yu, ro'yxatda ko'rinmasa)</span></label>
      <div class="row-gap"><input class="input" id="tgAddId" placeholder="-100…" style="max-width:220px"><button class="btn btn-ghost btn-sm" id="tgAdd" type="button">Qo'shish</button></div>
      <span class="hint">ID'ni bilish uchun chatga <code>/id</code> deb yozing — bot javob beradi.</span></div>` : ''}
    <div class="row-gap" style="margin-top:10px"><button class="btn btn-ghost btn-sm" id="tgReload" type="button">Yangilash</button>
      ${t.token ? '<button class="btn btn-ghost btn-sm" id="tgReset" type="button">Botni qayta tanish (token almashtirilganda)</button>' : ''}</div>`;
  q('#tgAdmin', el).onchange = async (e) => {
    try { await rpc(client, 'admin_tg_set_admin_chat', { p_chat: e.target.value || null }); toast('Saqlandi', 'ok'); tgSettings(el); }
    catch (err) { toast(serverMsg(err), 'err'); }
  };
  q('#tgReload', el).onclick = () => tgSettings(el);
  const add = q('#tgAdd', el);
  if (add) add.onclick = async () => {
    const id = q('#tgAddId', el).value.trim();
    if (!/^-?\d{5,20}$/.test(id)) return toast('Chat ID noto\'g\'ri', 'err');
    try {
      const r = await rpc(client, 'admin_tg_add_chat', { p_chat: id });
      if (!r.ok) return toast('Telegram: ' + r.error, 'err');
      toast(`${r.title} qo'shildi (${r.bot_status})`, 'ok'); tgSettings(el);
    } catch (err) { toast(serverMsg(err), 'err'); }
  };
  const rs = q('#tgReset', el);
  if (rs) rs.onclick = async () => { try { await rpc(client, 'admin_tg_reset'); toast('Bot 10 soniyada qayta tanib olinadi', 'ok'); setTimeout(() => tgSettings(el), 8000); } catch (err) { toast(serverMsg(err), 'err'); } };
}

// ================================================================== SOZLAMALAR
async function pageSettings(pane) {
  const s = (await db(client.from('app_settings').select('*').eq('id', 1)))[0];
  const outbox = await db(client.from('email_outbox').select('to_email,subject,status,created_at,link,body,attempts,last_error').order('created_at', { ascending: false }).limit(30));
  pane.innerHTML = `
    <form class="panel" id="sf"><h3>Umumiy sozlamalar</h3>
      <div class="grid2">
        <div class="field"><label>Yordam havolasi</label><input class="input" name="support_url" value="${esc(s.support_url)}"></div>
        <div class="field"><label>Yordam emaili</label><input class="input" name="support_email" value="${esc(s.support_email)}"></div>
      </div>
      <div class="grid3">
        <div class="field"><label>To'lov rejimi</label><select class="input" name="payments_mode">
          <option value="off" ${s.payments_mode === 'off' ? 'selected' : ''}>O'chiq</option>
          <option value="test" ${s.payments_mode === 'test' ? 'selected' : ''}>Test (faqat demo kurslar va admin)</option>
          <option value="live" ${s.payments_mode === 'live' ? 'selected' : ''} ${s.live_provider ? '' : 'disabled'}>Real${s.live_provider ? ` (${esc(s.live_provider)})` : ' — provayder ulanmagan'}</option></select></div>
        <div class="field"><label>Darsni tugatish chegarasi, %</label><input class="input" name="completion_threshold" type="number" min="50" max="100" value="${s.completion_threshold}"></div>
        <div class="field"><label>Sayt manzili (xatlardagi havolalar)</label><input class="input" name="site_url" value="${esc(s.site_url)}"></div>
      </div>
      <h3 class="sec">Paylov to'lov tizimi</h3>
      <div class="grid2">
        <div class="field"><label>Paylov merchant ID (UUID)</label><input class="input" name="paylov_merchant_id" placeholder="xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx" value="${esc(s.paylov_merchant_id || '')}"></div>
        <div class="field"><label>Callback manzili (Paylov kabinetiga kiriting)</label><input class="input" readonly value="https://notnclejeygtfdvfjtql.supabase.co/functions/v1/paylov-webhook"></div>
      </div>
      <p class="sub">Merchant ID saqlangach "Real" rejim Paylov orqali ishlaydi. Bo'sh qoldirilsa Paylov o'chadi.</p>
      <h3 class="sec">Eslatmalar</h3>
      <div class="grid3">
        <label class="check"><input type="checkbox" name="reminders_enabled" ${s.reminders_enabled ? 'checked' : ''}> O'quv eslatmalari yoqilgan</label>
        <div class="field"><label>Faolsizlikdan keyin, kun</label><input class="input" name="inactivity_days" type="number" min="1" max="60" value="${s.inactivity_days}"></div>
        <div class="field"><label>Muddat tugashidan oldin, kun</label><input class="input" name="expiry_notice_days" type="number" min="1" max="60" value="${s.expiry_notice_days}"></div>
      </div>
      <button class="btn btn-gold" type="submit">Saqlash</button>
    </form>
    <section class="panel" id="tgPanel"><h3>Telegram bot</h3><div class="muted small">Yuklanmoqda…</div></section>
    <section class="panel"><h3>Oxirgi xatlar</h3>
      <p class="sub">Email xizmati ulanmaguncha xatlar navbatda turadi va ulangach yuboriladi (takrorlanmaydi).</p>
      ${outbox.map((m) => `<details class="mail"><summary><span class="badge ${m.status === 'sent' ? '' : m.status === 'failed' ? 'red' : 'gray'}">${esc(m.status)}</span> <b>${esc(m.subject)}</b> <span class="muted small">→ ${esc(m.to_email)} · ${fmtDate(m.created_at, true)}</span></summary>
        <p class="small">${esc(m.body)}</p>${m.link ? `<p class="small"><a class="link" href="${esc(m.link)}">${esc(m.link)}</a></p>` : ''}${m.last_error ? `<p class="small bad">${esc(m.last_error)}</p>` : ''}</details>`).join('') || '<div class="empty">Xat yo\'q</div>'}
    </section>`;
  tgSettings(q('#tgPanel', pane));
  q('#sf', pane).onsubmit = async (e) => {
    e.preventDefault(); const f = e.target;
    const pm = 'paylov_merchant_id' in s ? f.paylov_merchant_id.value.trim() : '';
    if (pm && !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(pm)) return toast('Paylov merchant ID UUID ko\'rinishida bo\'lishi kerak', 'err');
    const live_provider = !('paylov_merchant_id' in s) ? s.live_provider : pm ? 'paylov' : (s.live_provider === 'paylov' ? null : s.live_provider);
    const payments_mode = !live_provider && f.payments_mode.value === 'live' ? 'off' : f.payments_mode.value;
    try {
      await db(client.from('app_settings').update({
        ...('paylov_merchant_id' in s ? { paylov_merchant_id: pm || null, live_provider } : {}),
        support_url: f.support_url.value.trim() || null, support_email: f.support_email.value.trim() || null, payments_mode,
        completion_threshold: Number(f.completion_threshold.value), site_url: f.site_url.value.trim(), reminders_enabled: f.reminders_enabled.checked,
        inactivity_days: Number(f.inactivity_days.value), expiry_notice_days: Number(f.expiry_notice_days.value), updated_at: new Date().toISOString(),
      }).eq('id', 1));
      toast('Saqlandi', 'ok');
      if ((s.live_provider || null) !== live_provider) pageSettings(pane);
    } catch (err) { toast(serverMsg(err), 'err'); }
  };
}

// ------------------------------------------------------------------ start
(async () => {
  try {
    ctx = await requireUser();
    if (!ctx) return;
    client = ctx.client;
    renderHeader(ctx.profile, 'admin');
    if (ctx.profile.role !== 'admin') {
      root.innerHTML = '<div class="empty"><b>Bu sahifa faqat administrator uchun</b><br><br><a class="btn btn-ghost btn-sm" href="/kabinet/">← Kabinetga</a></div>';
      return;
    }
    window.addEventListener('hashchange', route);
    route();
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Admin panelni yuklab bo'lmadi</b>${esc(errText(e))}</div>`;
  }
})();
