import os
import re
from pathlib import Path
from subprocess import check_output
from playwright.sync_api import sync_playwright, expect

root = Path(__file__).resolve().parents[1]
app_url = os.environ.get("BDG_TEST_URL", "http://127.0.0.1:8765/")
assets = {}
for url in re.findall(r'<script src="(https://[^"]+)"', (root / "index.html").read_text()):
    assets[url] = check_output(["curl", "-fsSL", "--max-time", "25", url])
uid = '00000000-0000-0000-0000-000000000001'
partner = '10000000-0000-0000-0000-000000000001'
visit = '20000000-0000-0000-0000-000000000001'
commission = '30000000-0000-0000-0000-000000000001'
correction = '40000000-0000-0000-0000-000000000001'
errors = []
with sync_playwright() as playwright:
    browser = playwright.chromium.launch(executable_path=os.environ.get('BDG_CHROMIUM'), args=['--no-sandbox'])
    for viewport in [{'width': 1440, 'height': 900}, {'width': 390, 'height': 844}]:
        for role in ['owner', 'admin_owner', 'partner_admin', 'driver']:
            page = browser.new_page(viewport=viewport, accept_downloads=True)
            page.on('pageerror', lambda error: errors.append(str(error)))
            page.on('dialog', lambda dialog: dialog.accept('admin@example.test') if dialog.type == 'prompt' else dialog.accept())
            calls = []
            driver_state = {"status":"Menunggu"}
            status_history = []
            partner_profile = {"registered": role != "partner_admin", "status": "pending"}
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
                    return route.fulfill(status=204, headers={**headers, 'access-control-allow-methods':'GET,POST,HEAD,OPTIONS', 'access-control-allow-headers':'*'})
                record = {'id': uid, 'email': 'fixture@example.test'}
                if path == 'token':
                    result = {'access_token': 'a.b.c', 'refresh_token': 'refresh', 'token_type': 'bearer', 'expires_in': 3600, 'user': record}
                elif path == 'signup':
                    result = record
                elif path == 'user':
                    result = record
                elif path == 'profiles':
                    result = {'role': role, 'full_name':'Akun Fixture','whatsapp':'628123456789'}
                elif path == 'list_driver_claim_review':
                    result = [claim]
                elif path == 'approve_driver_claim':
                    claim['status'] = 'approved'
                    result = None
                elif path == 'driver_claims':
                    result = [claim]
                elif path == 'drivers':
                    result = [{'id':uid,'name':'I Wayan  Surya','phone':'6281234500022','status':driver_state['status'],'created_at':'2026-11-28T05:00:00Z'}] if role in ['owner','admin_owner'] else []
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
                    result = [{'partner_id':partner}] if partner_profile['registered'] else []
                elif path == 'partners':
                    result = {'id':partner,'name':'Mitra Fixture','status':partner_profile['status'] if role == 'partner_admin' else 'approved','kabupaten':'Kota Denpasar'}
                    if role in ['owner','admin_owner']:
                        result = [result]
                elif path == 'register_partner':
                    partner_profile['registered'] = True
                    result = partner
                elif path == 'staff_link_partner_admin':
                    result = None
                elif path == 'search_drivers' and request.post_data_json['p_keyword'] == 'gangguan':
                    return route.fulfill(status=503, headers=headers, json={'message':'Koneksi gagal'})
                elif path == 'search_drivers' and request.post_data_json['p_keyword'] in ['driver baru', '6281234500022']:
                    result = []
                elif path == 'partner_add_driver':
                    result = uid
                elif path == 'search_drivers':
                    result = [{'driver_id':uid,'name':'Driver Fixture','phone':'628123456789','status':'Aktif'}]
                elif path == 'record_partner_visit':
                    result = visit
                elif path == 'partner_visit_rows':
                    result = [{'id':visit,'driver_name':'Driver Fixture','guest_count':3,
                               'visit_date':'2026-11-28','commission_status':'undetermined'}]
                elif path == 'set_visit_commission':
                    result = None
                elif path == 'visits':
                    result = [{'id':visit,'visit_date':'2026-11-28','partners':{'name':'Mitra Fixture'},'drivers':{'name':'Driver Fixture'},'guest_count':3}]
                elif path == 'list_commission_management':
                    result = [{'id':commission,'visit_id':visit,'driver':'Driver Fixture','linked':role=='driver',
                               'partner':'Mitra Fixture','status':'paid','amount':100000,
                               'corrections':[{'id':correction,'old_amount':100000,'new_amount':120000,'status':'pending','reason':'Fixture'}]}]
                elif path == 'operational_report':
                    result = {'series':[{'period':'2026-11','visits':1,'guests':3,'undetermined':1,'no_commission':0,
                                        'commission':120000,'unpaid':0,'paid':100000,'corrections':20000}],
                              'payments':[{'date':'2026-11-28','partner':'Mitra Fixture','driver':'Driver Fixture',
                                           'amount':100000,'correction':20000}]}
                elif path == 'import_drivers':
                    result = [{'inserted':2,'updated':0,'skipped':0}]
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
                expect(page.locator('#signupVerificationHelp')).to_contain_text('tautan di email')
                page.locator('#email').fill('signup@example.test')
                page.locator('#password').fill('fixture-password')
                page.locator('#confirmPassword').fill('fixture-password')
                page.locator('#signupName').fill('Driver Fixture')
                page.locator('#signupWhatsApp').fill('0812-3456-7890')
                page.locator('#signupButton').click()
                expect(page.locator('#loginMessage')).to_contain_text('tautan konfirmasi')
                registration = next(payload for name, payload in calls if name == 'signup')
                assert registration['email'] == 'signup@example.test'
                assert registration['data']['whatsapp'] == '6281234567890'
                assert 'phone' not in registration
            page.locator('#email').fill('fixture@example.test')
            page.locator('#password').fill('example-password')
            page.locator('#loginButton').click()
            if role in ['owner','admin_owner']:
                expect(page.locator('#staffDashboardTitle')).to_have_text('Dashboard Owner' if role=='owner' else 'Dashboard Admin Owner')
                if role == 'owner':
                    expect(page.locator('#adminOwnerNav')).to_be_visible()
                else:
                    expect(page.locator('#adminOwnerNav')).to_be_hidden()
                page.locator('[data-page="page-partners"]').click()
                page.get_by_role('button', name='Detail / Edit').click()
                expect(page.locator('#partner_kabupaten')).to_have_value('Kota Denpasar')
                page.locator('#partnerForm').get_by_role('button', name='Batal').click()
                expect(page.locator('#partner_kabupaten')).to_have_value('')
                page.get_by_role('button', name='Tautkan Admin').click()
                expect(page.locator('#partnerListMessage')).to_contain_text('berhasil ditautkan')
                assert any(name == 'staff_link_partner_admin' and payload['p_partner_id'] == partner
                           for name, payload in calls)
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
                file = page.evaluate("""() => {
                  const wb = XLSX.utils.book_new();
                  const ws = XLSX.utils.aoa_to_sheet([['Nama Driver','WhatsApp'],['A',8123456789],['B','+62 812-3456-7890'],['Invalid','abc']]);
                  XLSX.utils.book_append_sheet(wb,ws,'Drivers');
                  return Array.from(new Uint8Array(XLSX.write(wb,{bookType:'xlsx',type:'array'})));
                }""")
                page.locator('#excelFile').set_input_files({'name':'fixtures.xlsx','mimeType':'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','buffer':bytes(file)})
                expect(page.locator('#excelPreview')).to_contain_text('2 data siap diimpor')
                page.get_by_role('button', name='MULAI IMPORT KE DATABASE').click()
                expect(page.locator('#excelPreview')).to_contain_text('Baru: 2')
                assert any(name == 'import_drivers' and payload['p_rows'][0]['phone'] == '628123456789' for name,payload in calls)
                page.locator('[data-page="page-reports"]').click()
            elif role == 'partner_admin':
                expect(page.locator('#mitraCreateProfile')).to_be_visible()
                expect(page.locator('#mitraForm')).to_be_hidden()
                page.locator('#mitraCreateProfile').click()
                page.locator('#mitra_name').fill('Mitra Fixture')
                page.locator('#mitra_kabupaten').select_option('Denpasar')
                page.locator('#mitraSave').click()
                expect(page.locator('#mitraStatus')).to_contain_text('Menunggu persetujuan')
                expect(page.locator('#mitraCreateProfile')).to_be_hidden()
                expect(page.locator('#mitraForm')).to_be_hidden()
                expect(page.locator('[data-mitra-page="mitraSearchPanel"]')).to_be_hidden()
                partner_profile['status'] = 'approved'
                page.locator('#mitraReload').click()
                expect(page.locator('#mitraSummary')).to_contain_text('Kunjungan hari ini')
                page.locator('[data-mitra-page="mitraVisits"]').click()
                expect(page.locator('#mitraVisits')).to_contain_text('Driver Fixture')
                page.locator('[data-mitra-page="mitraProfilePanel"]').click()
                page.locator('#mitraEditProfile').click()
                expect(page.locator('#mitra_kabupaten')).to_have_value('Kota Denpasar')
                page.locator('#mitra_kabupaten').select_option('Denpasar')
                page.locator('#mitraSave').click()
                expect(page.locator('#mitraForm')).to_be_hidden()
                assert any(name == 'update_partner_profile' and payload['p_kabupaten'] == 'Denpasar'
                           for name, payload in calls)
                page.locator('[data-mitra-page="mitraCommissionPanel"]').click()
                expect(page.locator('#mitraCommissionList')).to_contain_text('belum memiliki akun Bali Driver & Guide yang terhubung')
                page.locator('[data-mitra-page="mitraSearchPanel"]').click()
                page.locator('#mitraKeyword').fill('gangguan')
                page.get_by_role('button', name='Cari Driver').click()
                expect(page.locator('#mitraSearchMessage')).to_contain_text('Koneksi gagal')
                expect(page.locator('#mitraAddDriver')).to_be_hidden()
                page.locator('#mitraKeyword').fill('Driver   Baru')
                page.get_by_role('button', name='Cari Driver').click()
                page.locator('#mitraAddDriver').click()
                expect(page.locator('#mitraDriver_name')).to_have_value('Driver Baru')
                page.locator('#mitraDriverIntake').get_by_role('button', name='Batal').click()
                expect(page.locator('#mitraDriver_name')).to_be_hidden()
                page.locator('#mitraKeyword').fill('+62 812-3450-0022')
                page.get_by_role('button', name='Cari Driver').click()
                page.locator('#mitraAddDriver').click()
                expect(page.locator('#mitraDriver_phone')).to_have_value('6281234500022')
                page.locator('#mitraDriver_name').fill('Driver Baru')
                page.locator('#mitraDriver_kabupaten').select_option('Denpasar')
                page.locator('#mitraDriverIntake input[type=checkbox]').check()
                page.locator('#mitraDriverIntake form').evaluate('(form) => { form.requestSubmit(); form.requestSubmit(); }')
                expect(page.locator('#visitDriverName')).to_contain_text('Driver Baru')
                expect(page.locator('#mitraDriver_name')).to_be_hidden()
                assert sum(name == 'partner_add_driver' for name, _ in calls) == 1
                page.locator('#mitraKeyword').fill('Driver Fixture')
                page.get_by_role('button', name='Cari Driver').click()
                page.locator('#mitraSearchRows').get_by_role('button', name='Catat Kunjungan').click()
                page.locator('#visitGuestCount').fill('3')
                page.locator('#visitOrigin').fill('Asal')
                page.locator('#visitAccommodation').fill('Hotel')
                page.locator('#visitSave').click()
                expect(page.locator('#mitraMessage')).to_contain_text('Komisi belum ditentukan')
                assert any(name == 'record_partner_visit' and payload['p_partner_id'] == partner and payload['p_amount'] is None
                           for name, payload in calls)
                expect(page.locator('#mitraToday')).to_be_visible()
                page.locator('#mitraToday').get_by_role('button', name='Tidak Ada Komisi').click()
                expect(page.locator('#mitraMessage')).to_contain_text('Status komisi berhasil diperbarui')
                assert any(name == 'set_visit_commission' and payload['p_no_commission'] is True
                           for name, payload in calls)
                page.locator('[data-mitra-page="mitraReport"]').click()
                report = '#mitraReport'
                expect(page.locator(report)).to_contain_text('Riwayat pembayaran')
                assert any(name == 'operational_report' and payload['p_partner_id'] == partner for name,payload in calls)
            else:
                expect(page.locator('#driverClaims')).to_contain_text('Menunggu verifikasi')
                page.get_by_role('button', name='Setujui koreksi').click()
                expect(page.locator('#driverCommissionList')).to_contain_text('Driver Fixture')
                assert any(name == 'decide_commission_correction' and payload['p_accept'] for name,payload in calls)
                report = None
            if report:
                page.locator(report).get_by_label('Periode').select_option('day')
                expect(page.locator(report)).to_contain_text('120.000')
                with page.expect_download() as info:
                    page.locator(report).get_by_role('button',name='Ekspor Excel').click()
                assert info.value.suggested_filename.startswith('laporan-harian-')
                exported = page.evaluate("""values => {
                    const workbook = XLSX.read(new Uint8Array(values), {type:'array'});
                    return XLSX.utils.sheet_to_json(workbook.Sheets.Aktivitas,{header:1});
                }""", list(Path(info.value.path()).read_bytes()))
                assert exported[1] == ['2026-11',1,3,1,0,120000,0,100000,20000], exported
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth'), (role,viewport)
            print(role, viewport['width'], 'OK')
            page.close()
    assert not errors, errors
