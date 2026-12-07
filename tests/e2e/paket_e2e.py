"""Paketlar + AI Ustoz — brauzer sinovi (lokal Postgres + mockapi.js, haqiqiy Chrome). Tayyorlov: README.md, 3-bo'lim."""
import json, base64, time, re, subprocess, os
from playwright.sync_api import sync_playwright

BASE, API = 'http://localhost:8080', 'http://localhost:54321'
CONFIG = "export const SUPABASE_URL='http://localhost:54321'; export const SUPABASE_ANON_KEY='anon-test'; export const isConfigured=()=>true;"
ALI = ('b0000000-0000-0000-0000-0000000000a1', 'ali@test.uz', {'full_name': 'Ali Valiyev'})
GULI = ('b0000000-0000-0000-0000-0000000000a3', 'guli@test.uz', {'full_name': 'Guli Karimova'})
SHOTS = 'build/shots'
os.makedirs(SHOTS, exist_ok=True)
problems, passed = [], []

def sql(q):
    return subprocess.run(['psql', '-h', os.environ.get('PGHOST', '/tmp'), '-p', os.environ.get('PGPORT', '55432'), '-U', 'postgres', '-d', os.environ.get('PGDATABASE', 't'), '-qtAc', q], capture_output=True, text=True).stdout.strip()
def b64(d): return base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip('=')
def session_for(uid, email, meta):
    exp = int(time.time()) + 86400
    tok = b64({'alg': 'HS256'}) + '.' + b64({'sub': uid, 'role': 'authenticated', 'aud': 'authenticated', 'exp': exp, 'email': email}) + '.sig'
    return json.dumps({'access_token': tok, 'refresh_token': 'r', 'expires_in': 86400, 'expires_at': exp, 'token_type': 'bearer',
                       'user': {'id': uid, 'email': email, 'aud': 'authenticated', 'role': 'authenticated', 'user_metadata': meta, 'app_metadata': {}}})
def check(cond, name):
    (passed if cond else problems).append(name); print(('  OK   ' if cond else '  FAIL ') + name, flush=True)

def ctx_for(b, user, mobile=False):
    c = b.new_context(bypass_csp=True, viewport={'width': 390, 'height': 844} if mobile else {'width': 1360, 'height': 900}, is_mobile=mobile, has_touch=mobile)
    c.route('**/assets/js/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript', body=CONFIG))
    c.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.fulfill(status=200, body=''))
    c.add_init_script("if (location.origin === 'http://localhost:8080' && !sessionStorage.getItem('inj')) { sessionStorage.setItem('inj','1'); localStorage.setItem('sb-localhost-auth-token', " + json.dumps(session_for(*user)) + "); }")
    return c
def watch(page, tag):
    page.on('console', lambda m: (m.type == 'error' and 'Failed to load resource' not in m.text) and (problems.append(f'[{tag}] console: {m.text}'), print(f'  CONSOLE [{tag}]', m.text)))
    page.on('pageerror', lambda e: (problems.append(f'[{tag}] pageerror: {e}'), print(f'  PAGEERROR [{tag}]', e)))
def text(page): return page.inner_text('body')
def ask(page, q):
    if page.is_hidden('#drawer'): page.click('.fab')
    n = page.locator('.msg.user').count()
    page.fill('#q', q); page.click('#ask button.primary')
    try: page.wait_for_function('n => document.querySelectorAll(".msg.user").length > n && document.querySelector("#msgs").lastElementChild.classList.contains("ustoz")', arg=n, timeout=15000)
    except Exception:
        page.screenshot(path=f'{SHOTS}/xato-ask.png'); print('  DRAWER:', page.inner_text('#drawer')[:500]); raise
    return page.locator('.msg.ustoz').last.inner_text()

with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox'])

    print('1. Paketsiz o\'quvchi: /ustoz/ yopiq, paketlar taklif qilinadi')
    c = ctx_for(b, GULI); pg = c.new_page(); watch(pg, 'guli')
    pg.goto(f'{BASE}/ustoz/'); pg.wait_for_selector('.pk-grid')
    t = text(pg)
    check('Paket 1: AX tizim' in t and 'Paket 2: AX + Stocks + Options' in t, 'Paketsiz — AI Ustoz yopiq, ikki paket ko\'rsatildi')
    pg.screenshot(path=f'{SHOTS}/1-ustoz-yopiq.png', full_page=True); c.close()

    print('2. Ali: Paket 1 sahifasi → test to\'lovi → kabinet → AI Ustoz')
    c = ctx_for(b, ALI); pg = c.new_page(); watch(pg, 'ali')
    pg.goto(f'{BASE}/kurs/?c=paket-ax'); pg.wait_for_selector('.buy-card')
    t = text(pg)
    check('Paket tarkibi' in t and 'AX tizimi' in t and 'AI Ustoz' in t and '3 000 000 so\'m' in t, 'Paket 1 sahifasi: tarkib, AI Ustoz, shartli narx')
    check('Dars dasturi' not in t, 'Paket sahifasida bo\'sh «Dars dasturi» yo\'q')
    pg.screenshot(path=f'{SHOTS}/2-paket1-sahifa.png', full_page=True)
    pg.click('.buy-card [data-cta="buy"]'); pg.wait_for_url(re.compile(r'/tolov/test/'))
    pg.click('text=/To.lash|Muvaffaqiyatli/i') if pg.locator('text=/To.lash|Muvaffaqiyatli/i').count() else None
    order = pg.url.split('order=')[1].split('&')[0]
    if sql(f"select status from orders where id='{order}'") != 'paid':
        pg.evaluate("""async (o) => { const m = await import('/assets/js/app.js'); const c = await m.sb(); await c.rpc('test_provider_pay', { p_order: o, p_outcome: 'success' }); }""", order)
    check(sql(f"select status from orders where id='{order}'") == 'paid', 'Test to\'lovi o\'tdi')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.ustoz-panel')
    t = text(pg)
    check('ai ustozni ochish' in t.lower() and 'ax tizimi' in t.lower(), 'Kabinet: paketdagi kurs va AI Ustoz bloki')
    pg.screenshot(path=f'{SHOTS}/3-kabinet-paket1.png', full_page=True)
    pg.click('text=AI Ustozni ochish'); pg.wait_for_url(re.compile(r'/ustoz/'))
    pg.wait_for_selector('#onb')
    check(pg.locator('input[name=direction]').count() == 0, 'Onboarding: Paket 1 da yo\'nalish so\'ralmaydi (faqat AX)')
    pg.click('#onb button[type=submit]'); pg.wait_for_selector('.top')
    t = text(pg)
    check('AX Replay' in t and 'Hisobim' in t and 'Jurnal' in t, 'Bugun: AX Replay, Jurnal, Hisobim ochiq')
    pg.screenshot(path=f'{SHOTS}/4-ustoz-bugun-paket1.png', full_page=True)
    a = ask(pg, "AX da stopni qayerga qo'yaman?")
    check('Darsda ko\'rish' in a and 'Manba topilmadi' not in a, 'Ali AX savoli: dars manbasi bilan javob')
    a = ask(pg, 'Portfelda stress testni qanday qilaman?')
    check('Stress-test' not in a or 'Manba topilmadi' in a, 'Ali Options/options.uz savoli: Paket 1 da javob yo\'q (ruxsat yo\'q)')
    pg.screenshot(path=f'{SHOTS}/5-ustoz-savol-paket1.png')
    pg.goto(f'{BASE}/ustoz/#/opsion'); pg.wait_for_timeout(800)
    check('Opsion laboratoriyasi' not in pg.inner_text('.main') or 'AX Replay' in pg.inner_text('.main'), 'Opsion laboratoriyasi Paket 1 da yopiq')
    time.sleep(1)
    check(sql("select count(*) from ustoz_usage where user_id='%s'" % ALI[0]) == '2' and sql("select count(*) from ustoz_queue where user_id='%s'" % ALI[0]) == '1',
          'Savollar jurnalga yozildi, javobsizi muallif navbatiga tushdi')
    js_src = open('../../ustoz/ustoz.js').read()
    check('Bull call spread: pastroq strike' not in js_src, 'ustoz.js ichida Options darslari matni yo\'q (faqat bazadan, ruxsat bo\'yicha)')

    print('3. Ali: Replay qarori bazaga yoziladi')
    pg.goto(f'{BASE}/ustoz/#/bugun'); pg.wait_for_selector('a[href^="#/replay/"]')
    pg.click('a[href^="#/replay/"]'); pg.wait_for_selector('#saveDec', timeout=10000)
    pg.click('label:has-text("O\'tkazib yuboraman")')
    pg.fill('#f-reason', 'Seriya hali tugamagan, setup yo\'q')
    pg.click('#saveDec'); pg.wait_for_timeout(3000)
    check(int(sql("select count(*) from ustoz_decisions where user_id='%s'" % ALI[0]) or 0) >= 1, 'Replay qarori ustoz_decisions jadvaliga yozildi')
    pg.screenshot(path=f'{SHOTS}/6-replay-natija.png', full_page=True)

    print('4. Ali: Paket 2 ga o\'tish (farqini to\'lab)')
    pg.goto(f'{BASE}/kurs/?c=paket-ax-stocks-options'); pg.wait_for_selector('.buy-card')
    t = text(pg)
    check("dan o'tish — 3 000 000 so'm" in t, 'Paket 2 sahifasi: o\'tish tugmasi farq narxi bilan')
    pg.screenshot(path=f'{SHOTS}/7-paket2-otish.png', full_page=True)
    pg.click('[data-cta="upgrade"]'); pg.wait_for_url(re.compile(r'/tolov/test/'))
    order = pg.url.split('order=')[1].split('&')[0]
    check(sql(f"select amount_minor from orders where id='{order}'") == '300000000', 'O\'tish buyurtmasi: 3 000 000 so\'m')
    if sql(f"select status from orders where id='{order}'") != 'paid':
        pg.evaluate("""async (o) => { const m = await import('/assets/js/app.js'); const c = await m.sb(); await c.rpc('test_provider_pay', { p_order: o, p_outcome: 'success' }); }""", order)
    pg.goto(f'{BASE}/ustoz/'); pg.wait_for_selector('.top')
    a = ask(pg, 'Portfelda stress testni qanday qilaman?')
    check('Darsda ko\'rish' in a and 'Manba topilmadi' not in a, 'Paket 2 dan keyin: options.uz savoliga dars manbasi bilan javob')
    pg.screenshot(path=f'{SHOTS}/8-ustoz-savol-paket2.png')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.ustoz-panel')
    check('Options' in pg.inner_text('.ustoz-panel'), 'Kabinet: AI Ustoz endi AX, Stocks va Options bo\'yicha')
    c.close()

    print('5. Telefon ko\'rinishi')
    c = ctx_for(b, ALI, mobile=True); pg = c.new_page(); watch(pg, 'mobil')
    pg.goto(f'{BASE}/ustoz/'); pg.wait_for_selector('#onb')
    check(pg.locator('input[name=direction]').count() == 3, 'Paket 2: onboardingda yo\'nalish tanlanadi (AX / Opsion / ikkalasi)')
    pg.screenshot(path=f'{SHOTS}/9-ustoz-telefon-onboarding.png', full_page=True)
    pg.click('#onb button[type=submit]'); pg.wait_for_selector('.top')
    pg.screenshot(path=f'{SHOTS}/10-ustoz-telefon-bugun.png', full_page=True)
    check(pg.evaluate('Math.max(document.documentElement.scrollWidth, document.body.scrollWidth) <= window.innerWidth + 1'), 'Telefonda gorizontal siljish yo\'q')
    c.close(); b.close()

print(f'\nNATIJA: {len(passed)} OK, {len(problems)} muammo')
for x in problems: print('  -', x)
