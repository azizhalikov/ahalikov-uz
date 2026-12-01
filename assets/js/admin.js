import { requireUser, renderHeader, esc, avatarHTML, fmtDate, toast, errText } from './app.js';

const root = document.getElementById('root');
let ctx, client;
let tab = (location.hash.slice(1) || 'umumiy');
const data = { users: [], courses: [], apps: [], enrollCount: {}, stats: null };

const TABS = [
  ['umumiy', 'Umumiy'],
  ['foydalanuvchilar', 'Foydalanuvchilar'],
  ['arizalar', 'Qayta ta\'lim arizalari'],
  ['kurslar', 'Kurslar va darslar'],
];
const COURSE_STATUS = { draft: 'Qoralama (yashirin)', soon: 'Tez kunda', open: 'Ochiq', archived: 'Arxiv' };
const SOURCE = { admin: 'Admin', requal: 'Qayta ta\'lim', purchase: 'Sotib olgan', gift: 'Sovg\'a' };

// ---------- data ----------
async function loadAll() {
  const [stats, users, courses, apps, enr] = await Promise.all([
    client.rpc('admin_stats'),
    client.from('profiles').select('*').order('created_at', { ascending: false }).range(0, 4999),
    client.from('courses').select('*').order('sort'),
    client.from('requal_applications').select('*, profiles(full_name,email,avatar_url,phone,telegram_username)').order('created_at', { ascending: false }).range(0, 1999),
    client.from('enrollments').select('course_id').eq('status', 'active').range(0, 9999),
  ]);
  for (const r of [stats, users, courses, apps, enr]) if (r.error) throw r.error;
  data.stats = stats.data;
  data.users = users.data;
  data.courses = courses.data;
  data.apps = apps.data;
  data.enrollCount = {};
  for (const e of enr.data) data.enrollCount[e.course_id] = (data.enrollCount[e.course_id] || 0) + 1;
}

// ---------- shell ----------
function shell() {
  const newApps = data.apps.filter((a) => a.status === 'new').length;
  root.innerHTML = `
    <div style="display:flex;justify-content:space-between;align-items:flex-end;gap:1rem;flex-wrap:wrap;margin-bottom:22px">
      <div><span class="eyebrow">Boshqaruv paneli</span><h1 style="font-size:clamp(1.6rem,3vw,2.2rem);margin-top:.3rem">Admin</h1></div>
      <button class="btn btn-ghost btn-sm" id="reloadBtn" type="button">↻ Yangilash</button>
    </div>
    <div class="tabs" role="tablist">
      ${TABS.map(([k, v]) => `<button type="button" role="tab" data-tab="${k}" class="${tab === k ? 'on' : ''}">${v}${k === 'arizalar' && newApps ? `<span class="cnt">${newApps}</span>` : ''}</button>`).join('')}
    </div>
    <div id="pane"></div>`;
  root.querySelectorAll('[data-tab]').forEach((b) => (b.onclick = () => { tab = b.dataset.tab; history.replaceState(null, '', '#' + tab); shell(); }));
  document.getElementById('reloadBtn').onclick = refresh;
  ({ umumiy: paneOverview, foydalanuvchilar: paneUsers, arizalar: paneApps, kurslar: paneCourses }[tab] || paneOverview)();
}

async function refresh() {
  try {
    await loadAll();
    shell();
    toast('Yangilandi', 'ok');
  } catch (e) { toast(errText(e), 'err'); }
}

const pane = () => document.getElementById('pane');

// ---------- overview ----------
function paneOverview() {
  const s = data.stats || {};
  const wl = s.waitlist || {};
  pane().innerHTML = `
    <div class="stats">
      <div class="stat"><b>${s.users ?? 0}</b><span>Jami foydalanuvchilar</span></div>
      <div class="stat"><b>${s.users_today ?? 0}</b><span>Bugun qo'shilgan</span></div>
      <div class="stat"><b>${s.users_week ?? 0}</b><span>Oxirgi 7 kunda</span></div>
      <div class="stat"><b>${s.with_phone ?? 0}</b><span>Telefon qoldirgan</span></div>
      <div class="stat"><b style="color:var(--gold)">${s.requal_new ?? 0}</b><span>Yangi arizalar</span></div>
      <div class="stat"><b>${s.former ?? 0}</b><span>Tasdiqlangan sobiq o'quvchi</span></div>
      <div class="stat"><b>${s.enrollments ?? 0}</b><span>Faol kurs yozilishlari</span></div>
    </div>
    <div class="panel" style="margin-top:22px">
      <h2>Qiziqish — "Xabar berish" ro'yxati</h2>
      <p class="sub">Har bir yo'nalish ochilishini kutayotganlar soni.</p>
      <div class="tbl-wrap"><table class="tbl">
        <thead><tr><th>Kurs</th><th>Holat</th><th>Kutayotganlar</th><th>Yozilganlar</th></tr></thead>
        <tbody>${data.courses.map((c) => `<tr><td>${esc(c.title)}</td><td>${statusBadge(c.status)}</td><td>${wl[c.slug] ? `<button class="btn btn-ghost btn-sm" type="button" data-wlc="${c.id}"><b>${wl[c.slug]}</b> — ro'yxat</button>` : '0'}</td><td>${data.enrollCount[c.id] || 0}</td></tr>`).join('')}</tbody>
      </table></div>
    </div>`;
  pane().querySelectorAll('[data-wlc]').forEach((b) => (b.onclick = () => openWaitlist(b.dataset.wlc)));
}

async function openWaitlist(courseId) {
  const course = data.courses.find((c) => c.id === courseId);
  const { el, close } = openModal('<div class="loader"><div class="spin"></div></div>');
  const { data: rows, error } = await client.from('waitlist')
    .select('created_at, profiles(full_name,email,phone,telegram_username)')
    .eq('course_id', courseId).order('created_at', { ascending: false }).range(0, 4999);
  if (error) { close(); return toast(errText(error), 'err'); }
  const list = rows.map((r) => ({ ...(r.profiles || {}), created_at: r.created_at }));
  el.innerHTML = `
    <button class="x" type="button" aria-label="Yopish">×</button>
    <h3>${esc(course.title)}</h3>
    <p class="muted" style="font-size:.88rem;margin-bottom:14px">Ochilishini kutayotganlar: <b>${list.length}</b> ta</p>
    <div style="display:flex;gap:8px;flex-wrap:wrap;margin-bottom:12px">
      <button class="btn btn-gold btn-sm" id="copyEmails" type="button">📋 Emaillarni nusxalash</button>
      <button class="btn btn-ghost btn-sm" id="wlCsv" type="button">⬇ CSV</button>
    </div>
    ${list.map((u) => `<div class="list-row"><span><b>${esc(u.full_name || '—')}</b> <span class="muted" style="font-size:.84rem">${esc(u.email)}${u.phone ? ' · ' + esc(u.phone) : ''}${u.telegram_username ? ' · @' + esc(u.telegram_username) : ''}</span></span><span class="muted" style="font-size:.8rem;white-space:nowrap">${fmtDate(u.created_at)}</span></div>`).join('') || '<div class="empty">Hali hech kim yo\'q</div>'}`;
  el.querySelector('.x').onclick = close;
  el.querySelector('#copyEmails').onclick = async () => {
    const txt = list.map((u) => u.email).filter(Boolean).join(', ');
    try { await navigator.clipboard.writeText(txt); toast(`${list.length} ta email nusxalandi`, 'ok'); }
    catch (_) { toast('Nusxalab bo\'lmadi — CSV\'dan foydalaning', 'err'); }
  };
  el.querySelector('#wlCsv').onclick = () => downloadCSV(
    [['Ism', 'Email', 'Telefon', 'Telegram', 'Sana'], ...list.map((u) => [u.full_name, u.email, u.phone, u.telegram_username ? '@' + u.telegram_username : '', fmtDate(u.created_at, true)])],
    `kutayotganlar-${course.slug}`);
}

function statusBadge(st) {
  const cls = { open: '', soon: 'soon', draft: 'gray', archived: 'red' }[st] ?? 'gray';
  return `<span class="badge ${cls}">${esc(COURSE_STATUS[st] || st)}</span>`;
}

// ---------- users ----------
let userQuery = '';
function paneUsers() {
  pane().innerHTML = `
    <div class="toolbar">
      <input class="input" id="uq" placeholder="Qidirish: ism, email, telefon, telegram" value="${esc(userQuery)}">
      <span class="muted" id="ucount" style="font-size:.88rem"></span>
      <button class="btn btn-ghost btn-sm" id="csvBtn" type="button" style="margin-left:auto">⬇ CSV yuklab olish</button>
    </div>
    <div class="tbl-wrap"><table class="tbl">
      <thead><tr><th>Foydalanuvchi</th><th>Telefon</th><th>Telegram</th><th>Qo'shilgan</th><th>Belgilar</th></tr></thead>
      <tbody id="ubody"></tbody>
    </table></div>`;
  const q = document.getElementById('uq');
  q.oninput = () => { userQuery = q.value; drawUsers(); };
  document.getElementById('csvBtn').onclick = exportCSV;
  drawUsers();
}

function filteredUsers() {
  const q = userQuery.trim().toLowerCase();
  if (!q) return data.users;
  return data.users.filter((u) => [u.full_name, u.email, u.phone, u.telegram_username].some((v) => (v || '').toLowerCase().includes(q)));
}

function drawUsers() {
  const list = filteredUsers();
  document.getElementById('ucount').textContent = `${list.length} ta`;
  const body = document.getElementById('ubody');
  body.innerHTML = list.slice(0, 500).map((u) => `
    <tr class="click" data-u="${u.id}">
      <td><div class="who">${avatarHTML(u)}<div><b>${esc(u.full_name || '—')}</b><div class="muted" style="font-size:.8rem">${esc(u.email)}</div></div></div></td>
      <td>${esc(u.phone || '—')}</td>
      <td>${u.telegram_username ? `<a href="https://t.me/${encodeURIComponent(u.telegram_username)}" target="_blank" rel="noopener" style="color:var(--gold)" onclick="event.stopPropagation()">@${esc(u.telegram_username)}</a>` : '—'}</td>
      <td>${fmtDate(u.created_at)}</td>
      <td>${u.role === 'admin' ? '<span class="badge soon">admin</span> ' : ''}${u.is_former_student ? '<span class="badge">sobiq o\'quvchi</span>' : ''}</td>
    </tr>`).join('') || `<tr><td colspan="5" class="muted" style="text-align:center;padding:30px">Hech kim topilmadi</td></tr>`;
  body.querySelectorAll('[data-u]').forEach((tr) => (tr.onclick = () => openUser(tr.dataset.u)));
}

function exportCSV() {
  const rows = [['Ism', 'Email', 'Telefon', 'Telegram', 'Sobiq oquvchi', 'Rol', 'Qoshilgan']];
  for (const u of filteredUsers()) rows.push([u.full_name, u.email, u.phone, u.telegram_username ? '@' + u.telegram_username : '', u.is_former_student ? 'ha' : '', u.role, fmtDate(u.created_at, true)]);
  downloadCSV(rows, 'ahalikov-foydalanuvchilar');
}

function downloadCSV(rows, name) {
  const csv = rows.map((r) => r.map((v) => {
    let s = String(v ?? '');
    if (/^[=+\-@]/.test(s)) s = "'" + s; // Excel formula injection'dan himoya
    return '"' + s.replace(/"/g, '""') + '"';
  }).join(',')).join('\r\n');
  const blob = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `${name}-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

// ---------- modal ----------
function openModal(html) {
  const bg = document.createElement('div');
  bg.className = 'modal-bg';
  bg.innerHTML = `<div class="modal" role="dialog" aria-modal="true"><button class="x" type="button" aria-label="Yopish">×</button>${html}</div>`;
  const close = () => { bg.remove(); document.removeEventListener('keydown', onKey); };
  const onKey = (e) => { if (e.key === 'Escape') close(); };
  bg.addEventListener('mousedown', (e) => { if (e.target === bg) close(); });
  bg.querySelector('.x').onclick = close;
  document.addEventListener('keydown', onKey);
  document.body.appendChild(bg);
  return { el: bg.querySelector('.modal'), close };
}

async function openUser(id) {
  const u = data.users.find((x) => x.id === id);
  if (!u) return;
  const { el, close } = openModal(`<div class="loader"><div class="spin"></div></div>`);
  const [enr, apps] = await Promise.all([
    client.from('enrollments').select('*, courses(title,slug)').eq('user_id', id).order('created_at'),
    client.from('requal_applications').select('*').eq('user_id', id).order('created_at', { ascending: false }),
  ]);
  if (enr.error || apps.error) { close(); return toast(errText(enr.error || apps.error), 'err'); }

  const active = enr.data.filter((e) => e.status === 'active');
  const activeIds = new Set(active.map((e) => e.course_id));
  const available = data.courses.filter((c) => !activeIds.has(c.id) && c.status !== 'archived');

  const draw = () => {
    el.innerHTML = `
      <button class="x" type="button" aria-label="Yopish">×</button>
      <div style="display:flex;gap:14px;align-items:center">${avatarHTML(u)}<div><h3>${esc(u.full_name || 'Ismsiz')}</h3><div class="muted" style="font-size:.88rem">${esc(u.email)}</div></div></div>
      <dl class="kv">
        <dt>Telefon</dt><dd>${esc(u.phone || '—')}</dd>
        <dt>Telegram</dt><dd>${u.telegram_username ? '@' + esc(u.telegram_username) : '—'}</dd>
        <dt>Qo'shilgan</dt><dd>${fmtDate(u.created_at, true)}</dd>
        <dt>Rol</dt><dd>${u.role === 'admin' ? 'Administrator' : 'O\'quvchi'}</dd>
      </dl>
      <label class="check" style="margin-bottom:18px"><input type="checkbox" id="formerChk" ${u.is_former_student ? 'checked' : ''}> Tasdiqlangan sobiq o'quvchi (qayta ta'lim)</label>

      <h4 style="margin:6px 0 6px">Kurslari</h4>
      ${active.length ? active.map((e) => `<div class="list-row"><span>${esc(e.courses?.title)} <span class="badge gray">${esc(SOURCE[e.source] || e.source)}</span> <span class="muted" style="font-size:.8rem">${fmtDate(e.created_at)}</span></span><button class="btn btn-danger btn-sm" data-revoke="${e.id}" type="button">Olib tashlash</button></div>`).join('') : '<p class="muted" style="font-size:.9rem">Hozircha kurs yo\'q</p>'}

      ${available.length ? `
      <div class="row2" style="margin-top:14px">
        <select class="input" id="grantCourse">${available.map((c) => `<option value="${c.id}">${esc(c.title)}</option>`).join('')}</select>
        <select class="input" id="grantSource">${Object.entries(SOURCE).map(([k, v]) => `<option value="${k}" ${k === (u.is_former_student ? 'requal' : 'admin') ? 'selected' : ''}>${v}</option>`).join('')}</select>
      </div>
      <button class="btn btn-gold btn-sm" id="grantBtn" type="button" style="margin-top:10px">+ Kursga qo'shish</button>` : ''}

      ${apps.data.length ? `<h4 style="margin:22px 0 6px">Qayta ta'lim arizalari</h4>${apps.data.map((a) => `<div class="list-row"><span>${esc(a.previous_course)}${a.studied_when ? ' · ' + esc(a.studied_when) : ''}</span>${appBadge(a.status)}</div>`).join('')}` : ''}`;

    el.querySelector('.x').onclick = close;
    el.querySelector('#formerChk').onchange = async (e) => {
      const { error } = await client.from('profiles').update({ is_former_student: e.target.checked }).eq('id', id);
      if (error) { e.target.checked = !e.target.checked; return toast(errText(error), 'err'); }
      u.is_former_student = e.target.checked;
      toast('Saqlandi', 'ok');
      if (tab === 'foydalanuvchilar') drawUsers();
    };
    el.querySelectorAll('[data-revoke]').forEach((b) => (b.onclick = async () => {
      if (!confirm('Bu kursni foydalanuvchidan olib tashlaysizmi?')) return;
      b.disabled = true;
      const { error } = await client.from('enrollments').update({ status: 'revoked' }).eq('id', b.dataset.revoke);
      if (error) { b.disabled = false; return toast(errText(error), 'err'); }
      close(); toast('Olib tashlandi', 'ok'); await loadAll(); openUser(id);
    }));
    const gb = el.querySelector('#grantBtn');
    if (gb) gb.onclick = async () => {
      gb.disabled = true;
      const course_id = el.querySelector('#grantCourse').value;
      const source = el.querySelector('#grantSource').value;
      // ilgari olib tashlangan bo'lsa — qayta faollashtiramiz
      const { error } = await client.from('enrollments').upsert({ user_id: id, course_id, source, status: 'active' }, { onConflict: 'user_id,course_id' });
      if (error) { gb.disabled = false; return toast(errText(error), 'err'); }
      close(); toast('Kurs ochildi ✓', 'ok'); await loadAll(); openUser(id);
    };
  };
  draw();
}

function appBadge(st) {
  return { new: '<span class="badge soon">Yangi</span>', approved: '<span class="badge">Tasdiqlangan</span>', rejected: '<span class="badge red">Rad etilgan</span>' }[st] || '';
}

// ---------- requal applications ----------
let appFilter = 'new';
function paneApps() {
  const list = data.apps.filter((a) => appFilter === 'all' || a.status === appFilter);
  pane().innerHTML = `
    <div class="toolbar">
      ${[['new', 'Yangi'], ['approved', 'Tasdiqlangan'], ['rejected', 'Rad etilgan'], ['all', 'Hammasi']].map(([k, v]) => `<button type="button" class="btn btn-sm ${appFilter === k ? 'btn-gold' : 'btn-ghost'}" data-f="${k}">${v}</button>`).join('')}
    </div>
    ${list.length ? list.map(appCard).join('') : '<div class="empty">Bu bo\'limda ariza yo\'q</div>'}`;
  pane().querySelectorAll('[data-f]').forEach((b) => (b.onclick = () => { appFilter = b.dataset.f; paneApps(); }));
  pane().querySelectorAll('[data-approve],[data-reject]').forEach((b) => (b.onclick = () => decide(b)));
  pane().querySelectorAll('[data-open-user]').forEach((b) => (b.onclick = () => openUser(b.dataset.openUser)));
}

function appCard(a) {
  const p = a.profiles || {};
  return `
    <div class="panel" style="padding:20px">
      <div class="panel-head" style="margin-bottom:10px">
        <div class="who" style="display:flex;gap:12px;align-items:center">${avatarHTML(p)}<div><b>${esc(p.full_name || '—')}</b><div class="muted" style="font-size:.82rem">${esc(p.email)}${p.phone ? ' · ' + esc(p.phone) : ''}${p.telegram_username ? ' · @' + esc(p.telegram_username) : ''}</div></div></div>
        <div style="text-align:right">${appBadge(a.status)}<div class="muted" style="font-size:.8rem;margin-top:4px">${fmtDate(a.created_at, true)}</div></div>
      </div>
      <dl class="kv" style="margin:10px 0">
        <dt>Kurs</dt><dd><b>${esc(a.previous_course)}</b></dd>
        <dt>Qachon</dt><dd>${esc(a.studied_when || '—')}</dd>
        ${a.note ? `<dt>Izoh</dt><dd>${esc(a.note)}</dd>` : ''}
        ${a.admin_note ? `<dt>Admin izohi</dt><dd>${esc(a.admin_note)}</dd>` : ''}
      </dl>
      <div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">
        ${a.status === 'new' ? `
          <input class="input" data-note="${a.id}" placeholder="Izoh (rad etilsa foydalanuvchiga ko'rinadi)" style="flex:1 1 240px;max-width:420px">
          <button class="btn btn-ok btn-sm" type="button" data-approve="${a.id}">✓ Tasdiqlash</button>
          <button class="btn btn-danger btn-sm" type="button" data-reject="${a.id}">Rad etish</button>` : ''}
        <button class="btn btn-ghost btn-sm" type="button" data-open-user="${a.user_id}">Profil va kurslar →</button>
      </div>
    </div>`;
}

async function decide(b) {
  const id = b.dataset.approve || b.dataset.reject;
  const status = b.dataset.approve ? 'approved' : 'rejected';
  const note = pane().querySelector(`[data-note="${id}"]`)?.value.trim() || null;
  if (status === 'rejected' && !note && !confirm('Izohsiz rad etasizmi?')) return;
  b.disabled = true;
  const { error } = await client.from('requal_applications').update({ status, admin_note: note }).eq('id', id);
  if (error) { b.disabled = false; return toast(errText(error), 'err'); }
  toast(status === 'approved' ? 'Tasdiqlandi — foydalanuvchi "sobiq o\'quvchi" deb belgilandi' : 'Rad etildi', 'ok');
  await loadAll();
  shell();
}

// ---------- courses & lessons ----------
function paneCourses() {
  pane().innerHTML = `
    <div class="toolbar"><button class="btn btn-gold btn-sm" id="newCourse" type="button">+ Yangi kurs</button>
      <span class="muted" style="font-size:.85rem">"Qoralama" kurslar faqat adminga ko'rinadi. "Ochiq" bo'lsa — o'quvchilar kabinetida "Batafsil" tugmasi chiqadi.</span></div>
    <div class="tbl-wrap"><table class="tbl">
      <thead><tr><th>Kurs</th><th>Holat</th><th>Yozilganlar</th><th>Tartib</th><th></th></tr></thead>
      <tbody>${data.courses.map((c) => `
        <tr>
          <td><b>${esc(c.title)}</b><div class="muted" style="font-size:.8rem">${esc(c.level || '')} · /kurs/?c=${esc(c.slug)}</div></td>
          <td><select class="input" data-status="${c.id}" style="min-width:170px;padding:.5rem .8rem">${Object.entries(COURSE_STATUS).map(([k, v]) => `<option value="${k}" ${c.status === k ? 'selected' : ''}>${v}</option>`).join('')}</select></td>
          <td>${data.enrollCount[c.id] || 0}</td>
          <td>${c.sort}</td>
          <td style="white-space:nowrap"><button class="btn btn-ghost btn-sm" data-lessons="${c.id}" type="button">Darslar</button> <button class="btn btn-ghost btn-sm" data-edit="${c.id}" type="button">Tahrirlash</button></td>
        </tr>`).join('')}</tbody>
    </table></div>`;
  pane().querySelectorAll('[data-status]').forEach((s) => (s.onchange = async () => {
    const { error } = await client.from('courses').update({ status: s.value }).eq('id', s.dataset.status);
    if (error) return toast(errText(error), 'err');
    data.courses.find((c) => c.id === s.dataset.status).status = s.value;
    toast('Holat yangilandi', 'ok');
  }));
  pane().querySelectorAll('[data-lessons]').forEach((b) => (b.onclick = () => openLessons(b.dataset.lessons)));
  pane().querySelectorAll('[data-edit]').forEach((b) => (b.onclick = () => courseForm(data.courses.find((c) => c.id === b.dataset.edit))));
  document.getElementById('newCourse').onclick = () => courseForm(null);
}

function courseForm(c) {
  const { el, close } = openModal(`
    <h3>${c ? 'Kursni tahrirlash' : 'Yangi kurs'}</h3>
    <form id="cf" style="margin-top:16px">
      <div class="field"><label>Nomi</label><input class="input" name="title" required maxlength="140" value="${esc(c?.title)}"></div>
      <div class="field"><label>Slug (havola)</label><input class="input" name="slug" required pattern="[a-z0-9\\-]+" maxlength="80" value="${esc(c?.slug)}" placeholder="masalan: optionlar-asoslari"><span class="hint">Faqat kichik lotin harflari, raqam va "-"</span></div>
      <div class="row2">
        <div class="field"><label>Daraja</label><input class="input" name="level" maxlength="60" value="${esc(c?.level)}" placeholder="Boshlang'ich"></div>
        <div class="field"><label>Tartib raqami</label><input class="input" name="sort" type="number" value="${c?.sort ?? (data.courses.length + 1) * 10}"></div>
      </div>
      <div class="field"><label>Tavsif</label><textarea class="input" name="description" maxlength="600">${esc(c?.description)}</textarea></div>
      <div class="field"><label>Holat</label><select class="input" name="status">${Object.entries(COURSE_STATUS).map(([k, v]) => `<option value="${k}" ${(c?.status || 'draft') === k ? 'selected' : ''}>${v}</option>`).join('')}</select></div>
      <button class="btn btn-gold" type="submit">Saqlash</button>
    </form>`);
  if (!c) {
    const t = el.querySelector('[name=title]'), sl = el.querySelector('[name=slug]');
    t.oninput = () => { if (!sl.dataset.touched) sl.value = slugify(t.value); };
    sl.oninput = () => { sl.dataset.touched = '1'; };
  }
  el.querySelector('#cf').onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    const row = { title: fd.get('title').trim(), slug: fd.get('slug').trim(), level: fd.get('level').trim() || null, sort: Number(fd.get('sort')) || 0, description: fd.get('description').trim() || null, status: fd.get('status') };
    const q = c ? client.from('courses').update(row).eq('id', c.id) : client.from('courses').insert(row);
    const { error } = await q;
    if (error) return toast(error.code === '23505' ? 'Bu slug band' : errText(error), 'err');
    close(); toast('Saqlandi', 'ok'); await loadAll(); shell();
  };
}

function slugify(s) {
  return s.toLowerCase()
    .replace(/[ʻʼ'’`]/g, '')          // o'zbekcha tutuq belgilari: o'quv → oquv
    .replace(/[^a-z0-9\s-]/g, '')
    .trim().replace(/\s+/g, '-').replace(/-+/g, '-').slice(0, 80);
}

async function openLessons(courseId) {
  const course = data.courses.find((c) => c.id === courseId);
  const { el, close } = openModal('<div class="loader"><div class="spin"></div></div>');
  const { data: lessons, error } = await client.from('lessons').select('*').eq('course_id', courseId).order('position').order('created_at');
  if (error) { close(); return toast(errText(error), 'err'); }
  el.innerHTML = `
    <button class="x" type="button" aria-label="Yopish">×</button>
    <h3>${esc(course.title)} — darslar</h3>
    <p class="muted" style="font-size:.88rem;margin-bottom:14px">Video: YouTube (unlisted), Vimeo yoki mp4 havola. "Bepul" darslarni kursga yozilmaganlar ham ko'radi.</p>
    ${lessons.length ? lessons.map((l) => `
      <div class="list-row">
        <span><span class="muted">${l.position}.</span> ${l.module ? `<span class="muted">${esc(l.module)} ·</span> ` : ''}${esc(l.title)}
          ${l.published ? '' : '<span class="badge gray">qoralama</span>'} ${l.is_preview ? '<span class="badge blue">bepul</span>' : ''} ${l.video_url ? '🎬' : ''}</span>
        <span style="white-space:nowrap"><button class="btn btn-ghost btn-sm" data-le="${l.id}" type="button">Tahrir</button> <button class="btn btn-danger btn-sm" data-ld="${l.id}" type="button">×</button></span>
      </div>`).join('') : '<div class="empty">Hali dars yo\'q</div>'}
    <button class="btn btn-gold btn-sm" id="addLesson" type="button" style="margin-top:16px">+ Yangi dars</button>`;
  el.querySelector('.x').onclick = close;
  el.querySelector('#addLesson').onclick = () => { close(); lessonForm(course, null, lessons); };
  el.querySelectorAll('[data-le]').forEach((b) => (b.onclick = () => { close(); lessonForm(course, lessons.find((l) => l.id === b.dataset.le), lessons); }));
  el.querySelectorAll('[data-ld]').forEach((b) => (b.onclick = async () => {
    if (!confirm('Darsni o\'chirasizmi? O\'quvchilar progressi ham o\'chadi.')) return;
    const { error: err } = await client.from('lessons').delete().eq('id', b.dataset.ld);
    if (err) return toast(errText(err), 'err');
    close(); toast('O\'chirildi', 'ok'); openLessons(courseId);
  }));
}

function lessonForm(course, l, lessons) {
  const nextPos = (lessons.reduce((m, x) => Math.max(m, x.position), 0) || 0) + 1;
  const lastModule = lessons.length ? lessons[lessons.length - 1].module : '';
  const { el, close } = openModal(`
    <h3>${l ? 'Darsni tahrirlash' : 'Yangi dars'}</h3>
    <p class="muted" style="font-size:.86rem">${esc(course.title)}</p>
    <form id="lf" style="margin-top:16px">
      <div class="field"><label>Dars nomi</label><input class="input" name="title" required maxlength="200" value="${esc(l?.title)}"></div>
      <div class="row2">
        <div class="field"><label>Bo'lim (modul)</label><input class="input" name="module" maxlength="120" value="${esc(l ? l.module : lastModule)}" placeholder="1-modul: Asoslar"></div>
        <div class="field"><label>Tartib raqami</label><input class="input" name="position" type="number" value="${l?.position ?? nextPos}"></div>
      </div>
      <div class="row2">
        <div class="field"><label>Video havola</label><input class="input" name="video_url" type="url" value="${esc(l?.video_url)}" placeholder="https://youtu.be/..."></div>
        <div class="field"><label>Davomiyligi (daqiqa)</label><input class="input" name="duration_min" type="number" min="0" value="${l?.duration_min ?? ''}"></div>
      </div>
      <div class="field"><label>Matn / konspekt</label><textarea class="input" name="body" style="min-height:160px">${esc(l?.body)}</textarea><span class="hint">Oddiy matn. Bo'sh qator — yangi paragraf. https:// havolalar bosiladigan bo'ladi.</span></div>
      <div style="display:flex;gap:20px;flex-wrap:wrap;margin:6px 0 18px">
        <label class="check"><input type="checkbox" name="published" ${l ? (l.published ? 'checked' : '') : 'checked'}> Chop etilgan</label>
        <label class="check"><input type="checkbox" name="is_preview" ${l?.is_preview ? 'checked' : ''}> Bepul (hamma uchun ochiq)</label>
      </div>
      <div style="display:flex;gap:10px"><button class="btn btn-gold" type="submit">Saqlash</button><button class="btn btn-ghost" type="button" id="backBtn">← Darslar ro'yxati</button></div>
    </form>`);
  el.querySelector('#backBtn').onclick = () => { close(); openLessons(course.id); };
  el.querySelector('#lf').onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target);
    const dur = fd.get('duration_min');
    const row = {
      course_id: course.id,
      title: fd.get('title').trim(),
      module: fd.get('module').trim() || null,
      position: Number(fd.get('position')) || 0,
      video_url: fd.get('video_url').trim() || null,
      duration_min: dur === '' ? null : Math.max(0, Number(dur) || 0),
      body: fd.get('body').trim() || null,
      published: fd.get('published') === 'on',
      is_preview: fd.get('is_preview') === 'on',
    };
    const q = l ? client.from('lessons').update(row).eq('id', l.id) : client.from('lessons').insert(row);
    const { error } = await q;
    if (error) return toast(errText(error), 'err');
    close(); toast('Dars saqlandi ✓', 'ok'); openLessons(course.id);
  };
}

// ---------- start ----------
(async () => {
  try {
    ctx = await requireUser();
    if (!ctx) return;
    client = ctx.client;
    renderHeader(ctx.profile, 'admin');
    if (ctx.profile.role !== 'admin') {
      root.innerHTML = `<div class="empty"><b>Bu sahifa faqat administrator uchun</b>Sizda ruxsat yo'q.<br><br><a class="btn btn-ghost btn-sm" href="/kabinet/">← Kabinetga qaytish</a></div>`;
      return;
    }
    if (!TABS.some(([k]) => k === tab)) tab = 'umumiy';
    await loadAll();
    shell();
  } catch (e) {
    console.error(e);
    root.innerHTML = `<div class="empty"><b>Admin panelni yuklab bo'lmadi</b>${esc(errText(e))}<br><br><button class="btn btn-ghost btn-sm" onclick="location.reload()">Qayta yuklash</button></div>`;
  }
})();
