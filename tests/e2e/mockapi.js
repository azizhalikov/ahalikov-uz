// TEST UCHUN: mini PostgREST + GoTrue + Storage emulyatori (lokal Postgres, haqiqiy RLS bilan).
const http = require('http');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { Pool } = require('pg');
const pool = new Pool({ host: process.env.PGHOST || '/tmp', port: Number(process.env.PGPORT || 55432), user: 'postgres', database: process.env.PGDATABASE || 'postgres', max: 20 });
const STORE = process.env.STORE || require('path').join(__dirname, 'storage');

const FK = {
  entitlements: { courses: ['course_id', 'courses'] },
  requal_applications: { profiles: ['user_id', 'profiles'] },
  waitlist: { courses: ['course_id', 'courses'], profiles: ['user_id', 'profiles'] },
  quizzes: { questions: ['__many__', 'questions', 'quiz_id'] },
};
const ident = (s) => { if (!/^[a-z_][a-z0-9_]*$/.test(s)) throw new Error('bad ident ' + s); return '"' + s + '"'; };

function parseSelect(sel, table) {
  const parts = []; let depth = 0, cur = '';
  for (const ch of sel || '*') { if (ch === '(') depth++; if (ch === ')') depth--; if (ch === ',' && depth === 0) { parts.push(cur.trim()); cur = ''; } else cur += ch; }
  if (cur.trim()) parts.push(cur.trim());
  return parts.map((p) => {
    if (p === '*') return 't.*';
    const m = p.match(/^([a-z_]+)\((.*)\)$/);
    if (m) {
      const spec = FK[table][m[1]];
      const cols = m[2].split(',').map((c) => ident(c.trim())).join(',');
      if (spec[0] === '__many__') {
        return `(select coalesce(json_agg(row_to_json(x)), '[]') from (select ${cols} from public.${ident(spec[1])} e where e.${ident(spec[2])} = t.id) x) as ${ident(m[1])}`;
      }
      return `(select row_to_json(x) from (select ${cols} from public.${ident(spec[1])} e where e.id = t.${ident(spec[0])}) x) as ${ident(m[1])}`;
    }
    return 't.' + ident(p);
  }).join(', ');
}

function filters(params, vals) {
  const w = [];
  for (const [k, v] of params) {
    if (['select', 'order', 'limit', 'offset', 'columns', 'on_conflict'].includes(k)) continue;
    const m = v.match(/^(eq|neq)\.(.*)$/);
    if (!m) throw new Error('unsupported filter ' + k + '=' + v);
    const val = m[2];
    vals.push(val === 'true' ? true : val === 'false' ? false : val);
    w.push(`t.${ident(k)} ${m[1] === 'eq' ? '=' : '<>'} $${vals.length}`);
  }
  return w.length ? ' where ' + w.join(' and ') : '';
}

function orderBy(params) {
  const o = params.get('order');
  if (!o) return '';
  return ' order by ' + o.split(',').map((p) => { const [c, dir, nulls] = p.split('.'); return `t.${ident(c)} ${dir === 'desc' ? 'desc' : 'asc'}${nulls === 'nullsfirst' ? ' nulls first' : nulls === 'nullslast' ? ' nulls last' : ''}`; }).join(', ');
}

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function claims(req) {
  const tok = (req.headers.authorization || '').replace(/^Bearer /, '');
  try { return JSON.parse(Buffer.from(tok.split('.')[1], 'base64url').toString()); } catch (_) { return { role: 'anon' }; }
}

async function withRole(req, fn, cl = claims(req)) {
  const c = await pool.connect();
  try {
    await c.query('begin');
    const role = cl.role === 'authenticated' ? 'authenticated' : 'anon';
    await c.query(`select set_config('request.jwt.claim.sub', $1, true), set_config('request.jwt.claims', $2, true)`, [cl.sub || '', JSON.stringify(cl)]);
    await c.query(`set local role ${role}`);
    const r = await fn(c);
    await c.query('commit');
    return r;
  } catch (e) { await c.query('rollback').catch(() => {}); throw e; } finally { c.release(); }
}

function pgErr(e) {
  const status = e.code === '42501' ? 403 : e.code === '23505' ? 409 : 400;
  return [status, { code: e.code, message: e.message, details: e.detail || null, hint: null }];
}

// ---------------------------------------------------------------- AUTH
const USERS = JSON.parse(process.env.USERS || '{}');      // id -> user
const PASSWORDS = {};                                      // email -> {id, password, confirmed}
function session(user) {
  const exp = Math.floor(Date.now() / 1000) + 3600 * 24;
  return { access_token: b64({ alg: 'HS256' }) + '.' + b64({ sub: user.id, role: 'authenticated', aud: 'authenticated', exp, email: user.email }) + '.sig',
           refresh_token: 'r-' + user.id, expires_in: 86400, expires_at: exp, token_type: 'bearer', user };
}
async function authRoute(req, res, u, body, send) {
  const cl = claims(req);
  const p = u.pathname;
  if (p === '/auth/v1/user' && (req.method === 'GET' || req.method === 'PUT')) return USERS[cl.sub] ? send(200, USERS[cl.sub]) : send(401, { message: 'invalid' });
  if (p === '/auth/v1/logout') return send(204);
  if (p === '/auth/v1/recover') return send(200, {});
  if (p === '/auth/v1/authorize') { res.writeHead(200, { 'Content-Type': 'text/html' }); return res.end('<h1>MOCK GOOGLE</h1>'); }
  if (p === '/auth/v1/signup') {
    const b = JSON.parse(body);
    if (PASSWORDS[b.email]) return send(422, { code: 422, error_code: 'user_already_exists', msg: 'User already registered' });
    const id = crypto.randomUUID();
    const user = { id, email: b.email, aud: 'authenticated', role: 'authenticated', user_metadata: b.data || {}, app_metadata: {}, identities: [{ id }], created_at: new Date().toISOString() };
    USERS[id] = user; PASSWORDS[b.email] = { id, password: b.password, confirmed: false };
    await pool.query('insert into auth.users (id, email, raw_user_meta_data) values ($1,$2,$3)', [id, b.email, b.data || {}]);
    return send(200, { ...user, confirmation_sent_at: new Date().toISOString() });
  }
  if (p === '/auth/v1/token' && u.searchParams.get('grant_type') === 'password') {
    const b = JSON.parse(body), rec = PASSWORDS[b.email];
    if (!rec || rec.password !== b.password) return send(400, { error: 'invalid_grant', error_code: 'invalid_credentials', error_description: 'Invalid login credentials', msg: 'Invalid login credentials' });
    if (!rec.confirmed) return send(400, { error: 'invalid_grant', error_code: 'email_not_confirmed', error_description: 'Email not confirmed', msg: 'Email not confirmed' });
    return send(200, session(USERS[rec.id]));
  }
  if (p === '/auth/v1/__confirm') { const rec = PASSWORDS[u.searchParams.get('email')]; if (rec) rec.confirmed = true; return send(200, { ok: !!rec }); }
  return send(404, { message: 'no' });
}

// ---------------------------------------------------------------- STORAGE
const TOKENS = new Map();
function multipartFile(buf, ctype) {
  const m = /boundary=(.+)$/.exec(ctype || '');
  if (!m) return buf;
  const boundary = Buffer.from('--' + m[1]);
  let pos = 0; const parts = [];
  while ((pos = buf.indexOf(boundary, pos)) !== -1) { parts.push(pos); pos += boundary.length; }
  for (let i = 0; i < parts.length - 1; i++) {
    const part = buf.slice(parts[i] + boundary.length + 2, parts[i + 1] - 2);
    const sep = part.indexOf('\r\n\r\n');
    const head = part.slice(0, sep).toString();
    if (/filename=/.test(head) || /name=""/.test(head)) return part.slice(sep + 4);
  }
  return buf;
}
function serveFile(req, res, file, cors) {
  if (!fs.existsSync(file)) { res.writeHead(404, cors); return res.end('not found'); }
  const size = fs.statSync(file).size;
  const type = file.endsWith('.mp4') ? 'video/mp4' : file.endsWith('.vtt') ? 'text/vtt' : file.endsWith('.pdf') ? 'application/pdf' : 'application/octet-stream';
  const range = req.headers.range;
  if (range) {
    const [s, e] = range.replace('bytes=', '').split('-');
    const start = parseInt(s, 10), end = e ? parseInt(e, 10) : size - 1;
    res.writeHead(206, { ...cors, 'Content-Type': type, 'Accept-Ranges': 'bytes', 'Content-Range': `bytes ${start}-${end}/${size}`, 'Content-Length': end - start + 1 });
    return fs.createReadStream(file, { start, end }).pipe(res);
  }
  res.writeHead(200, { ...cors, 'Content-Type': type, 'Content-Length': size, 'Accept-Ranges': 'bytes' });
  fs.createReadStream(file).pipe(res);
}
async function storageRoute(req, res, u, raw, send, cors) {
  let m;
  if ((m = u.pathname.match(/^\/storage\/v1\/object\/sign\/([a-z-]+)\/(.+)$/))) {
    const [, bucket, p] = m; const objPath = decodeURIComponent(p);
    if (req.method === 'POST') {
      const ok = await withRole(req, (c) => c.query('select public.can_access_object($1) ok', [objPath])).then((r) => r.rows[0].ok);
      if (bucket !== 'course-media' || !ok) return send(400, { statusCode: '404', error: 'not_found', message: 'Object not found' });
      const token = crypto.randomBytes(12).toString('hex');
      const { expiresIn } = JSON.parse(raw.toString() || '{}');
      TOKENS.set(token, { bucket, objPath, exp: Date.now() + (expiresIn || 60) * 1000 });
      return send(200, { signedURL: `/object/sign/${bucket}/${p}?token=${token}` });
    }
    const t = TOKENS.get(u.searchParams.get('token'));
    if (!t || t.objPath !== objPath || t.exp < Date.now()) return send(400, { statusCode: '400', error: 'InvalidJWT', message: 'invalid token' });
    return serveFile(req, res, path.join(STORE, bucket, objPath), cors);
  }
  if ((m = u.pathname.match(/^\/storage\/v1\/object\/public\/([a-z-]+)\/(.+)$/))) {
    return serveFile(req, res, path.join(STORE, m[1], decodeURIComponent(m[2])), cors);
  }
  if ((m = u.pathname.match(/^\/storage\/v1\/object\/([a-z-]+)\/(.+)$/)) && (req.method === 'POST' || req.method === 'PUT')) {
    const admin = await withRole(req, (c) => c.query('select public.is_admin() ok')).then((r) => r.rows[0].ok);
    if (!admin) return send(403, { statusCode: '403', error: 'Unauthorized', message: 'new row violates row-level security policy' });
    const file = path.join(STORE, m[1], decodeURIComponent(m[2]));
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, multipartFile(raw, req.headers['content-type']));
    return send(200, { Key: `${m[1]}/${m[2]}`, Id: crypto.randomUUID() });
  }
  return send(404, { message: 'no storage route' });
}

// ---------------------------------------------------------------- SERVER
const server = http.createServer(async (req, res) => {
  const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': '*', 'Access-Control-Allow-Methods': 'GET,POST,PATCH,DELETE,OPTIONS,PUT', 'Access-Control-Expose-Headers': '*' };
  if (req.method === 'OPTIONS') { res.writeHead(204, cors); return res.end(); }
  const u = new URL(req.url, 'http://x');
  const chunks = []; for await (const ch of req) chunks.push(ch);
  const raw = Buffer.concat(chunks); const body = raw.toString();
  const send = (st, obj) => { res.writeHead(st, { ...cors, 'Content-Type': 'application/json' }); res.end(obj === undefined ? '' : JSON.stringify(obj)); };
  try {
    if (u.pathname.startsWith('/auth/v1/')) return await authRoute(req, res, u, body, send);
    if (u.pathname.startsWith('/storage/v1/')) return await storageRoute(req, res, u, raw, send, cors);
    if (u.pathname === '/__jobs') { const r = await pool.query('select public.jobs_tick() j'); return send(200, r.rows[0].j); }
    const m = u.pathname.match(/^\/rest\/v1\/(rpc\/)?([a-z_]+)$/);
    if (!m) return send(404, { message: 'no route' });
    const p = u.searchParams;
    const single = (req.headers.accept || '').includes('vnd.pgrst.object');
    const prefer = req.headers.prefer || '';
    const returnRep = prefer.includes('return=representation');
    // jsonb parametrlar (p_items) bo'sh massiv bo'lsa ham JSON bo'lib ketishi kerak
const toPg = (v, k) => (v !== null && typeof v === 'object' && (k === 'p_items' || !(Array.isArray(v) && v.every((x) => typeof x !== 'object'))) ? JSON.stringify(v) : v);
    if (m[1]) {
      const args = body ? JSON.parse(body) : {};
      const keys = Object.keys(args);
      const r = await withRole(req, (c) => c.query(`select * from public.${ident(m[2])}(${keys.map((k, i) => `${ident(k)} => $${i + 1}`).join(',')})`, keys.map((k) => toPg(args[k], k))));
      if (r.fields.length === 1 && r.fields[0].name === m[2]) return send(200, r.rows[0][m[2]]);
      return send(200, r.rows);
    }
    const table = m[2]; const vals = []; let rows;
    if (req.method === 'GET') {
      let sql = `select ${parseSelect(p.get('select'), table)} from public.${ident(table)} t${filters(p, vals)}${orderBy(p)}`;
      if (p.get('limit')) sql += ` limit ${parseInt(p.get('limit'))}`;
      if (p.get('offset')) sql += ` offset ${parseInt(p.get('offset'))}`;
      rows = (await withRole(req, (c) => c.query(sql, vals))).rows;
    } else if (req.method === 'POST') {
      const data = JSON.parse(body); const arr = Array.isArray(data) ? data : [data];
      const cols = Object.keys(arr[0]);
      const vs = arr.map((r) => '(' + cols.map((cn) => { vals.push(toPg(r[cn])); return '$' + vals.length; }).join(',') + ')').join(',');
      let sql = `insert into public.${ident(table)} as t (${cols.map(ident).join(',')}) values ${vs}`;
      if (prefer.includes('resolution=merge-duplicates')) sql += ` on conflict (${p.get('on_conflict').split(',').map(ident).join(',')}) do update set ${cols.map((c) => `${ident(c)} = excluded.${ident(c)}`).join(',')}`;
      const r = (await withRole(req, (c) => c.query(sql + ' returning *', vals))).rows;
      if (!returnRep) return send(201);
      rows = r;
    } else if (req.method === 'PATCH') {
      const data = JSON.parse(body); const cols = Object.keys(data);
      const set = cols.map((c) => { vals.push(toPg(data[c])); return `${ident(c)} = $${vals.length}`; }).join(',');
      const r = (await withRole(req, (c) => c.query(`update public.${ident(table)} t set ${set}${filters(p, vals)} returning *`, vals))).rows;
      if (!returnRep) return send(204);
      rows = r;
    } else if (req.method === 'DELETE') {
      const r = (await withRole(req, (c) => c.query(`delete from public.${ident(table)} t${filters(p, vals)} returning *`, vals))).rows;
      if (!returnRep) return send(204);
      rows = r;
    }
    if (single) return rows.length === 1 ? send(200, rows[0]) : send(406, { code: 'PGRST116', message: 'JSON object requested, multiple (or no) rows returned' });
    return send(200, rows);
  } catch (e) {
    if (!e.code) console.error('MOCK ERROR', req.method, req.url, e.message);
    const [st, obj] = pgErr(e);
    return send(st, obj);
  }
});
server.listen(54321, () => console.log('mock on 54321'));
