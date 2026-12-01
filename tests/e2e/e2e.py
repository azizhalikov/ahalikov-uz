"""ahalikov.uz — brauzerdagi qabul sinovlari (Playwright + haqiqiy Chrome, lokal Postgres/RLS ustida)."""
import json, base64, time, re, subprocess, urllib.request
from playwright.sync_api import sync_playwright

BASE = 'http://localhost:8080'
API = 'http://localhost:54321'
ADMIN = ('a0000000-0000-0000-0000-000000000001', 'aziz@test.uz', {'full_name': 'Aziz Halikov'})
CONFIG = "export const SUPABASE_URL='http://localhost:54321'; export const SUPABASE_ANON_KEY='anon-test'; export const isConfigured=()=>true;"
L1, L2, L3, L4 = [f'0d000000-0000-4000-8000-00000000010{i}' for i in range(1, 5)]
Q1, Q2 = '0d000000-0000-4000-8000-000000000201', '0d000000-0000-4000-8000-000000000202'
SLUG = 'optionlar-asoslari'
problems, passed = [], []

def sql(q):
    return subprocess.run(['psql', '-h', '/tmp', '-p', '55432', '-U', 'postgres', '-qtAc', q], capture_output=True, text=True).stdout.strip()

def b64(d): return base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip('=')
def session_for(uid, email, meta):
    exp = int(time.time()) + 86400
    tok = b64({'alg': 'HS256'}) + '.' + b64({'sub': uid, 'role': 'authenticated', 'aud': 'authenticated', 'exp': exp, 'email': email}) + '.sig'
    return json.dumps({'access_token': tok, 'refresh_token': 'r', 'expires_in': 86400, 'expires_at': exp, 'token_type': 'bearer',
                       'user': {'id': uid, 'email': email, 'aud': 'authenticated', 'role': 'authenticated', 'user_metadata': meta, 'app_metadata': {}}})

def check(cond, name):
    (passed if cond else problems).append(name)
    print(('  OK   ' if cond else '  FAIL ') + name, flush=True)

def ctx_for(b, user=None, mobile=False):
    c = b.new_context(viewport={'width': 390, 'height': 844} if mobile else {'width': 1360, 'height': 900},
                      is_mobile=mobile, has_touch=mobile, accept_downloads=True)
    c.route('**/assets/js/config.js', lambda r: r.fulfill(status=200, content_type='application/javascript', body=CONFIG))
    c.route(re.compile(r'https://fonts\.(googleapis|gstatic)\.com/.*'), lambda r: r.fulfill(status=200, body=''))
    if user:
        c.add_init_script("if (location.origin === 'http://localhost:8080' && !sessionStorage.getItem('inj')) { sessionStorage.setItem('inj','1'); localStorage.setItem('sb-localhost-auth-token', " + json.dumps(session_for(*user)) + "); }")
    return c

def watch(page, tag):
    def onc(m):
        if m.type == 'error' and 'Failed to load resource' not in m.text:
            problems.append(f'[{tag}] console: {m.text}'); print(f'  CONSOLE [{tag}]', m.text)
    page.on('console', onc)
    page.on('pageerror', lambda e: (problems.append(f'[{tag}] pageerror: {e}'), print(f'  PAGEERROR [{tag}]', e)))
    page.on('dialog', lambda d: d.accept(d.default_value or 'Test'))

def play_fast(page, rate=2.0):
    page.evaluate(f"(async()=>{{const v=document.querySelector('#vid'); v.muted=true; v.playbackRate={rate}; await v.play();}})()")

def wait_text(page, sel, text, timeout=60000):
    page.wait_for_function("([s,t]) => (document.querySelector(s)?.innerText||'').includes(t)", arg=[sel, text], timeout=timeout)

def uid_of(email): return sql(f"select id from profiles where email='{email}'")

with sync_playwright() as p:
    b = p.chromium.launch(executable_path='/usr/bin/google-chrome', args=['--no-sandbox', '--autoplay-policy=no-user-gesture-required'])

    # ================================================================ 1. Telefon: havola → ro'yxat → to'lov → kabinet → video
    print('1. Telefonda: kurs havolasi → ro\'yxatdan o\'tish → test to\'lovi → kabinet → birinchi video')
    c = ctx_for(b, mobile=True); pg = c.new_page(); watch(pg, '1')
    pg.goto(f'{BASE}/kurs/?c={SLUG}'); pg.wait_for_selector('.buy-card')
    check('490 000 so\'m' in pg.inner_text('.buy-card') and '30 kun' in pg.inner_text('.buy-card'), '1. Kurs sahifasida narx va kirish muddati ko\'rinadi')
    check(pg.is_visible('.sticky-cta'), '1. Telefonda pastki asosiy tugma')
    pg.screenshot(path='/tmp/m_kurs.png', full_page=True)
    pg.click('.sticky-cta a'); pg.wait_for_url('**/kirish/**')
    check(pg.get_attribute('#tabUp', 'aria-selected') == 'true', '1. Ro\'yxatdan o\'tish rejimi ochildi')
    pg.fill('#f_name', 'Ali Valiyev'); pg.fill('#f_email', 'ali@test.uz'); pg.fill('#f_pass', 'parol12345')
    pg.click('#submitBtn'); wait_text(pg, '#msg', 'Pochtangizni tekshiring')
    check(True, '1. Email tasdiqlash xati so\'raldi')
    urllib.request.urlopen(f'{API}/auth/v1/__confirm?email=ali@test.uz')
    # tasdiqlash havolasidan keyin: kirish sahifasi (next saqlangan)
    pg.goto(f'{BASE}/kirish/'); pg.fill('#f_email', 'ali@test.uz'); pg.fill('#f_pass', 'parol12345'); pg.click('#submitBtn')
    pg.wait_for_url(f'**/kurs/?c={SLUG}')
    check(True, '1. Email tasdiqlangandan keyin tanlangan kursga qaytdi')
    pg.wait_for_selector('.buy-card [data-cta="buy"]')
    pg.click('.buy-card [data-cta="buy"]'); pg.wait_for_url('**/tolov/test/**')
    check('TEST REJIMI' in pg.inner_text('body'), '1. Test to\'lov sahifasi (aniq belgilangan)')
    pg.screenshot(path='/tmp/m_testpay.png', full_page=True)
    pg.click('[data-o="success"]'); pg.wait_for_url('**/tolov/?order=**')
    wait_text(pg, '#root', 'kurs ochildi', 20000)
    check(True, '1. To\'lov tasdiqlandi — kurs avtomatik ochildi (admin hech narsa bosmadi)')
    check(sql("select count(*) from email_outbox where template='order_paid'") == '1', '1. Tasdiq xati navbatga qo\'yildi')
    pg.click('text=Darsni boshlash'); pg.wait_for_selector('#vid', timeout=15000)
    pg.wait_for_function("document.querySelector('#vid').readyState >= 1", timeout=15000)
    check(pg.evaluate("document.querySelector('#vid').duration") > 29, '1. Birinchi video xususiy havola orqali yuklandi')
    check('/storage/v1/object/sign/course-media/' in pg.get_attribute('#vid', 'src') and 'token=' in pg.get_attribute('#vid', 'src'), '1. Video — qisqa muddatli imzolangan havola')
    check(pg.is_visible('#wm') and 'ali@test.uz' in pg.inner_text('#wm'), '1. Video ustida o\'quvchi emaili (suv belgisi)')
    pg.screenshot(path='/tmp/m_lesson.png', full_page=True)
    play_fast(pg, 2.0)
    wait_text(pg, '#saveState', 'Dars tugadi', 60000)
    check(True, '1. Video oxirigacha ko\'rildi — server darsni tugatdi')
    pg.wait_for_selector('#lessonNav a.btn-gold'); pg.click('#lessonNav a.btn-gold')
    pg.wait_for_selector('#vid'); check(L2 in pg.url, '1. Keyingi dars shu sahifadan ochildi')
    pg.screenshot(path='/tmp/m_lesson2.png', full_page=True)
    ali = uid_of('ali@test.uz')
    c.close()

    # ================================================================ 5. Qulflash
    print('5. Qulflash: 2-dars tugamasdan 3-dars yopiq, video tokeni ham')
    ALI = (ali, 'ali@test.uz', {'full_name': 'Ali Valiyev'})
    c = ctx_for(b, ALI); pg = c.new_page(); watch(pg, '5')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L3}'); pg.wait_for_selector('.locked-panel')
    check('testidan o\'tgach' in pg.inner_text('.locked-panel') or 'tugatgach' in pg.inner_text('.locked-panel'), '5. Yopiq dars manzili sababi bilan yopiq')
    r = pg.evaluate(f"""async()=>{{ const t=JSON.parse(localStorage.getItem('sb-localhost-auth-token')).access_token;
       const res=await fetch('{API}/storage/v1/object/sign/course-media/lessons/{L3}/demo.mp4',{{method:'POST',headers:{{Authorization:'Bearer '+t,apikey:'x','Content-Type':'application/json'}},body:'{{"expiresIn":60}}'}}); return res.status; }}""")
    check(r == 400, '5. Yopiq darsning video tokeni berilmaydi')
    # 2-darsda oxiriga sakrash
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L2}'); pg.wait_for_selector('#vid'); pg.wait_for_function("document.querySelector('#vid').readyState>=1")
    pg.evaluate("(async()=>{const v=document.querySelector('#vid'); v.muted=true; v.currentTime=27; await v.play();})()")
    pg.wait_for_timeout(4500); pg.evaluate("document.querySelector('#vid').pause()"); pg.wait_for_timeout(1500)
    check(sql(f"select completed_at is null from lesson_progress where user_id='{ali}' and lesson_id='{L2}'") in ('t', ''), '5. Videoni oxiriga surish darsni tugatmadi')
    # Ikki tab
    pg2 = c.new_page(); watch(pg2, '5b')
    pg2.goto(f'{BASE}/oqish/?c={SLUG}&dars={L2}'); pg2.wait_for_selector('#vid'); pg2.wait_for_function("document.querySelector('#vid').readyState>=1")
    pg.evaluate("(async()=>{const v=document.querySelector('#vid'); v.currentTime=0; v.playbackRate=2; await v.play();})()")
    pg2.evaluate("(async()=>{const v=document.querySelector('#vid'); v.muted=true; v.currentTime=14; v.playbackRate=2; await v.play();})()")
    pg.wait_for_timeout(6500)
    pg.evaluate("document.querySelector('#vid').pause()"); pg2.evaluate("document.querySelector('#vid').pause()"); pg.wait_for_timeout(1500)
    watched = int(sql(f"select multirange_len(watched) from lesson_progress where user_id='{ali}' and lesson_id='{L2}'") or 0)
    check(watched < 27, f'5. Ikki tab bir vaqtda ko\'rsa ham progress ikki baravar oshmadi ({watched} s / 30)')
    check(sql(f"select completed_at is null from lesson_progress where user_id='{ali}' and lesson_id='{L2}'") == 't', '5. Ikki tab darsni muddatidan oldin tugatmadi')
    pg2.close()

    # ================================================================ 6. Boshqa qurilmada davom
    print('6. Yarim darsdan chiqib, boshqa qurilmada davom')
    c.close(); time.sleep(1)   # yopilayotgan tab oxirgi pozitsiyasini yuboradi — undan keyin "boshqa qurilma" pozitsiyasi
    sql(f"update lesson_progress set position_sec=17 where user_id='{ali}' and lesson_id='{L2}'")
    c = ctx_for(b, ALI, mobile=True); pg = c.new_page(); watch(pg, '6')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.hero-learn')
    check('Darsni davom ettirish' in pg.inner_text('.hero-learn') and '00:17 da to\'xtagansiz' in pg.inner_text('.hero-learn'), '6. Kabinet: "Darsni davom ettirish · 00:17 da to\'xtagansiz"')
    check('1-mavzu · 2-dars' in pg.inner_text('.hero-learn'), '6. Kabinet: mavzu va dars raqami')
    pg.screenshot(path='/tmp/m_kabinet.png', full_page=True)
    pg.click('.hl-cta a'); pg.wait_for_selector('#vid'); pg.wait_for_function("document.querySelector('#vid').currentTime > 15", timeout=10000)
    check(True, '6. Boshqa qurilmada 17-soniyadan davom etdi')
    play_fast(pg, 2.0); pg.evaluate("document.querySelector('#vid').currentTime=0")
    wait_text(pg, '#saveState', 'Dars tugadi', 60000)
    check(True, '6. 2-dars tugadi')

    # ================================================================ 7. Test
    print('7. Mavzu testi: saqlanish, past ball, o\'tish bali')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.hero-learn')
    check('Testni topshirish' in pg.inner_text('.hl-cta'), '7. Kabinet: "Testni topshirish"')
    pg.click('.hl-cta a'); pg.wait_for_selector('#quizForm')
    check('"correct"' not in pg.content(), '7. To\'g\'ri javoblar sahifada yo\'q')
    qs = pg.locator('fieldset.q')
    for i in range(3): qs.nth(i).locator('input[value="a"]' if i != 1 else 'input[value="b"]').check(); pg.wait_for_timeout(250)
    qs.nth(3).locator('input[value="a"]').check(); pg.wait_for_timeout(400)   # 3: noto'g'ri (to'g'ri b)
    pg.reload(); pg.wait_for_selector('#quizForm')
    check(pg.locator('input[type=radio]:checked').count() == 4, '7. Sahifa yangilanganda javoblar saqlandi')
    qs = pg.locator('fieldset.q'); qs.nth(4).locator('input[value="a"]').check(); pg.wait_for_timeout(300)   # 4: noto'g'ri (b)
    pg.click('#qSubmit'); pg.wait_for_selector('.quiz-result')
    check('60%' in pg.inner_text('.quiz-result') and 'yetmadi' in pg.inner_text('.quiz-result'), '7. 60% — o\'tmadi')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L3}'); pg.wait_for_selector('.locked-panel')
    check(True, '7. Past ball bilan keyingi mavzu yopiq')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&test={Q1}'); pg.wait_for_selector('#quizForm')
    qs = pg.locator('fieldset.q')
    for i, a in enumerate(['a', 'b', 'a', 'b', 'a']): qs.nth(i).locator(f'input[value="{a}"]').check(); pg.wait_for_timeout(200)
    pg.click('#qSubmit'); pg.wait_for_selector('.quiz-result')
    check('80%' in pg.inner_text('.quiz-result') and 'o\'tdingiz' in pg.inner_text('.quiz-result'), '7. Aynan 80% — o\'tdi')
    pg.screenshot(path='/tmp/m_quiz_result.png', full_page=True)
    pg.click('.quiz-result .btn-gold'); pg.wait_for_selector('#vid')
    check(L3 in pg.url, '7. Keyingi mavzu ochildi')
    c.close()

    # ================================================================ 8. Bitiruv va sertifikat
    print('8. Oxirgi majburiy test → bitta sertifikat')
    for l in (L3, L4):
        sql(f"insert into lesson_progress (user_id, lesson_id, course_id, watched, position_sec, completed_at, completed_by, heartbeats) values ('{ali}','{l}','0d000000-0000-4000-8000-000000000001','{{[0,30)}}',30,now(),'watch',5) on conflict (user_id, lesson_id) do update set completed_at=now(), watched='{{[0,30)}}'")
    c = ctx_for(b, ALI); pg = c.new_page(); watch(pg, '8')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&test={Q2}'); pg.wait_for_selector('#quizForm')
    qs = pg.locator('fieldset.q')
    for i, a in enumerate(['a', 'b', 'b', 'a', 'a']): qs.nth(i).locator(f'input[value="{a}"]').check(); pg.wait_for_timeout(200)
    pg.click('#qSubmit'); pg.wait_for_selector('.quiz-result')
    check('Kursni tugatdingiz' in pg.inner_text('.quiz-result'), '8. Oxirgi testdan keyin bitiruv')
    pg.click('.quiz-result .btn-gold'); pg.wait_for_url('**/sertifikat/**'); pg.wait_for_selector('.cert')
    check('Ali Valiyev' in pg.inner_text('.cert') and 'Optionlar asoslari' in pg.inner_text('.cert'), '8. Sertifikat: ism, kurs, sana, kod')
    with pg.expect_download() as dl: pg.click('#dl')
    check(dl.value.suggested_filename.startswith('sertifikat-AH-'), '8. PDF sertifikat yuklab olinadi')
    pg.screenshot(path='/tmp/d_cert.png', full_page=True)
    code = sql(f"select code from certificates where user_id='{ali}'")
    check(sql(f"select count(*) from certificates where user_id='{ali}'") == '1', '8. Bitta sertifikat')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.hero-learn')
    check('Sertifikatni ko\'rish' in pg.inner_text('.hl-cta'), '8. Kabinet: "Sertifikatni ko\'rish"')
    c.close()
    c = ctx_for(b); pg = c.new_page(); watch(pg, '8b')
    pg.goto(f'{BASE}/sertifikat/?kod={code}'); pg.wait_for_selector('.cert')
    t = pg.inner_text('#root')
    check('haqiqiy' in t and 'ali@test.uz' not in t and '#dl' not in pg.content(), '8. Ommaviy tekshiruv: email va yuklab olish yo\'q')
    c.close()

    # ================================================================ 2. Brauzer yopildi / xabar kelmadi
    print('2/3. To\'lovdan keyin brauzer yopildi, server xabari kechikdi')
    sql("insert into auth.users(id,email,raw_user_meta_data) values ('b0000000-0000-0000-0000-000000000002','vali@test.uz','{\"full_name\":\"Vali Karimov\"}')")
    VALI = ('b0000000-0000-0000-0000-000000000002', 'vali@test.uz', {'full_name': 'Vali Karimov'})
    c = ctx_for(b, VALI); pg = c.new_page(); watch(pg, '2')
    pg.goto(f'{BASE}/kurs/?c={SLUG}'); pg.click('.buy-card [data-cta="buy"]'); pg.wait_for_url('**/tolov/test/**')
    pg.click('summary'); pg.click('[data-o="success_no_notify"]'); pg.wait_for_url('**/tolov/?order=**')
    wait_text(pg, '#root', 'tekshirilmoqda')
    check('Qayta to\'lamang' in pg.inner_text('#root'), '3. "To\'lov tekshirilmoqda" — qayta to\'lashga undamaydi')
    pg.goto(f'{BASE}/kurs/?c={SLUG}'); pg.wait_for_selector('.buy-card')
    check('tekshirilmoqda' in pg.inner_text('.buy-card'), '3. Kurs sahifasida ham "tekshirilmoqda" (ikkinchi checkout yo\'q)')
    c.close()   # brauzer yopildi
    sql("update test_provider_txns set created_at = created_at - interval '1 minute'")
    urllib.request.urlopen(f'{API}/__jobs')
    c = ctx_for(b, VALI); pg = c.new_page(); watch(pg, '2b')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.hero-learn')
    check('Birinchi darsni boshlash' in pg.inner_text('.hero-learn'), '2. Qayta kirganda kurs ochiq, birinchi dars tayyor')
    check(sql("select count(*) from entitlements where user_id='b0000000-0000-0000-0000-000000000002'") == '1', '3. Bitta xarid — bitta huquq')
    c.close()

    # ================================================================ 4. Muvaffaqiyatsiz to'lov, bepul kurs
    print('4. Muvaffaqiyatsiz to\'lov va bepul kurs')
    sql("insert into auth.users(id,email,raw_user_meta_data) values ('b0000000-0000-0000-0000-000000000003','sardor@test.uz','{\"full_name\":\"Sardor\"}')")
    SAR = ('b0000000-0000-0000-0000-000000000003', 'sardor@test.uz', {'full_name': 'Sardor'})
    c = ctx_for(b, SAR); pg = c.new_page(); watch(pg, '4')
    pg.goto(f'{BASE}/kurs/?c={SLUG}'); pg.click('.buy-card [data-cta="buy"]'); pg.wait_for_url('**/tolov/test/**')
    pg.click('summary'); pg.click('[data-o="fail"]'); pg.wait_for_url('**/tolov/?order=**'); wait_text(pg, '#root', 'amalga oshmadi')
    check(sql("select count(*) from entitlements where user_id='b0000000-0000-0000-0000-000000000003'") == '0', '4. Muvaffaqiyatsiz to\'lov kursni ochmadi')
    pg.click('#retry'); pg.wait_for_url('**/tolov/test/**')
    check(True, '4. "Qayta urinish" yangi checkout ochdi')
    sql("""insert into courses (id, slug, title, price_minor, sale_status, content_complete) values ('0f000000-0000-4000-8000-000000000001','bepul-kirish','Bepul kirish darsi',0,'on_sale',true);
           insert into modules (id, course_id, title, position, published) values ('0f000000-0000-4000-8000-000000000011','0f000000-0000-4000-8000-000000000001','Kirish',1,true);
           insert into lessons (module_id, course_id, title, position, duration_sec, video_provider, video_ref, published) values ('0f000000-0000-4000-8000-000000000011','0f000000-0000-4000-8000-000000000001','Salom',1,30,'storage','lessons/x/demo.mp4',true);""")
    pg.goto(f'{BASE}/kurs/?c=bepul-kirish'); pg.wait_for_selector('[data-cta="free"]')
    check('Bepul' in pg.inner_text('.buy-card'), '4. Bepul kurs: narx "Bepul"')
    pg.click('.buy-card [data-cta="free"]'); pg.wait_for_url('**/oqish/**')
    check(sql("select count(*) from orders where course_id='0f000000-0000-4000-8000-000000000001'") == '0', '4. Bepul kurs checkout\'siz ochildi')
    c.close()

    # ================================================================ 9. Muddat, uzaytirish, refund
    print('9. Muddat tugaydi → uzaytirish → progress tiklanadi')
    sql(f"update entitlements set expires_at = now() - interval '1 day' where user_id='{ali}'")
    c = ctx_for(b, ALI); pg = c.new_page(); watch(pg, '9')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L2}'); pg.wait_for_selector('.locked-panel')
    check('muddati tugagan' in pg.inner_text('.locked-panel'), '9. Muddat tugagach yopiq kontent yopildi')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L1}'); pg.wait_for_selector('#vid')
    check(True, '9. Bepul tanishuv darsi muddatdan keyin ham ochiq')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.hero-learn')
    check('Sertifikatni ko\'rish' in pg.inner_text('.hl-cta'), '9. Tugatgan o\'quvchida sertifikat saqlanadi')
    pg.goto(f'{BASE}/kurs/?c={SLUG}'); pg.wait_for_selector('[data-cta="renew"]')
    pg.click('.buy-card [data-cta="renew"]'); pg.wait_for_url('**/tolov/test/**'); pg.click('[data-o="success"]')
    pg.wait_for_url('**/tolov/?order=**'); wait_text(pg, '#root', 'uzaytirildi', 20000)
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L2}'); pg.wait_for_selector('#vid')
    check('Dars tugatilgan' in pg.inner_text('#saveState'), '9. Uzaytirilgach eski progress tiklandi')
    c.close()

    # ================================================================ ADMIN
    print('ADMIN: kurs konstruktori, o\'quvchilar, sotuvlar, sozlamalar')
    c = ctx_for(b, ADMIN); pg = c.new_page(); watch(pg, 'A')
    pg.goto(f'{BASE}/admin/'); pg.wait_for_selector('table.tbl')
    check('Optionlar asoslari' in pg.inner_text('#pane'), 'Admin: kurslar ro\'yxati')
    pg.click(f'a[href="#kurs/0d000000-0000-4000-8000-000000000001"]'); pg.wait_for_selector('.mod-card')
    check(pg.locator('.mod-card').count() == 2 and pg.locator('.item-list li').count() == 6, 'Admin: dastur (2 mavzu, 4 dars, 2 test)')
    pg.screenshot(path='/tmp/d_admin_course.png', full_page=True)
    # yangi mavzu + dars (video yuklash) + e'lon
    pg.click('#addMod'); pg.wait_for_function("document.querySelectorAll('.mod-card').length === 3")
    pg.locator('.mod-card').nth(2).locator('[data-ladd]').click(); pg.wait_for_selector('#lf')
    pg.fill('#lf_t', 'Yangi dars'); pg.check('#lf_pub')
    pg.click('#lf_save'); pg.wait_for_timeout(800)
    check(pg.is_visible('#lf'), 'Admin: videosiz dars e\'lon qilinmaydi (forma ochiq qoldi)')
    pg.set_input_files('#lf_file', '/home/claude/build/media/demo1.mp4'); pg.wait_for_function("document.querySelector('#lf_d').value === '30'", timeout=10000)
    check(True, 'Admin: video davomiyligi avtomatik aniqlandi (30 s)')
    pg.click('#lf_save'); pg.wait_for_selector('#lf', state='detached', timeout=15000)
    try:
        pg.wait_for_function("(document.querySelectorAll('.mod-card')[2]?.innerText||'').includes('video bor')", timeout=8000); ok = True
    except Exception: ok = False; pg.screenshot(path='/tmp/fail_upload.png', full_page=True)
    check(ok and sql("select count(*) from lessons where title='Yangi dars' and published and video_ref like 'lessons/%'") == '1', 'Admin: video yuklandi va dars e\'lon qilindi')
    # test qo'shish (savolsiz) → tekshiruv
    pg.locator('.mod-card').nth(2).locator('[data-qadd]').click(); pg.wait_for_selector('#qf')
    pg.check('#qf [name=pub]'); pg.click('#qf button[type=submit]'); pg.wait_for_timeout(500)
    pg.click('.modal .x'); pg.wait_for_timeout(600)
    pg.click('[data-t="tekshiruv"]'); pg.wait_for_selector('.issues')
    check('Testda savol yo' in pg.inner_text('.issues'), 'Admin: savolsiz majburiy test tekshiruvda ko\'rsatildi')
    check(sql(f"select count(*) from course_items('0d000000-0000-4000-8000-000000000001','{ali}')") == '6', 'Admin: qoralama mavzu tayyor qismlarni chiqarishga xalaqit bermadi')
    # savol qo'shish
    pg.click('[data-t="dastur"]'); pg.wait_for_selector('.mod-card')
    pg.locator('.mod-card').nth(2).locator('[data-qedit]').click(); pg.wait_for_selector('#qadd')
    pg.click('#qadd'); pg.fill('#qt', 'Sinov savoli?'); pg.locator('[data-oi="0"]').fill('Ha'); pg.locator('[data-oi="1"]').fill('Yo\'q'); pg.locator('[data-oi="2"]').fill('Bilmayman')
    pg.click('#qsave'); pg.wait_for_function("document.querySelectorAll('.qcard').length === 1")
    check(True, 'Admin: savol qo\'shildi')
    pg.click('.modal .x')
    # O'quvchilar
    pg.click('a[href="#oquvchilar"]'); pg.wait_for_selector('#sbody tr')
    pg.fill('#sq', 'vali@'); pg.wait_for_function("document.querySelectorAll('#sbody tr').length === 1")
    pg.click('#sbody tr'); pg.wait_for_selector('text=Nega ochilmagan?')
    check('darsini tugatgach ochiladi' in pg.inner_text('#pane'), 'Admin: "Nega keyingi dars ochilmagan?" aniq javob')
    pg.locator('[data-ext]').first.click(); pg.fill('#rf_reason', 'Bonus'); pg.click('#rf button[type=submit]')
    pg.wait_for_timeout(800); check('extend' in pg.inner_text('#pane'), 'Admin: kirish uzaytirildi, jurnalda (kim/sabab)')
    pg.screenshot(path='/tmp/d_admin_student.png', full_page=True)
    # Import
    pg.click('a[href="#oquvchilar"]'); pg.wait_for_selector('#imp'); pg.click('#imp')
    pg.fill('[name=emails]', 'vali@test.uz\nyangi@test.uz\nYANGI@test.uz\nnotogri'); pg.click('#imprev'); pg.wait_for_selector('#imgo')
    t = pg.inner_text('#imres')
    check('dublikat' in t and 'noto\'g\'ri email' in t and 'yangi —' in t, 'Admin import: oldindan ko\'rish, dublikat va xatolar ajratildi')
    pg.fill('#imreason', 'Sovg\'a'); pg.click('#imgo'); pg.wait_for_timeout(800)
    check(sql("select count(*) from pending_grants where email='yangi@test.uz'") == '1', 'Admin import: ro\'yxatdan o\'tmagan email kutishda')
    # Sotuvlar
    pg.goto(f'{BASE}/admin/#sotuvlar'); pg.wait_for_selector('#obody tr')
    check(pg.locator('#obody tr').count() >= 4 and 'test' in pg.inner_text('#obody'), 'Sotuvlar: buyurtmalar (test belgisi bilan)')
    check('Haqiqiy tushum hali yo' in pg.inner_text('#sum'), 'Sotuvlar: demo xaridlar tushumga qo\'shilmadi')
    pg.select_option('#os', 'failed'); pg.wait_for_timeout(600)
    check(pg.locator('#obody tr').count() == 1, 'Sotuvlar: holat bo\'yicha filtr')
    pg.select_option('#os', 'paid'); pg.wait_for_timeout(600)
    pg.locator('#obody tr').first.click(); pg.wait_for_selector('[data-tr="partial"]')
    pg.click('[data-tr="partial"]'); pg.wait_for_timeout(1200)
    check('Qisman refund' in pg.inner_text('#att'), 'Sotuvlar: qisman refund "E\'tibor talab qiladi"ga chiqdi')
    pg.screenshot(path='/tmp/d_admin_sales.png', full_page=True)
    pg.goto(f'{BASE}/admin/#sozlamalar'); pg.wait_for_selector('#sf')
    pg.fill('#sf [name=inactivity_days]', '5'); pg.click('#sf button[type=submit]'); pg.wait_for_timeout(600)
    check(sql('select inactivity_days from app_settings') == '5', 'Sozlamalar: saqlandi')
    check('order_paid' in sql("select string_agg(distinct template, ',') from email_outbox") , 'Sozlamalar: xatlar navbati ko\'rinadi')
    c.close()

    # Bepul tanishuv darsi va o'quvchi ko'rinishi (admin preview)
    c = ctx_for(b, ADMIN); pg = c.new_page(); watch(pg, 'A2')
    pg.goto(f'{BASE}/oqish/?c={SLUG}&dars={L4}'); pg.wait_for_selector('#vid')
    check('Admin ko\'rish rejimi' in pg.inner_text('#root'), 'Admin: "O\'quvchi sifatida ko\'rish" (progress yozilmaydi)')
    c.close()

    # Desktop skrinshotlar
    c = ctx_for(b, VALI); pg = c.new_page(); watch(pg, 'D')
    pg.goto(f'{BASE}/kabinet/'); pg.wait_for_selector('.hero-learn'); pg.screenshot(path='/tmp/d_kabinet.png', full_page=True)
    pg.goto(f'{BASE}/oqish/?c={SLUG}'); pg.wait_for_selector('#vid'); pg.wait_for_timeout(500); pg.screenshot(path='/tmp/d_lesson.png')
    pg.goto(f'{BASE}/profil/'); pg.wait_for_selector('#xaridlar'); pg.screenshot(path='/tmp/d_profil.png', full_page=True)
    check('AH-' in pg.inner_text('#xaridlar'), 'Profil: xaridlar tarixi (buyurtma raqami bilan)')
    c.close()
    b.close()

print(f'\nNATIJA: {len(passed)} OK, {len(problems)} muammo')
for x in problems: print(' -', x)
