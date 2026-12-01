// Umumiy yordamchilar: Supabase klient, sessiya, header, toast.
import { SUPABASE_URL, SUPABASE_ANON_KEY, isConfigured } from './config.js';

export { isConfigured };

let client = null;
let clientPromise = null;

/** Supabase klienti (sozlanmagan bo'lsa — null). */
export function sb() {
  if (!isConfigured()) return Promise.resolve(null);
  if (client) return Promise.resolve(client);
  if (!clientPromise) {
    clientPromise = import('/assets/vendor/supabase-2.120.0.js').then(({ createClient }) => {
      client = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
        auth: { flowType: 'pkce', persistSession: true, autoRefreshToken: true, detectSessionInUrl: true },
      });
      return client;
    });
  }
  return clientPromise;
}

export const esc = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

/** Faqat sayt ichidagi yo'llarga qaytarish (open-redirect'dan himoya). */
export function safeNext(n, fallback = '/kabinet/') {
  if (typeof n !== 'string' || !n.startsWith('/') || n.startsWith('//') || n.includes('\\')) return fallback;
  if (n.startsWith('/kirish')) return fallback;
  return n;
}

export const firstName = (p) => (p?.full_name || p?.email || '').trim().split(/[\s@]/)[0] || 'do\'st';

export function initials(p) {
  const src = (p?.full_name || p?.email || '?').trim();
  const parts = src.split(/\s+/).filter(Boolean);
  return ((parts[0]?.[0] || '?') + (parts[1]?.[0] || '')).toUpperCase();
}

export function avatarHTML(p, cls = 'avatar') {
  const ini = esc(initials(p));
  if (p?.avatar_url && /^https:\/\//.test(p.avatar_url)) {
    return `<span class="${cls}" data-i="${ini}"><img src="${esc(p.avatar_url)}" alt="" referrerpolicy="no-referrer" loading="lazy" onerror="this.parentNode.textContent=this.parentNode.dataset.i"></span>`;
  }
  return `<span class="${cls}">${ini}</span>`;
}

export function fmtDate(d, withTime = false) {
  if (!d) return '—';
  const dt = new Date(d);
  const pad = (x) => String(x).padStart(2, '0');
  const s = `${pad(dt.getDate())}.${pad(dt.getMonth() + 1)}.${dt.getFullYear()}`;
  return withTime ? `${s} ${pad(dt.getHours())}:${pad(dt.getMinutes())}` : s;
}

let toastTimer;
export function toast(msg, type = '') {
  let el = document.getElementById('toast');
  if (!el) {
    el = document.createElement('div');
    el.id = 'toast';
    el.setAttribute('role', 'status');
    document.body.appendChild(el);
  }
  el.className = `toast ${type}`;
  el.textContent = msg;
  requestAnimationFrame(() => el.classList.add('show'));
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove('show'), 3200);
}

/** Supabase xatosini o'zbekcha tushunarli matnga aylantirish. */
export function errText(error) {
  const m = (error?.message || String(error || '')).toLowerCase();
  if (m.includes('failed to fetch') || m.includes('network')) return 'Internet bilan aloqa yo\'q. Qayta urinib ko\'ring.';
  if (m.includes('duplicate') || m.includes('unique')) return 'Bu allaqachon mavjud.';
  if (m.includes('jwt') || m.includes('auth')) return 'Sessiya tugagan. Qaytadan kiring.';
  if (m.includes('permission') || m.includes('row-level') || m.includes('forbidden')) return 'Bu amal uchun ruxsat yo\'q.';
  return 'Xatolik yuz berdi. Qayta urinib ko\'ring.';
}

/** Sessiya bo'lmasa — kirish sahifasiga. Foydalanuvchi va profilni qaytaradi. */
export async function requireUser() {
  const c = await sb();
  if (!c) {
    location.replace('/kirish/');
    return null;
  }
  const { data: { session } } = await c.auth.getSession();
  if (!session) {
    location.replace('/kirish/?next=' + encodeURIComponent(location.pathname + location.search + location.hash));
    return null;
  }
  const user = session.user;
  let { data: profile, error } = await c.from('profiles').select('*').eq('id', user.id).maybeSingle();
  if (error) throw error;
  if (!profile) {
    // trigger hali ishlamagan bo'lsa (juda kam holat) — metadata'dan vaqtinchalik profil
    const m = user.user_metadata || {};
    profile = { id: user.id, email: user.email, full_name: m.full_name || m.name || '', avatar_url: m.avatar_url || m.picture || '', role: 'student', is_former_student: false };
  }
  return { client: c, user, profile };
}

/** Sessiya bo'lsa — foydalanuvchi va profil, bo'lmasa user/profile = null (ochiq sahifalar uchun). */
export async function optionalUser() {
  const c = await sb();
  if (!c) return { client: null, user: null, profile: null };
  const { data: { session } } = await c.auth.getSession();
  if (!session) return { client: c, user: null, profile: null };
  const { data: profile } = await c.from('profiles').select('*').eq('id', session.user.id).maybeSingle();
  const m = session.user.user_metadata || {};
  return {
    client: c,
    user: session.user,
    profile: profile || { id: session.user.id, email: session.user.email, full_name: m.full_name || m.name || '', avatar_url: m.avatar_url || m.picture || '', role: 'student' },
  };
}

/** Kirmagan mehmon uchun header. */
export function renderGuestHeader(next) {
  const el = document.getElementById('appHeader');
  if (!el) return;
  el.innerHTML = `
    <div class="wrap">
      <a href="/" class="logo" aria-label="Bosh sahifa">
        <span class="logo-mark">AH</span>
        <span>Aziz Halikov<small>TA'LIM PLATFORMASI</small></span>
      </a>
      <nav class="app-nav">
        <a href="/" class="hide-sm">Bosh sahifa</a>
        <a href="/kirish/?next=${encodeURIComponent(safeNext(next))}" class="btn btn-gold btn-sm">Kirish</a>
      </nav>
    </div>`;
}

export async function signInWithGoogle(next) {
  const c = await sb();
  if (!c) throw new Error('not configured');
  const redirectTo = `${location.origin}/kirish/?next=${encodeURIComponent(safeNext(next))}`;
  const { error } = await c.auth.signInWithOAuth({ provider: 'google', options: { redirectTo } });
  if (error) throw error;
}

export async function signOut() {
  const c = await sb();
  try { await c?.auth.signOut(); } catch (_) { /* tarmoq xatosi bo'lsa ham lokal sessiya tozalanadi */ }
  location.href = '/';
}

/** Ichki sahifalar uchun header. active: 'kabinet' | 'admin' | 'kurs' */
export function renderHeader(profile, active = '') {
  const el = document.getElementById('appHeader');
  if (!el) return;
  const isAdmin = profile?.role === 'admin';
  el.innerHTML = `
    <div class="wrap">
      <a href="/" class="logo" aria-label="Bosh sahifa">
        <span class="logo-mark">AH</span>
        <span>Aziz Halikov<small>TA'LIM PLATFORMASI</small></span>
      </a>
      <nav class="app-nav">
        <a href="/" class="hide-sm">Bosh sahifa</a>
        <a href="/kabinet/" class="${active === 'kabinet' ? 'on' : ''}">Kabinet</a>
        ${isAdmin ? `<a href="/admin/" class="${active === 'admin' ? 'on' : ''}">Admin</a>` : ''}
        <span class="user-chip">${avatarHTML(profile)}<span class="nm">${esc(profile?.full_name || profile?.email || '')}</span></span>
        <button class="btn btn-ghost btn-sm" id="logoutBtn" type="button">Chiqish</button>
      </nav>
    </div>`;
  document.getElementById('logoutBtn').onclick = signOut;
}

/** YouTube / Vimeo / mp4 havolani xavfsiz embed HTML'ga aylantirish. */
export function videoEmbed(url) {
  if (!url) return '';
  let u;
  try { u = new URL(url); } catch (_) { return ''; }
  if (u.protocol !== 'https:') return '';
  const host = u.hostname.replace(/^www\.|^m\./, '');
  let id = null;
  if (host === 'youtu.be') id = u.pathname.slice(1).split('/')[0];
  else if (host === 'youtube.com' || host === 'youtube-nocookie.com') {
    if (u.pathname === '/watch') id = u.searchParams.get('v');
    else { const m = u.pathname.match(/^\/(embed|shorts|live)\/([^/?]+)/); if (m) id = m[2]; }
  }
  if (id && /^[\w-]{6,20}$/.test(id)) {
    return `<iframe src="https://www.youtube-nocookie.com/embed/${id}?rel=0&modestbranding=1" title="Dars videosi" allow="accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; web-share" allowfullscreen></iframe>`;
  }
  if (host === 'vimeo.com' || host === 'player.vimeo.com') {
    const m = u.pathname.match(/(\d{6,12})(?:\/([0-9a-f]{6,20}))?/);
    if (m) {
      const h = m[2] || u.searchParams.get('h');
      const q = h && /^[0-9a-f]+$/.test(h) ? `?h=${h}` : '';
      return `<iframe src="https://player.vimeo.com/video/${m[1]}${q}" title="Dars videosi" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen></iframe>`;
    }
  }
  if (/\.(mp4|webm|m3u8)$/i.test(u.pathname)) {
    return `<video src="${esc(u.href)}" controls playsinline controlslist="nodownload"></video>`;
  }
  return '';
}

/** Oddiy matnni paragraflarga (HTML'siz, xavfsiz). Havolalar bosiladigan bo'ladi. */
export function textToHTML(t) {
  if (!t) return '';
  return String(t)
    .split(/\n{2,}/)
    .map((para) => '<p>' + esc(para).replace(/\n/g, '<br>').replace(/(https:\/\/[^\s<]+)/g, '<a href="$1" target="_blank" rel="noopener" style="color:var(--gold)">$1</a>') + '</p>')
    .join('');
}

export const ICON_CHECK = '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12l5 5L20 7"/></svg>';
