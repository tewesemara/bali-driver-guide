import os
import re
from datetime import datetime
from zoneinfo import ZoneInfo
from pathlib import Path
from subprocess import check_output
from urllib.parse import parse_qs, urlsplit
from playwright.sync_api import sync_playwright, expect

root = Path(__file__).resolve().parents[1]
app_url = os.environ.get("BDG_TEST_URL", "http://127.0.0.1:8765/")
evidence_dir = os.environ.get("BDG_MITRA_EVIDENCE_DIR")
assets = {}
for url in re.findall(r'<script src="(https://[^"]+)"', (root / "index.html").read_text()):
    assets[url] = check_output(["curl", "-fsSL", "--max-time", "25", url])
uid = '00000000-0000-0000-0000-000000000001'
partner = '10000000-0000-0000-0000-000000000001'
visit = '20000000-0000-0000-0000-000000000001'
commission = '30000000-0000-0000-0000-000000000001'
correction = '40000000-0000-0000-0000-000000000001'
errors = []
today_wita = datetime.now(ZoneInfo("Asia/Makassar")).date().isoformat()
with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.environ.get('BDG_CHROMIUM'), args=['--no-sandbox'])
    for viewport in [{'width': 1440, 'height': 900}, {'width': 768, 'height': 1024}, {'width': 390, 'height': 844}]:
        for role in os.environ.get("BDG_TEST_ROLES", "owner,admin_owner,partner_admin,driver").split(","):
            page = browser.new_page(viewport=viewport, accept_downloads=True, has_touch=viewport['width'] == 390)
            page.on('pageerror', lambda error: errors.append(str(error)))
            dialog_choices = {'discard': True}
            def answer(dialog):
                if dialog.type == 'prompt':
                    dialog.accept('admin@example.test')
                elif dialog.message.startswith('Buang perubahan') and not dialog_choices['discard']:
                    dialog.dismiss()
                else:
                    dialog.accept()
            page.on('dialog', answer)
            calls = []
            waiting_arrivals = {}
            owner_preview_status = 'approved'
            driver_state = {"status":"Menunggu"}
            status_history = []
            own_driver = {"id":uid,"name":"Driver Fixture","kabupaten":"Denpasar","address":"Jalan Bali","vehicle_type":None,"plate_no":None}
            added_drivers = []
            added_partners = []
            admin_list = []
            partner_profile = {"registered": True, "status": "pending",
                               "id":partner,"name":"Mitra Fixture","address":None}
            mitra_account = {"id":uid,"email":"fixture@example.test","email_confirmed_at":"2026-11-28T00:00:00Z"}
            for url in assets:
                page.route(url, lambda route: route.fulfill(
                    body=assets[route.request.url], headers={'access-control-allow-origin':'*'}, content_type='application/javascript'))
            claim = {'id': uid, 'status': 'pending', 'driver_name': 'Driver Fixture', 'driver_phone':'628123456789',
                     'claimant_name': 'Akun Fixture', 'claimant_email': 'driver@example.test', 'claimant_phone':'628123456789'}
            def api(route):
                request = route.request
                path = request.url.split('?')[0].split('/')[-1]
                calls.append((path, request.post_data_json if request.method == 'POST' else None))
                headers = {'access-control-allow-origin': '*', 'content-range': '0-0/1'}
                if request.method == 'OPTIONS':
                    return route.fulfill(status=204, headers={**headers, 'access-control-allow-methods':'GET,POST,PATCH,HEAD,OPTIONS', 'access-control-allow-headers':'*'})
                record = mitra_account if role == 'partner_admin' else {'id':uid,'email':'fixture@example.test'}
                if path == 'token':
                    result = {'access_token': 'a.b.c', 'refresh_token': 'refresh', 'token_type': 'bearer', 'expires_in': 3600, 'user': record}
                elif path == 'driver-onboarding':
                    result = {'message':'Pendaftaran berhasil. Silakan login menggunakan email dan password Anda.'}
                elif path == 'user':
                    result = record
                elif path == 'list_admin_owner_accounts':
                    result = admin_list
                elif path == 'admin_owner_account':
                    assert role == 'owner'
                    email = request.post_data_json['p_email']
                    if email == 'network@example.test':
                        return route.fulfill(status=503, headers=headers, json={'message':'Simulasi koneksi'})
                    role_match = {'driver@example.test':'driver','mitra@example.test':'partner_admin',
                                  'owner@example.test':'owner'}.get(email)
                    existing = next((row for row in admin_list if row['email']==email), None)
                    result = ({'id':uid,'role':role_match,'name':'Akun Fixture','email':email,
                               'whatsapp':'6281234500022','partners':['Mitra Fixture'] if role_match=='partner_admin' else []}
                              if role_match else {'id':uid,'role':'admin_owner','email':email,'pending':True}
                              if existing else None)
                elif path == 'admin-owner-invite':
                    assert role == 'owner'
                    body = request.post_data_json
                    if body['action'] == 'create':
                        assert body['password'] == body['confirmation'] == 'Temporary-123!'
                        assert body['address'] == 'Gianyar'
                        assert body['whatsapp'] == '6281234500022'
                        admin_list.append({'id':uid,'full_name':body['name'],'email':body['email'],
                           'whatsapp':body['whatsapp'],'status':'Menunggu Aktivasi',
                           'source':'Password Sementara oleh Owner','appointed_at':'2026-11-28T05:00:00Z'})
                    result = {'message':'Undangan dikirim'}
                elif path == 'admin-owner-manage':
                    assert role == 'owner'
                    payload = request.post_data_json
                    if payload['action'] == 'edit':
                        admin_list[0].update(full_name=payload['name'],whatsapp=payload['whatsapp'],address=payload['address'])
                    else:
                        admin_list.clear()
                    result = {'message':'Admin Owner diperbarui'}
                elif path == 'my_admin_owner_email_request':
                    result = None
                elif path == 'profiles':
                    result = {'role': role, 'full_name':'Akun Fixture','whatsapp':'628123456789'}
                elif path == 'list_driver_claim_review':
                    result = [claim]
                elif path == 'approve_driver_claim':
                    claim['status'] = 'approved'
                    result = None
                elif path == 'driver_claims':
                    result = [claim]
                elif path == 'drivers' and request.method == 'POST':
                    record = request.post_data_json[0]
                    assert 'id' not in record
                    if record['name']=='Gagal Fixture':
                        return route.fulfill(status=400, headers=headers, json={'message':'Simulasi gagal simpan'})
                    added_drivers.append({'id':visit,'status':'Aktif',**record})
                    result = None
                elif path == 'drivers' and request.method == 'PATCH':
                    assert 'id=eq.'+uid in request.url
                    result = {'id':uid}
                elif path == 'edit_driver_profile':
                    payload = request.post_data_json
                    assert payload['p_driver_id'] == uid and not payload['p_partner_id']
                    own_driver.update({key:payload['p_'+key] for key in ('name','kabupaten','address','vehicle_type','plate_no')})
                    result = None
                elif path == 'drivers' and role == 'driver' and 'vehicle_type' in request.url:
                    result = [own_driver]
                elif path == 'drivers':
                    result = [{'id':uid,'name':'I Wayan  Surya','phone':'6281234500022','status':driver_state['status'],'kabupaten':'Kota Denpasar','created_at':'2026-11-28T05:00:00Z'}] + added_drivers if role in ['owner','admin_owner'] else []
                elif path == 'change_driver_status':
                    payload = request.post_data_json
                    assert role == 'owner' and payload['p_expected_status'] == driver_state['status']
                    driver_state['status'] = payload['p_new_status']
                    status_history.append({'id':uid,'actor_id':uid,'created_at':'2026-11-28T05:00:00Z',
                        'old_data':{'status':payload['p_expected_status']},
                        'new_data':{'status':payload['p_new_status'],'reason':payload['p_reason']}})
                    result = driver_state['status']
                elif path == 'audit_logs' and 'deactivate_driver' in request.url:
                    result = status_history
                elif path == 'audit_logs':
                    result = [{'partner_id':partner,'actor_id':uid,'created_at':'2026-11-28T05:00:00Z',
                               'new_data':{'notes':'Periksa plat'}}]
                elif path == 'partner_users':
                    if role == 'partner_admin':
                        assert f"user_id=eq.{record['id']}" in request.url
                    result = [{'partner_id':partner_profile['id']}] if partner_profile['registered'] else []
                elif path == 'partners' and 'select=status&' in request.url:
                    result = {'status':partner_profile['status'] if role=='partner_admin' else added_partners[0]['status']}
                elif path == 'partners':
                    result = {'id':partner,'name':'Mitra Fixture','status':partner_profile['status'] if role == 'partner_admin' else owner_preview_status,'kabupaten':'Kota Denpasar'}
                    if role in ['owner','admin_owner']:
                        result = [result,*added_partners]
                    else:
                        assert f"id=eq.{partner_profile['id']}" in request.url
                        result.update(id=partner_profile['id'],name=partner_profile['name'],address=partner_profile['address'],phone=partner_profile.get('phone'))
                elif path == 'partner_account_states':
                    result = ([{'partner_id':partner,'state':'legacy_linked'}] + [
                        {'partner_id':row['id'],'state':row['activation'],'email':row['email']}
                        for row in added_partners
                    ]) if role in ['owner','admin_owner'] else []
                elif path == 'partner-onboarding':
                    payload = request.post_data_json
                    if payload['action'] == 'create':
                        details = payload['details']
                        assert details['phone'] == '6281234567890'
                        assert 'setup' not in payload and 'password' not in payload
                        added_partners.append({'id':visit,'name':details['name'],
                            'kabupaten':details['kabupaten'],'status':'pending',
                            'email':details['email'],'activation':'unconfirmed'})
                        result = {'sent':True,'message':'Email aktivasi berhasil dikirim.'}
                    else:
                        assert payload == {'action':'resend','partnerId':visit,'email':'new-partner@example.test'}
                        added_partners[0]['activation'] = 'unconfirmed'
                        result = {'sent':True,'message':'Email aktivasi berhasil dikirim.'}
                elif path == 'erase_bdg_account':
                    assert role == 'owner'
                    payload = request.post_data_json
                    kind = payload['p_kind']
                    result = dict(accounts=1,target_rows=1,memberships=1,requests=0,
                                  invitations=1,visits=0,commissions=0,unpaid=0,corrections=0,bookings=0,files=0,
                                  email='candidate@example.test' if kind=='admin_owner' else None,blocked=None)
                    if payload.get('p_confirmation') == 'HAPUS':
                        if kind == 'partner':
                            added_partners[:] = [row for row in added_partners if row['id'] != payload['p_target']]
                        elif kind == 'admin_owner':
                            admin_list.clear()
                elif path == 'approve_partner':
                    match = next(row for row in added_partners if row['id'] == request.post_data_json['p_partner_id'])
                    match['status'] = 'approved'
                    result = None
                elif path == 'update_partner_profile' and role == 'partner_admin':
                    values = request.post_data_json
                    partner_profile.update(name=values['p_name'],address=values['p_address'],phone=values['p_phone'])
                    result = None
                elif path == 'register_partner':
                    partner_profile['registered'] = True
                    result = partner
                elif path == 'search_drivers' and request.post_data_json['p_keyword'] == 'gangguan':
                    return route.fulfill(status=503, headers=headers, json={'message':'Koneksi gagal'})
                elif path == 'search_drivers' and request.post_data_json['p_keyword'] in ['driver baru', '6281234500022']:
                    result = []
                elif path == 'find_driver_by_whatsapp':
                    number = request.post_data_json['p_phone']
                    if number == '628123456780':
                        return route.fulfill(status=503, headers=headers, json={'message':'Koneksi gagal'})
                    result = [{'driver_id':uid,'name':'Driver Fixture','phone':number,'status':'Aktif'}] if number == '628123456789' else []
                elif path == 'partner_add_driver':
                    result = uid
                elif path == 'search_drivers':
                    result = [{'driver_id':uid,'name':'Driver Fixture','phone':'628123456789','status':'Aktif'}]
                elif path == 'owner_preview_arrivals':
                    assert role == 'owner' and request.post_data_json['p_partner_id'] == partner
                    result = [{'plate_no':'DK 1234 AB','reference_code':'001','guest_count':3,
                               'arrived_at':'2026-11-28T05:00:00Z'}]
                elif path == 'bdg_bonus_report' and role == 'owner':
                    result = [{'driver_id':uid,'partner_name':'Mitra Fixture','program_name':'Bonus Driver Uji',
                               'remaining_visits':1,'target_visits':2,'paid_cycles':0},
                              {'driver_id':partner,'partner_name':'Mitra Lain','program_name':'Program Driver Lain',
                               'remaining_visits':0,'target_visits':2,'paid_cycles':0}]
                elif path == 'manage_partner_arrival':
                    payload = request.post_data_json
                    assert payload['p_partner_id'] == partner
                    action, key = payload['p_action'], payload['p_id']
                    if action == 'list':
                        result = list(waiting_arrivals.values())
                    elif action == 'save':
                        result = waiting_arrivals.setdefault(key, {
                            'id':key,'arrived_at':'2026-12-04T03:00:00Z',**payload['p_fields']
                        })
                    else:
                        assert key in waiting_arrivals
                        del waiting_arrivals[key]
                        result = {'status':'cancelled' if action == 'cancel' else 'completed'}
                elif path == 'record_partner_visit_with_reference':
                    attempts = [payload for name, payload in calls if name == path and payload]
                    if len(attempts) == 1:
                        return route.fulfill(status=503, headers=headers, json={'message':'Koneksi gagal'})
                    assert attempts[0]['p_request_id'] == attempts[-1]['p_request_id']
                    result = visit
                elif path == 'bdg_bonus_programs':
                    result = [{'id':visit,'name':'Bonus Uji','target_visits':2,'amount':100000,
                               'repeatable':True,'starts_at':'2026-11-28T00:00:00Z','reward_kind':'cash'}]
                elif path == 'bdg_bonus_progress':
                    result = [{'driver_id':uid,'driver_name':'Driver Baru','paid_cycles':0,
                               'remaining_visits':2,'next_cycle':1}]
                elif path == 'partner_visit_rows_with_reference':
                    result = [{'id':visit,'driver_name':'Driver Fixture','guest_count':3,
                               'visit_date':today_wita,'commission_status':'undetermined'}]
                elif path == 'set_visit_commission_payment':
                    result = None
                elif path == 'visits':
                    result = [{'id':visit,'visit_date':'2026-11-28','created_at':'2026-11-28T05:00:00Z','partners':{'name':'Mitra Fixture'},'drivers':{'name':'Driver Fixture'},'guest_count':3}]
                elif path == 'driver_visit_rows':
                    bounds = parse_qs(urlsplit(request.url).query).get('visit_date', [])
                    dates = ['2024-02-29', '2024-02-01', '2024-01-31', '2023-12-31']
                    amounts = [100000, 50000, None, 75000]
                    statuses = ['paid', 'pending', 'no_commission', 'paid']
                    result = [
                        {'id': str(i), 'visit_date': date, 'partner_name': 'Mitra Fixture',
                         'guest_count': 3, 'amount': amounts[i], 'commission_status': statuses[i]}
                        for i, date in enumerate(dates)
                        if not bounds or bounds[0][4:] <= date <= bounds[1][4:]
                    ]
                elif path == 'list_commission_management':
                    result = [{'id':commission,'visit_id':visit,'driver':'Driver Fixture','linked':role=='driver',
                               'partner':'Mitra Fixture','status':'paid','amount':100000,'visit_date':today_wita,
                               'corrections':[{'id':correction,'old_amount':100000,'new_amount':120000,'status':'pending','reason':'Fixture'}]}]
                elif path == 'operational_report':
                    result = {'series':[{'period':'2026-11','visits':1,'guests':3,'undetermined':1,'no_commission':0,
                                        'commission':120000,'unpaid':0,'paid':100000,'corrections':20000}],
                              'visit_details':[{'visit_date':today_wita,'reference_code':'REF-1',
                                                'driver':'Driver Fixture','driver_phone':'628123456789',
                                                'guest_count':3,'effective_amount':120000,'status':'paid'}],
                              'payments':[{'date':'2026-11-28','partner':'Mitra Fixture','driver':'Driver Fixture',
                                           'amount':100000,'correction':20000}]}
                elif path == 'import_drivers':
                    result = [{'inserted':len(request.post_data_json['p_rows']),'updated':0,'skipped':0}]
                elif path == 'logout':
                    return route.fulfill(status=204, headers=headers)
                else:
                    result = []
                if request.method == 'HEAD':
                    return route.fulfill(status=200, headers=headers)
                route.fulfill(status=200, headers=headers, json=result)
            page.route('https://wssbbcygkikepyhzudvf.supabase.co/**', api)
            page.goto(app_url)
            driver_districts = page.locator('#kabupaten option').all_text_contents()
            assert len(driver_districts) == 10
            for field in ('#partner_kabupaten', '#mitra_kabupaten'):
                assert page.locator(field + ' option').all_text_contents() == driver_districts
            if role == 'driver':
                page.locator('#showSignupButton').click()
                expect(page.locator('#signupVerificationHelp')).to_contain_text('pencocokan data Driver')
                page.locator('#email').fill('signup@example.test')
                page.locator('#password').fill('fixture-password')
                page.locator('#confirmPassword').fill('fixture-password')
                page.locator('#signupName').fill('Driver Fixture')
                page.locator('#signupWhatsApp').fill('0812-3456-7890')
                page.locator('#signupButton').click()
                expect(page.locator('#loginMessage')).to_contain_text('Pendaftaran berhasil')
                registration = next(payload for name, payload in calls if name == 'driver-onboarding')
                assert registration['email'] == 'signup@example.test'
                assert registration['whatsapp'] == '6281234567890'
                assert 'phone' not in registration
            page.locator('#email').fill('fixture@example.test')
            page.locator('#password').fill('example-password')
            page.locator('#loginButton').click()
            if role == 'owner':
                nav = page.get_by_role('button', name='Lihat sebagai Mitra / Driver')
                nav.click()
                picker = page.locator('#ownerPreviewPicker')
                expect(picker.get_by_role('button',name='Buka Pratinjau')).to_be_disabled()
                picker.get_by_label('Akun atau profil').select_option(partner)
                picker.get_by_role('button',name='Buka Pratinjau').click()
                preview = page.locator('#ownerPreviewDialog')
                expect(preview).to_contain_text('Anda sedang melihat sebagai Mitra')
                preview.get_by_role('button',name='Registrasi Driver',exact=True).click()
                expect(preview.locator('#preview-visitHold')).to_be_disabled()
                preview.get_by_role('button',name='Lihat Tahap 2').click()
                expect(preview.locator('#preview-visitSave')).to_be_disabled()
                preview.get_by_role('button',name='Kedatangan Tertunda').click()
                expect(preview).to_contain_text('DK 1234 AB')
                preview.get_by_role('button',name='Pengelolaan Komisi').click()
                expect(preview).to_contain_text('Input Komisi Kunjungan')
                preview.get_by_role('button',name='Kembali ke Dashboard Owner').click()
                expect(page.locator('#page-dashboard')).to_be_visible()
                for partner_status in ['pending','suspended']:
                    owner_preview_status = partner_status
                    nav.click()
                    picker.get_by_label('Akun atau profil').select_option(partner)
                    picker.get_by_role('button',name='Buka Pratinjau').click()
                    expect(preview.get_by_role('button',name='Dashboard',exact=True)).to_have_count(0)
                    expect(preview.get_by_role('button',name='Kedatangan Tertunda')).to_have_count(int(partner_status == 'pending'))
                    preview.get_by_role('button',name='Kembali ke Dashboard Owner').click()
                owner_preview_status = 'approved'
                nav.click()
                picker.get_by_label('Peran').select_option('driver')
                picker.get_by_label('Akun atau profil').select_option(uid)
                picker.get_by_role('button',name='Buka Pratinjau').click()
                expect(preview).to_contain_text('Anda sedang melihat sebagai Driver')
                preview.get_by_role('button',name='Bonus Driver',exact=True).click()
                expect(preview).to_contain_text('Bonus Driver Uji')
                expect(preview).not_to_contain_text('Program Driver Lain')
                preview.get_by_role('button',name='Kembali ke Dashboard Owner').click()
                assert sum(name == 'token' for name, _ in calls) == 1
            elif role == 'admin_owner':
                expect(page.locator('#ownerPreviewNav')).to_be_hidden()
            if role == 'driver':
                dashboard = page.locator('#driverDashboard')
                expect(dashboard).to_be_hidden()
                editor = page.get_by_role('dialog').filter(has_text='Lengkapi Profil Driver')
                expect(editor).to_be_visible()
                page.keyboard.press('Escape')
                expect(editor).to_be_visible()
                expect(editor.get_by_label('Kabupaten / Kota')).to_have_value('Denpasar')
                expect(editor.get_by_label('Alamat')).to_have_value('Jalan Bali')
                expect(editor.get_by_text('Belum diisi')).to_have_count(2)
                editor.get_by_label('Jenis kendaraan').fill('Avanza')
                editor.get_by_label('Nomor Polisi').fill('dk 1234 ab')
                expect(editor.get_by_label('Nomor Polisi')).to_have_value('dk 1234 ab')
                editor.get_by_label('Nomor Polisi').press('Tab')
                expect(editor.get_by_label('Nomor Polisi')).to_have_value('DK 1234 AB')
                editor.get_by_role('button', name='Simpan', exact=True).click()
                expect(editor).to_be_hidden()
                expect(dashboard).to_be_visible()
                report = page.locator('#driverHistory')
                period = report.get_by_label('Periode')
                date = report.get_by_label('Tanggal acuan (WITA)')
                expect(period).to_have_value('month')
                date.fill('2024-02-29')
                totals = report.locator('.driver-total strong')
                expect(totals.nth(0)).to_have_text('2')
                expect(totals.nth(1)).to_have_text('2')
                expect(totals.nth(2)).to_contain_text('50.000')
                expect(totals.nth(3)).to_contain_text('100.000')
                period.select_option('day')
                expect(report.locator('tbody tr')).to_have_count(1)
                period.select_option('year')
                expect(report.locator('tbody tr')).to_have_count(3)
                expect(totals.nth(1)).to_have_text('2')
                period.select_option('all')
                expect(date).to_be_hidden()
                expect(report.locator('tbody tr')).to_have_count(4)
                period.select_option('day')
                date.fill('2024-02-28')
                expect(report).to_contain_text('Belum ada kunjungan pada periode ini.')
                expect(totals.nth(0)).to_have_text('0')
                expect(page.locator('#driverActions')).to_be_visible()
                expect(page.locator('#driverPendingCommissions')).to_contain_text('(1)')
                expect(page.locator('#driverSettingsDialog')).to_be_hidden()
                for setting in ('Profil Driver', 'Ganti Email', 'Ganti WhatsApp', 'Ganti Password', 'Status Akun'):
                    page.locator('#driverSettings summary').click()
                    page.locator('#driverSettings').get_by_role('button', name=setting, exact=True).click()
                    expect(page.locator('#driverSettingsTitle')).to_have_text(setting)
                    page.locator('#driverSettingsClose').click()
            if role in ['owner','admin_owner']:
                expect(page.locator('#staffDashboardTitle')).to_have_text('Dashboard Owner' if role=='owner' else 'Dashboard Admin Owner')
                if role == 'owner':
                    expect(page.locator('#adminOwnerNav')).to_be_visible()
                else:
                    expect(page.locator('#adminOwnerNav')).to_be_hidden()
                page.locator('[data-page="page-partners"]').click()
                expect(page.locator('#partnerEditor')).to_be_hidden()
                page.locator('#partnerRows').locator('button[aria-label="Aksi Mitra"]').click()
                if role == 'owner' and os.environ.get('BDG_DROPDOWN_SCREENSHOTS'):
                    page.screenshot(path=str(Path(os.environ['BDG_DROPDOWN_SCREENSHOTS']) / f"sesudah-{viewport['width']}.png"))
                page.locator('#partnerRows').get_by_role('button', name='Detail', exact=True).click()
                expect(page.locator('#staffDataDetailFields')).to_contain_text('Mitra Fixture')
                page.locator('#closeStaffDataDetail').click()
                page.locator('#partnerRows').locator('button[aria-label="Aksi Mitra"]').click()
                page.locator('#partnerRows').get_by_role('button', name='Edit', exact=True).click()
                expect(page.locator('#partner_kabupaten')).to_have_value('Kota Denpasar')
                page.locator('#partnerForm').get_by_role('button', name='Batal').click()
                expect(page.locator('#partnerEditor')).to_be_hidden()
                page.locator('#addPartnerButton').click()
                page.locator('#partner_name').fill('Mitra Modal')
                page.locator('#partner_kabupaten').select_option('Denpasar')
                page.locator('#partner_address').fill('Alamat Fixture')
                page.locator('#partner_contact_name').fill('Admin Fixture')
                page.locator('#partner_phone').fill('+62 812-3456-7890')
                page.locator('#partner_email').fill('new-partner@example.test')
                page.locator('#partnerSubmit').click()
                expect(page.locator('#partnerEditor')).to_be_hidden()
                expect(page.locator('#partnerRows')).to_contain_text('Mitra Modal')
                if role == 'owner' and viewport['width'] == 1440:
                    with page.expect_download() as directory:
                        page.locator('#exportPartners').click()
                    values = list(Path(directory.value.path()).read_bytes())
                    rows = page.evaluate('''values => {
                        const workbook = XLSX.read(new Uint8Array(values), {type:'array'});
                        return XLSX.utils.sheet_to_json(workbook.Sheets.Mitra, {header:1});
                    }''', values)
                    assert rows[0][0] == 'Nama Mitra'
                    assert any(row[0] == 'Mitra Modal' for row in rows[1:])
                page.locator('#partnerStatusFilter').select_option('pending')
                expect(page.locator('#partnerRows')).not_to_contain_text('Mitra Fixture')
                page.locator('#partnerStatusFilter').select_option('')
                recent_partner = page.locator('#partnerRows tr').filter(has_text='Mitra Modal')
                recent_partner.locator('button[aria-label="Aksi Mitra"]').click()
                recent_partner.get_by_role('button',name='Setujui').click()
                expect(recent_partner).to_contain_text('Disetujui')
                expect(recent_partner).to_contain_text('Email belum dikonfirmasi')
                recent_partner.locator('.bdg-action-toggle').click()
                expect(recent_partner.get_by_role('button',name='Kirim Ulang Email Aktivasi')).to_have_count(1)
                page.keyboard.press('Escape')
                expect(page.locator('#partnerRows').get_by_role('button',name='Tautkan Admin')).to_have_count(0)
                recent_partner.locator('.bdg-action-toggle').click()
                if role == 'owner':
                    recent_partner.get_by_role('button',name='Lihat Dashboard Mitra',exact=True).click()
                    preview = page.locator('#ownerPreviewDialog')
                    expect(preview.get_by_role('heading',name='Mitra Modal',exact=True)).to_have_count(1)
                    expect(preview).to_contain_text('Kunjungan hari ini')
                    expect(preview.locator('.mitra-identity-card [role=status]')).to_have_text('Status: Aktif')
                    expect(preview).to_contain_text('Anda sedang melihat sebagai Mitra')
                    preview.get_by_role('button',name='Kembali ke Dashboard Owner').click()
                    page.locator('[data-page="page-partners"]').click()
                    expect(recent_partner).to_be_visible()
                    recent_partner.locator('.bdg-action-toggle').click()
                    recent_partner.get_by_role('button',name='Hapus Permanen',exact=True).click()
                    deletion = page.locator('#permanentDeletionDialog')
                    expect(deletion.get_by_role('button',name='Hapus Permanen')).to_be_disabled()
                    deletion.get_by_label('Ketik HAPUS untuk mengonfirmasi').fill('HAPUS')
                    deletion.get_by_role('button',name='Hapus Permanen').click()
                    expect(page.locator('#partnerListMessage')).to_contain_text('Mitra berhasil dihapus permanen')
                    expect(recent_partner).to_have_count(0)
                    assert any(name=='erase_bdg_account' and payload.get('p_confirmation')=='HAPUS'
                               and payload['p_target']==visit for name,payload in calls)
                else:
                    expect(recent_partner.get_by_role('button',name='Hapus Permanen',exact=True)).to_have_count(0)
                if role == 'owner':
                    page.locator('#adminOwnerNav').click()
                    expect(page.locator('#adminEditor')).to_be_hidden()
                    page.locator('#addAdminButton').click()
                    for email, phrase in [(' DRIVER@EXAMPLE.TEST ','sebagai Driver'),('mitra@example.test','sebagai Admin Mitra'),
                                          ('owner@example.test','merupakan akun Owner')]:
                        page.locator('#adminCandidate').fill(email)
                        page.locator('#assignAdminButton').click()
                        expect(page.locator('#adminAccountResult')).to_contain_text(phrase)
                        if 'sebagai' in phrase:
                            expect(page.get_by_role('button',name='Tunjuk sebagai Admin Owner')).to_be_disabled()
                    page.locator('#adminCandidate').fill('network@example.test')
                    page.locator('#assignAdminButton').click()
                    expect(page.locator('#adminEditorMessage')).to_contain_text('Gagal memeriksa email')
                    expect(page.get_by_role('button',name='Daftarkan Admin Owner Baru')).to_have_count(0)
                    page.locator('#adminCandidate').fill(' CANDIDATE@example.test ')
                    page.locator('#assignAdminButton').click()
                    page.get_by_role('button',name='Daftarkan Admin Owner Baru').click()
                    page.locator('#newAdminName').fill('Admin Fixture')
                    page.locator('#newAdminPhone').fill('+62 812-3450-0022')
                    page.locator('#newAdminAddress').fill('Gianyar')
                    page.locator('#newAdminPassword').fill('Temporary-123!')
                    page.locator('#toggleNewAdminPassword').click()
                    expect(page.locator('#newAdminPassword')).to_have_attribute('type','text')
                    page.locator('#toggleNewAdminPassword').click()
                    page.locator('#newAdminConfirmation').fill('Wrong-password')
                    page.locator('#assignAdminButton').click()
                    expect(page.locator('#adminEditorMessage')).to_contain_text('konfirmasi password')
                    page.locator('#newAdminConfirmation').fill('Temporary-123!')
                    page.locator('#assignAdminButton').click()
                    expect(page.locator('#adminEditor')).to_be_hidden()
                    expect(page.locator('#adminRows')).to_contain_text('Menunggu Aktivasi')
                    page.locator('#adminSearch').fill('candidate')
                    page.locator("#adminRows .bdg-action-toggle").click()
                    expect(page.locator('#adminRows').get_by_role('button',name='Kirim Ulang Undangan')).to_have_count(0)
                    page.locator('#adminRows').get_by_role('button',name='Detail').click()
                    expect(page.locator('#staffDataDetailFields')).to_contain_text('Admin Owner')
                    page.locator('#closeStaffDataDetail').click()
                    page.locator('#addAdminButton').click()
                    page.locator('#adminCandidate').fill('candidate@example.test')
                    page.locator('#assignAdminButton').click()
                    expect(page.locator('#adminAccountResult')).to_contain_text('sudah terdaftar sebagai Admin Owner')
                    page.get_by_role('button',name='Lihat Detail Admin Owner').click()
                    page.locator('#closeStaffDataDetail').click()
                    admin_row = page.locator('#adminRows tr')
                    admin_row.locator('.bdg-action-toggle').click()
                    admin_row.get_by_role('button',name='Edit',exact=True).click()
                    edit_dialog = page.get_by_role('dialog').filter(has_text='Edit Admin Owner')
                    expect(edit_dialog.get_by_label('Nama lengkap')).to_have_value('Admin Fixture')
                    edit_dialog.get_by_role('button',name='Exit').click()
                    expect(edit_dialog).to_have_count(0)
                    admin_row.locator('.bdg-action-toggle').click()
                    admin_row.get_by_role('button',name='Edit',exact=True).click()
                    edit_dialog.get_by_label('Nama lengkap').fill('Admin Diperbarui')
                    edit_dialog.get_by_label('Alamat').fill('Alamat Pengujian')
                    edit_dialog.get_by_role('button',name='Simpan Perubahan').click()
                    expect(admin_row).to_contain_text('Admin Diperbarui')
                    admin_row.locator('.bdg-action-toggle').click()
                    admin_row.get_by_role('button',name='Hapus Permanen',exact=True).click()
                    delete_dialog = page.locator('#permanentDeletionDialog')
                    expect(delete_dialog).to_contain_text('candidate@example.test')
                    delete_dialog.get_by_role('button',name='Batal').click()
                    expect(admin_row).to_have_count(1)
                    admin_row.locator('.bdg-action-toggle').click()
                    admin_row.get_by_role('button',name='Hapus Permanen',exact=True).click()
                    delete_dialog.get_by_label('Ketik HAPUS untuk mengonfirmasi').fill('HAPUS')
                    delete_dialog.get_by_role('button',name='Hapus Permanen').click()
                    expect(admin_row).to_have_count(0)
                page.get_by_role('button', name='Klaim Driver').click()
                expect(page.locator('#staffClaims')).to_contain_text('driver@example.test')
                page.get_by_role('button', name='Setujui klaim').click()
                expect(page.locator('#staffClaims')).to_contain_text('Disetujui')
                page.locator('[data-page="page-visits"]').click()
                expect(page.locator('#ownerVisits')).to_contain_text('Driver Fixture')
                page.locator('[data-page="page-reports"]').click()
                report = '#ownerReport'
                page.locator('[data-page="page-drivers"]').click()
                for keyword in ['I WAYAN SURYA','i wayan surya','Wayan  Sur','081234500022','+62 812-3450-0022']:
                    page.locator('#search').fill(keyword)
                    expect(page.locator('#driverRows')).to_contain_text('Menunggu')
                page.locator('#driverRows button[aria-label="Aksi Driver"]').click()
                if role == 'owner':
                    page.locator('#driverRows').get_by_role('button',name='Hapus Permanen',exact=True).click()
                    deletion = page.locator('#permanentDeletionDialog')
                    expect(deletion).to_contain_text('I Wayan')
                    deletion.get_by_role('button',name='Batal').click()
                    page.locator('#driverRows button[aria-label="Aksi Driver"]').click()
                else:
                    expect(page.locator('#driverRows').get_by_role('button',name='Hapus Permanen',exact=True)).to_have_count(0)
                page.locator('#driverRows').get_by_role('button', name='Detail').click()
                expect(page.locator('#detailAccount')).to_have_text('Belum Terhubung')
                expect(page.locator('#driverProvenance')).to_contain_text('Ditambahkan oleh Admin Mitra')
                expect(page.locator('#detailRegistered')).to_contain_text('WITA')
                expect(page.locator('#detailStatus')).to_have_text('Menunggu')
                if role == 'owner':
                    page.get_by_role('button',name='Aktifkan Driver',exact=True).click()
                    page.locator('#driverStatusCancel').click()
                    expect(page.locator('#detailStatus')).to_have_text('Menunggu')
                    page.get_by_role('button',name='Aktifkan Driver',exact=True).click()
                    page.locator('#driverStatusConfirm').click()
                    expect(page.locator('#detailStatus')).to_have_text('Aktif')
                    expect(page.locator('#totalDriverActive')).to_have_text('1')
                    page.get_by_role('button',name='Nonaktifkan Driver',exact=True).click()
                    page.locator('#driverStatusConfirm').click()
                    expect(page.locator('#detailStatus')).to_have_text('Aktif')
                    page.locator('#driverStatusCancel').click()
                    expect(page.locator('#detailStatus')).to_have_text('Aktif')
                    page.get_by_role('button',name='Nonaktifkan Driver',exact=True).click()
                    page.locator('#driverStatusReason').fill('Dokumen belum lengkap')
                    page.locator('#driverStatusConfirm').click()
                    expect(page.locator('#detailStatus')).to_have_text('Tidak Aktif')
                    expect(page.locator('#driverStatusHistory')).to_contain_text('Dokumen belum lengkap')
                    page.get_by_role('button',name='Aktifkan Kembali',exact=True).click()
                    page.locator('#driverStatusConfirm').click()
                    expect(page.locator('#detailStatus')).to_have_text('Aktif')
                    expect(page.locator('#driverStatusHistory')).to_contain_text('Dokumen belum lengkap')
                else:
                    expect(page.locator('#driverStatusAction')).to_be_hidden()

                page.locator('#driverDetailModal').get_by_role('button', name='TUTUP').click()
                page.locator('#driverStatusFilter').select_option('Tidak Aktif')
                expect(page.locator('#driverRows')).to_contain_text('Data tidak ditemukan')
                page.locator('#driverStatusFilter').select_option(driver_state['status'])
                expect(page.locator('#driverRows')).to_contain_text('I Wayan')
                page.locator('#driverStatusFilter').select_option('')
                expect(page.locator('#driverEditor')).to_be_hidden()
                page.locator('#driverRows button[aria-label="Aksi Driver"]').click()
                page.locator('#driverRows').get_by_role('button',name='Edit').click()
                expect(page.locator('#formTitle')).to_have_text('Edit Data Driver')
                expect(page.locator('#nama')).to_have_value('I Wayan  Surya')
                expect(page.locator('#kabupaten')).to_have_value('Kota Denpasar')
                page.locator('#alamat').fill('Perubahan sementara')
                dialog_choices['discard'] = False
                page.locator('#driverEditor').get_by_role('button',name='Tutup').click()
                expect(page.locator('#driverEditor')).to_be_visible()
                dialog_choices['discard'] = True
                page.keyboard.press('Escape')
                expect(page.locator('#driverEditor')).to_be_hidden()
                page.locator('#driverRows button[aria-label="Aksi Driver"]').click()
                page.locator('#driverRows').get_by_role('button',name='Edit').click()
                page.locator('#alamat').fill('Alamat disimpan')
                page.locator('#saveButton').click()
                expect(page.locator('#driverEditor')).to_be_hidden()
                page.locator('#addDriverButton').click()
                expect(page.locator('#driverId')).to_have_value('')
                expect(page.locator('#formTitle')).to_have_text('Tambah Driver Baru')
                page.locator('#nama').fill('Gagal Fixture')
                page.locator('#whatsapp').fill('081234500025')
                page.locator('#saveButton').click()
                expect(page.locator('#formMessage')).to_contain_text('Simulasi gagal simpan')
                expect(page.locator('#nama')).to_have_value('Gagal Fixture')
                page.locator('#nama').fill('Driver Modal')
                page.locator('#driverForm').evaluate('(form) => { form.requestSubmit(); form.requestSubmit(); }')
                expect(page.locator('#driverEditor')).to_be_hidden()
                page.locator('#search').fill('Driver Modal')
                expect(page.locator('#driverRows')).to_contain_text('Driver Modal')
                if role == 'owner' and viewport['width'] == 1440:
                    with page.expect_download() as directory:
                        page.locator('#exportDrivers').click()
                    values = list(Path(directory.value.path()).read_bytes())
                    rows = page.evaluate('''values => {
                        const workbook = XLSX.read(new Uint8Array(values), {type:'array'});
                        return XLSX.utils.sheet_to_json(workbook.Sheets.Driver, {header:1});
                    }''', values)
                    assert rows[0][0] == 'Nama Driver'
                    assert any(row[0] == 'Driver Modal' for row in rows[1:])
                assert sum(name == 'drivers' and isinstance(payload,list) and payload[0]['name'] == 'Driver Modal'
                           for name,payload in calls) == 1
                page.locator('#addDriverButton').click()
                page.locator('#nama').fill('Draft pindah halaman')
                page.evaluate("showPage('page-dashboard')")
                expect(page.locator('#driverEditor')).to_be_hidden()
                expect(page.locator('#page-dashboard')).to_be_visible()
                page.locator('[data-page="page-drivers"]').click()
                expect(page.locator('#driverEditor')).to_be_hidden()
                file = page.evaluate("""() => {
                  const wb = XLSX.utils.book_new();
                  const ws = XLSX.utils.aoa_to_sheet([['Nama Driver','WhatsApp','Nomor SIM / KTP','Nomor Polisi'],['  i WAYAN  surya ',8123456789,'000123','dk  1234 ab'],['B','+62 812-3456-7890'],['Invalid','abc']]);
                  XLSX.utils.book_append_sheet(wb,ws,'Drivers');
                  return Array.from(new Uint8Array(XLSX.write(wb,{bookType:'xlsx',type:'array'})));
                }""")
                page.locator('#excelFile').set_input_files({'name':'fixtures.xlsx','mimeType':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','buffer':bytes(file)})
                expect(page.locator('#excelPreview')).to_contain_text('2 data siap diimpor')
                page.get_by_role('button', name='MULAI IMPORT KE DATABASE').click()
                expect(page.locator('#excelPreview')).to_contain_text('Baru: 2')
                assert any(name == 'import_drivers' and any(
                    row['phone'] == '628123456789' and row['name'] == 'I Wayan Surya'
                    and row['license_no'] == '000123' and row['plate_no'] == 'DK 1234 AB'
                    for row in payload['p_rows']) for name,payload in calls)
                if role == 'owner' and viewport['width'] == 1440:
                    large_file = page.evaluate("""() => {
                      const wb = XLSX.utils.book_new();
                      const rows = [['Nama Driver','WhatsApp'],['Invalid','abc']];
                      for (let i = 0; i < 2500; i++) rows.push(['Synthetic '+i, '08123'+String(i).padStart(7,'0')]);
                      XLSX.utils.book_append_sheet(wb,XLSX.utils.aoa_to_sheet(rows),'Drivers');
                      return Array.from(new Uint8Array(XLSX.write(wb,{bookType:'xlsx',type:'array'})));
                    }""")
                    page.locator('#excelFile').set_input_files({'name':'large-fixture.xlsx',
                        'mimeType':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','buffer':bytes(large_file)})
                    expect(page.locator('#excelPreview')).to_contain_text('2500 data siap diimpor; 1 baris tidak valid')
                    page.get_by_role('button', name='MULAI IMPORT KE DATABASE').click()
                    expect(page.locator('#excelPreview')).to_contain_text('Progres 2500/2500')
                    expect(page.locator('#excelPreview')).to_contain_text('Import selesai')
                page.locator('[data-page="page-reports"]').click()
            elif role == 'partner_admin':
                expect(page.locator('#mitraStatus')).to_contain_text('Menunggu persetujuan')
                expect(page.locator('[data-mitra-page="mitraSearchPanel"]')).to_be_visible()
                expect(page.locator('[data-mitra-page="mitraCommissionPanel"]')).to_be_visible()
                expect(page.locator('[data-mitra-page="mitraVisits"]')).to_be_disabled()
                partner_profile['status'] = 'approved'
                page.get_by_role('button',name='Segarkan status Mitra').click()
                expect(page.locator('#mitraSummary')).to_contain_text('Kunjungan hari ini')
                page.locator('[data-mitra-page="mitraCommissionPanel"]').click()
                expect(page.locator('#mitraUndetermined')).to_contain_text('Ketik nama, WhatsApp atau kode referensi')
                page.locator('[data-mitra-page="mitraSearchPanel"]').click()
                expect(page.locator('#visitDialog')).to_be_visible()
                expect(page.locator('#visitHold')).to_have_text('Menunggu Driver/Guide')
                page.locator('#visitCancel').click()
                expect(page.locator('#waitingArrivalStatus')).to_have_text('Belum ada kedatangan tertunda.')
                for plate, reference in [('dk1234cd', '010'), ('dk5678ef', '020')]:
                    page.locator('#visitOpen').click()
                    page.locator('#visitPlate').fill(plate)
                    page.locator('#visitGuestCount').fill('3')
                    page.locator('#visitOrigin').fill('Australia')
                    page.locator('#visitReference').fill(reference)
                    page.locator('#visitHold').click()
                    expect(page.locator('#visitDialog')).to_be_hidden()
                    expect(page.locator('#waitingArrivalList')).to_contain_text(reference)
                listing = page.locator('#waitingArrivalList')
                page.locator('#waitingArrivalSearch').fill('dk1234cd')
                expect(listing.get_by_role('row')).to_have_count(1)
                expect(listing).to_contain_text('DK 1234 CD')
                listing.get_by_role('button', name='Batal Masuk').click()
                expect(listing.get_by_role('row')).to_have_count(0)
                assert not any(name == 'record_partner_visit_with_reference' for name, _ in calls)
                page.locator('#waitingArrivalSearch').fill('020')
                listing.get_by_role('button', name='Lanjut ke Tahap 2').click()
                expect(page.locator('#visitFinalCount')).to_have_value('3')
                page.locator('#visitClose').click()
                page.locator('#waitingArrivalReload').click()
                listing.get_by_role('button', name='Lanjut ke Tahap 2').click()
                page.locator('#visitFinalCount').fill('2')
                page.locator('#visitAccommodation').fill('Hotel')
                page.locator('#visitPhone').fill('08123456789')
                page.locator('#visitLookup').click()
                expect(page.locator('#visitDriverName')).to_contain_text('Driver Fixture')
                page.locator('#visitSave').click()
                bonus = page.get_by_role('dialog',name='Pencapaian bonus setelah registrasi')
                bonus.get_by_role('button',name='Lanjutkan Registrasi / Berikan Nanti').click()
                expect(listing.get_by_role('row')).to_have_count(0)
                saved = next(payload for name, payload in calls if name == 'manage_partner_arrival'
                             and payload['p_action'] == 'complete')
                assert saved['p_fields']['guest_count'] == 2 and saved['p_fields']['driver_id'] == uid
                page.locator('#waitingArrivalSearch').fill('')
                page.locator('#visitOpen').click()
                expect(page.locator('#visitDialog')).to_be_visible()
                assert page.locator('#visitDialog').evaluate('(element) => element.scrollWidth <= element.clientWidth')
                if evidence_dir and viewport['width'] == 390:
                    page.screenshot(path=str(Path(evidence_dir) / '01-tahap-kedatangan.png'))
                page.locator('#visitNext').click()
                expect(page.locator('#visitStepOne')).to_be_visible()
                page.locator('#visitPlate').fill('dk1234ab')
                page.locator('#visitGuestCount').fill('3')
                page.locator('#visitOrigin').fill('australia')
                page.locator('#visitReference').fill('001')
                page.locator('#visitNext').click()
                page.locator('#visitBack').click()
                expect(page.locator('#visitPlate')).to_have_value('DK 1234 AB')
                expect(page.locator('#visitReference')).to_have_value('001')
                page.locator('#visitNext').click()
                page.locator('#visitAccommodation').fill('Hotel')
                for phone in ['08123456789', '628123456789', '+62 812-3456-789']:
                    page.locator('#visitPhone').fill(phone)
                    page.locator('#visitLookup').click()
                    expect(page.locator('#visitDriverName')).to_contain_text('Driver Fixture')
                if evidence_dir and viewport['width'] == 390:
                    page.screenshot(path=str(Path(evidence_dir) / '02-identifikasi-driver.png'))
                page.locator('#visitPhone').fill('08123456780')
                page.locator('#visitLookup').click()
                expect(page.locator('#visitMessage')).to_contain_text('Pencarian gagal')
                expect(page.locator('#visitAddDriver')).to_be_hidden()
                page.locator('#visitPhone').fill('081234500022')
                page.locator('#visitLookup').click()
                page.locator('#visitAddDriver').click()
                expect(page.locator('#mitraDriver_phone')).to_have_value('6281234500022')
                expect(page.locator('#mitraDriver_plate_no')).to_have_value('DK 1234 AB')
                page.locator('#mitraDriver_name').fill('Driver Baru')
                page.locator('#mitraDriver_license_no').fill('0012345678901234')
                intake = page.locator('#visitIntake form')
                consent = intake.locator('input[type=checkbox]')
                save_driver = intake.get_by_role('button', name='Simpan & Lanjutkan Registrasi')
                expect(save_driver).to_be_disabled()
                if evidence_dir and viewport['width'] == 390:
                    page.screenshot(path=str(Path(evidence_dir) / '03-daftar-driver.png'))
                consent.check()
                expect(save_driver).to_be_enabled()
                intake.evaluate('(form) => { form.requestSubmit(); form.requestSubmit(); }')
                expect(page.locator('#visitDriverName')).to_contain_text('Driver Baru')
                expect(page.locator('#visitAccommodation')).to_have_value('Hotel')
                assert sum(name == 'partner_add_driver' for name, _ in calls) == 1
                page.locator('#visitSave').click()
                expect(page.locator('#visitMessage')).to_contain_text('Gagal menyimpan')
                expect(page.locator('#visitAccommodation')).to_have_value('Hotel')
                page.locator('#visitSave').click()
                bonus = page.get_by_role('dialog',name='Pencapaian bonus setelah registrasi')
                expect(bonus).to_contain_text('Target tercapai')
                assert not any(name == 'bdg_pay_bonus' for name, _ in calls)
                bonus.get_by_role('button',name='Lanjutkan Registrasi / Berikan Nanti').click()
                expect(page.locator('#mitraMessage')).to_contain_text('Registrasi berhasil disimpan')
                if evidence_dir and viewport['width'] == 390:
                    page.screenshot(path=str(Path(evidence_dir) / '04-registrasi-berhasil.png'))
                assert any(name == 'record_partner_visit_with_reference' and payload['p_partner_id'] == partner
                           and payload['p_amount'] is None and payload['p_reference_code'] == '001'
                           and payload['p_arrival_plate_no'] == 'DK 1234 AB' for name, payload in calls)
                page.locator('[data-mitra-page="mitraCommissionPanel"]').click()
                page.locator('#mitraCommissionKeyword').fill('Driver Fixture')
                page.locator('#mitraUndetermined .bdg-action-toggle').click()
                page.locator('#mitraUndetermined').get_by_role('button', name='Tidak Ada Komisi').click()
                expect(page.locator('#mitraMessage')).to_contain_text('Status komisi berhasil diperbarui')
                assert any(name == 'set_visit_commission_payment' and payload['p_no_commission'] is True
                           for name, payload in calls)
                page.locator('#mitraAllToggle').click()
                all_registrations = page.locator('#mitraAllRegistrations')
                all_registrations.get_by_role('button',name='Aksi komisi',exact=True).click()
                expect(all_registrations.get_by_role('button',name='Input Komisi',exact=True)).to_be_visible()
                page.keyboard.press('Escape')
                expect(all_registrations.get_by_role('button',name='Input Komisi',exact=True)).to_be_hidden()

                page.locator('[data-mitra-page="mitraReport"]').click()
                report = '#mitraReport'
                expect(page.locator(report)).to_contain_text('Jumlah kunjungan: 1')
                assert any(name == 'operational_report' and payload['p_partner_id'] == partner for name,payload in calls)
            else:
                page.locator('#driverSettings summary').click()
                page.get_by_role('button', name='Status Akun', exact=True).click()
                expect(page.locator('#driverClaims')).to_contain_text('Menunggu verifikasi')
                page.locator('#driverSettingsClose').click()
                page.locator('#driverPendingCommissions').click()
                with page.expect_request(lambda request: request.method == 'POST' and
                                         request.url.endswith('/rpc/decide_commission_correction')) as decision:
                    page.get_by_role('button', name='Setujui koreksi').click()
                assert decision.value.post_data_json['p_accept'] is True
                expect(page.locator('#driverCommissionList')).to_contain_text('Driver Fixture')
                report = None
            if report:
                if role != 'partner_admin':
                    page.locator(report).get_by_label('Periode').select_option('day')
                expect(page.locator(report)).to_contain_text('120.000')
                with page.expect_download() as info:
                    page.locator(report).get_by_role('button',name='Ekspor Excel').click()
                assert info.value.suggested_filename.startswith('laporan-' if role == 'partner_admin' else 'laporan-harian-')
                exported = page.evaluate("""({values,sheet}) => {
                    const workbook = XLSX.read(new Uint8Array(values), {type:'array'});
                    return XLSX.utils.sheet_to_json(workbook.Sheets[sheet],{header:1});
                }""", {'values':list(Path(info.value.path()).read_bytes()),
                       'sheet':'Laporan' if role == 'partner_admin' else 'Aktivitas'})
                expected = ([today_wita,'REF-1','Driver Fixture','628123456789',3,120000,'Paid']
                            if role == 'partner_admin' else ['2026-11',1,3,1,0,120000,0,100000,20000])
                assert exported[1] == expected, exported
            if role == 'partner_admin':
                page.locator('#mitraLogout').click()
                expect(page.locator('#partnerDashboard')).to_be_hidden()
                mitra_account.update(id="00000000-0000-0000-0000-000000000202",email="second-mitra@example.test")
                partner_profile.update(id="10000000-0000-0000-0000-000000000202",name="Mitra Kedua",
                                       address="Jalan Mitra Kedua, Singaraja")
                page.locator('#email').fill(mitra_account['email'])
                page.locator('#password').fill('fixture-password')
                page.locator('#loginButton').click()
                expect(page.locator('#mitraIdentityName')).to_have_text('Mitra Kedua')
                expect(page.locator('#mitraIdentityAddress')).to_have_text('Jalan Mitra Kedua, Singaraja')
                expect(page.locator('.mitra-identity-card')).not_to_contain_text('UC SILVER Uji')
                partner_profile.update(name=" ",address=" ")
                page.reload()
                expect(page.locator('#mitraIdentityName')).to_have_text('Profil Mitra')
                expect(page.locator('#mitraIdentityAddress')).to_have_text('Alamat belum diisi')
            if role == 'owner':
                assert page.evaluate('''Promise.race([
                  navigator.serviceWorker.ready.then(reg => Boolean(reg.active)),
                  new Promise(resolve => setTimeout(() => resolve(false), 5000))
                ])''')
                page.evaluate("""() => {
                    const dialog = document.createElement('dialog');
                    dialog.id = 'test-action-dialog';
                    dialog.style.cssText = 'width:min(320px,90vw);max-height:90vh;position:fixed;top:auto;bottom:8px;margin:0 auto';
                    const wrapper = document.createElement('div');
                    wrapper.style.cssText = 'height:210px;overflow:auto';
                    const table = wrapper.appendChild(document.createElement('table'));
                    for (let index = 0; index < 25; index++) {
                      const row = table.insertRow();
                      row.insertCell().textContent = 'Baris ' + index;
                      const disabled = operationButton('Tidak tersedia', () => { window.testWrongAction = true; });
                      disabled.disabled = true;
                      row.insertCell().append(actionMenu('Aksi uji ' + index, [
                        disabled, operationButton('Lihat Dashboard Admin Owner dengan label panjang', () => {}),
                        operationButton('Hapus', () => { window.testAction = index; })
                      ]));
                    }
                    dialog.append(wrapper);
                    document.body.append(dialog);
                    dialog.showModal();
                }""")
                modal = page.locator('#test-action-dialog')
                first = modal.get_by_role('button',name='Aksi uji 0',exact=True)
                second = modal.get_by_role('button',name='Aksi uji 1',exact=True)
                initial = modal.locator('tr').first.bounding_box()
                initial_width = page.evaluate('document.documentElement.scrollWidth')
                first.press('ArrowDown')
                expect(modal.get_by_role('button',name='Lihat Dashboard Admin Owner dengan label panjang')).to_be_focused()
                current_row = modal.locator("tr").first.bounding_box()
                assert (current_row["height"],current_row["width"]) == (initial["height"],initial["width"]), (current_row,initial)
                assert page.evaluate('document.documentElement.scrollWidth') == initial_width
                panel = modal.get_by_role('group',name='Aksi uji 0',exact=True)
                bounds = panel.bounding_box()
                assert 110 <= bounds['width'] <= 180
                assert bounds['x'] >= 0 and bounds['x'] + bounds['width'] <= viewport['width']
                assert bounds['y'] >= 0 and bounds['y'] + bounds['height'] <= viewport['height']
                expect(panel.get_by_role('button',name='Tidak tersedia')).to_be_disabled()
                page.keyboard.press('Escape')
                expect(first).to_be_focused()
                expect(modal).to_be_visible()
                expect(panel).to_be_hidden()
                first.click()
                second.press('Enter')
                expect(panel).to_be_hidden()
                expect(second).to_have_attribute('aria-expanded','true')
                modal.locator('tr').first.locator('td').first.click()
                expect(second).to_have_attribute('aria-expanded','false')
                last = modal.get_by_role('button',name='Aksi uji 24',exact=True)
                last.scroll_into_view_if_needed()
                last.press('ArrowUp')
                last_panel = modal.get_by_role('group',name='Aksi uji 24',exact=True).bounding_box()
                assert last_panel['y'] + last_panel['height'] <= last.bounding_box()['y']
                expect(modal.get_by_role('button',name='Hapus',exact=True)).to_be_focused()
                page.keyboard.press('Enter')
                assert page.evaluate('window.testAction === 24 && !window.testWrongAction')
                expect(last).to_have_attribute('aria-expanded','false')
                modal.evaluate('dialog => { dialog.close(); dialog.remove(); }')
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth'), (role,viewport)
            print(role, viewport['width'], 'OK')
            page.close()
    assert not errors, errors
