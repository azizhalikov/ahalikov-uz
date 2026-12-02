// Bosh sahifa: kurs ma'lumotlari bazadan (course_catalog), tugmalar sessiya holatiga qarab.
// HTML ichidagi matnlar — JavaScript ishlamasa ham ko'rinadigan zaxira variant.
import { sb, isConfigured, esc, fmtDuration, toast } from './app.js';
import { itemHref } from './syllabus.js';

const FREE = 'optionlar-boshlovchilar-uchun';
const $ = (s, el = document) => el.querySelector(s);
const ICON_OK = '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M5 12l5 5L20 7"/></svg>';

function metaText(c) {
  if (!c.lessons) return `${c.modules} ta mavzu · darslar tayyorlanmoqda`;
  return [`${c.lessons} ta video`, c.quizzes ? `${c.quizzes} ta test` : '', fmtDuration(c.duration_sec)].filter(Boolean).join(' · ');
}

function hydrateCatalog(list) {
  const bySlug = Object.fromEntries(list.map((c) => [c.slug, c]));
  // Kurs kartochkalari
  document.querySelectorAll('.course[data-slug]').forEach((card) => {
    const c = bySlug[card.dataset.slug];
    if (!c) return;
    $('[data-c="title"]', card).textContent = c.title;
    if (c.level) $('[data-c="level"]', card).textContent = c.level;
    $('[data-c="meta"]', card).textContent = metaText(c);
  });
  // Birinchi ekrandagi bepul kurs dasturi
  const f = bySlug[FREE];
  const fc = $('.fc');
  if (!f || !fc) return;
  $('[data-c="title"]', fc).textContent = f.title;
  if (f.level) $('[data-c="level"]', fc).textContent = f.level;
  $('[data-c="lessons"]', fc).textContent = f.lessons;
  $('[data-c="quizzes"]', fc).textContent = f.quizzes;
  $('[data-c="duration"]', fc).textContent = fmtDuration(f.duration_sec);
  if (f.first_module) {
    $('[data-c="mod-title"]', fc).textContent = f.first_module.title;
    $('[data-c="mod-lessons"]', fc).innerHTML = (f.first_module.lessons || []).slice(0, 4).map((t) => `<li>${esc(t)}</li>`).join('');
  }
  const rest = f.modules - 1;
  $('[data-c="more"]', fc).textContent = rest > 0 ? `va yana ${rest} ta mavzu, har biri test bilan` : '';
}

function setSessionUI(client, user, dash, waitSet) {
  // Header
  const navCta = $('#navCta');
  navCta.href = '/kabinet/'; navCta.textContent = 'Kabinet';
  // Qayta ta'lim arizasi
  document.querySelectorAll('[data-requal]').forEach((a) => (a.href = '/profil/#qayta-talim'));

  // Davom ettirish: oxirgi faol kurs (server tartiblagan)
  const active = (dash?.courses || []).find((c) => ['lesson', 'quiz'].includes(c.action) && c.next);
  const free = (dash?.courses || []).find((c) => c.course.slug === FREE);
  $('#joinGuest').hidden = true;
  $('#joinUser').hidden = false;
  if (active) {
    const href = itemHref(active.course.slug, active.next);
    $('#joinEyebrow').textContent = active.course.title;
    $('#joinTitle').textContent = 'Darsingizni davom ettiring';
    $('#joinLead').textContent = active.next.title;
    const b = $('#joinUserBtn'); b.href = href; b.textContent = active.action_label || 'Darsni davom ettirish';
    if (active.course.slug === FREE) {
      const h = $('#heroPrimary'); h.href = href; h.firstChild.textContent = 'Darsni davom ettirish ';
    }
  } else {
    $('#joinEyebrow').textContent = 'Kabinet';
    $('#joinTitle').textContent = 'O\'qishni davom ettiring';
    $('#joinLead').textContent = 'Kurslaringiz va progressingiz kabinetda.';
  }
  if (free) {
    const cta = $(`.course[data-slug="${FREE}"] [data-c="cta"]`);
    if (cta) { cta.textContent = free.percent > 0 ? 'Davom ettirish' : 'Kursga kirish'; cta.href = `/kabinet/?kurs=${FREE}`; }
  }

  // "Ochilganda xabar berish" — mavjud waitlist funksiyasi
  document.querySelectorAll('[data-notify]').forEach((a) => {
    const id = a.dataset.id;
    if (!id) return;
    const done = () => { a.innerHTML = `${ICON_OK} Xabar beramiz`; a.setAttribute('aria-disabled', 'true'); a.removeAttribute('href'); a.classList.add('is-done'); };
    if (waitSet.has(id)) return done();
    a.setAttribute('role', 'button');
    a.addEventListener('click', async (e) => {
      e.preventDefault();
      if (a.classList.contains('is-done')) return;
      const { error } = await client.from('waitlist').insert({ user_id: user.id, course_id: id });
      if (error && error.code !== '23505') { toast('Saqlab bo\'lmadi. Qayta urinib ko\'ring.', 'err'); return; }
      done(); toast('Kurs ochilganda sizga xabar beramiz', 'ok');
    });
  });
}

(async () => {
  if (!isConfigured()) return;
  try {
    const client = await sb();
    const [{ data: list }, { data: { session } }] = await Promise.all([client.rpc('course_catalog'), client.auth.getSession()]);
    if (Array.isArray(list)) {
      hydrateCatalog(list);
      document.querySelectorAll('[data-notify]').forEach((a) => {
        const c = list.find((x) => x.slug === a.dataset.notify);
        if (c) a.dataset.id = c.id;
        if (!session) a.href = `/kirish/?next=${encodeURIComponent('/kurs/?c=' + a.dataset.notify)}`;
      });
    }
    if (!session) return;
    const [{ data: dash }, { data: wl }] = await Promise.all([
      client.rpc('my_dashboard'),
      client.from('waitlist').select('course_id').eq('user_id', session.user.id),
    ]);
    setSessionUI(client, session.user, dash, new Set((wl || []).map((w) => w.course_id)));
  } catch (e) {
    console.warn('home', e);   // zaxira HTML ko'rinib qoladi
  }
})();
