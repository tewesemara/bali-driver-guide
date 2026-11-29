# BDG Repair Report

## Ruang lingkup dan cadangan

- Baseline GitHub `96ead777152be328cfe1d4652886143c283b89f7` pada `main`.
- Cadangan kerja mencakup arsip baseline Git, salinan aset frontend produksi, dan sumber keempat fungsi yang diambil dari Supabase sebelum perubahan. Sumber fungsi produksi cocok dengan baseline Git.
- Backup database Windows tanggal 30 November 2026 dicatat sesuai informasi pengguna. File arsip tidak tersedia di workspace ini, sehingga pembacaan penuh dan restore tidak dijalankan.
- Tidak ada akun uji dibuat di produksi, penghapusan data, perubahan organisasi, atau pembelian paket.

## Perbaikan

- `index.html` menggunakan alamat situs aktif untuk reset kata sandi, mengarahkan tautan pendaftaran dari WhatsApp ke Hostinger, dan menyediakan form Admin Owner dengan nama, email, WhatsApp, alamat, password sementara, konfirmasi, dan tombol tampil/sembunyikan.
- `supabase/functions/_shared/site.ts` dan keempat `index.ts` fungsi menyediakan CORS untuk kedua origin yang diizinkan. Respons menggunakan `Vary: Origin`. Fungsi yang terautentikasi tetap memverifikasi pengguna melalui Auth dan menjalankan pemeriksaan peran.
- `admin-owner-invite` menambah operasi pembuatan akun oleh Owner melalui Auth Admin API. Jalur undangan lama tetap tersedia. Password diteruskan ke Auth dan tidak ditulis ke tabel aplikasi atau audit.
- Migrasi `20261129172318_admin_owner_temporary_password.sql` menangani pengikatan reservasi, pembuatan audit, duplikasi WhatsApp Admin Owner, dan perlindungan identitas alternatif. Akun tetap berperan `user` sampai password berubah. Metadata server menandai alamat sebagai belum diverifikasi. Pemulihan email untuk akun tersebut tetap diblokir oleh penjaga yang sudah ada.
- `excel-import-worker.js` memindahkan pembacaan dan validasi workbook ke Web Worker. Penulisan data tetap menggunakan RPC batch dan progres per batch. Pustaka yang dipakai worker diverifikasi dengan integritas yang sama dengan pustaka di halaman.
- `tests/browser.py`, `tests/admin_owner_temporary.sql`, dan `tests/edge-functions.mjs` mencakup regresi.

## Pengujian

| Cakupan | Hasil |
| --- | --- |
| Owner | Chromium lulus pada 1440, 768, 390 piksel. Mencakup form Admin Owner, konfirmasi password, daftar akun tertunda dan pengelolaan Driver/Mitra dengan backend simulasi. |
| Admin Owner | Chromium lulus pada ketiga ukuran. Hak navigasi Owner tidak tersedia. |
| Admin Mitra | Chromium lulus pada ketiga ukuran. Alur profil dan komisi diperiksa dengan backend simulasi. |
| Driver | Chromium lulus pada ketiga ukuran. Pendaftaran mandiri dan persetujuan koreksi komisi diperiksa dengan backend simulasi. |
| Staff Mitra | Belum diuji sebagai peran tersendiri. |
| Anon dan token ditolak | Handler lokal menolak permintaan tanpa token, token tidak valid dan simulasi token kedaluwarsa pada fungsi terautentikasi. Pendaftaran Driver tetap publik sesuai desain. |
| Password sementara | PGlite dengan skema terfokus lulus untuk penolakan non-Owner, penciptaan audit, peran tertunda, aktivasi setelah perubahan password, duplikasi WhatsApp tanpa akun yatim, blokir pemulihan, dan blokir penautan OAuth pada alamat belum terverifikasi. |
| Excel | Chromium lulus untuk 2.500 baris sintetis, satu baris tidak valid, dan progres hingga selesai terhadap RPC simulasi. |
| Edge Functions | Keempat fungsi lulus Deno check dan pengujian kontrak untuk Hostinger, GitHub Pages dan satu origin luar. |
| SQL menyeluruh | `tests/operations.sql` belum dijalankan terhadap salinan database penuh. Image PostgreSQL Supabase melebihi kapasitas ruang Docker lokal. |

## Audit Supabase

- Katalog produksi sebelum perubahan menunjukkan 16 tabel dengan RLS, 19 policy, dan 63 fungsi SECURITY DEFINER dalam cakupan public dan bdg_private. Tidak ditemukan grant tulis untuk anon atau SECURITY DEFINER yang dapat dijalankan anon di cakupan ini. Semua SECURITY DEFINER yang diperiksa memiliki pengaturan search_path. Policy audit log membatasi baca ke staf dan pencarian yang diizinkan untuk mitra terkait.
- Security Advisor melaporkan lima tabel tanpa policy (empat tabel internal dan tabel koreksi komisi), 14 fungsi SECURITY DEFINER yang dapat dipanggil authenticated, serta perlindungan kata sandi bocor belum aktif. Tinjau per-fungsi sebelum mengubah grant, karena RPC berizin merupakan bagian dari alur aplikasi. [RLS tanpa policy](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy) · [RPC SECURITY DEFINER](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable) · [Perlindungan kata sandi bocor](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection)
- Performance Advisor melaporkan 14 FK tanpa indeks, empat temuan RLS initplan, satu indeks tak terpakai, dan tujuh kasus policy permisif ganda. Tinjau dengan rencana eksekusi dan trafik produksi sebelum mengubah indeks atau menggabungkan policy. [Database linter](https://supabase.com/docs/guides/database/database-linter)
- Pemindaian repo untuk pola secret key, private key, string koneksi dengan password dan file cadangan tidak menemukan pola tersebut. Ini bukan bukti ketiadaan secret dalam seluruh sejarah Git atau log eksternal.

## Rilis, verifikasi dan rollback

- Commit perbaikan `3ad2263926d03f57aa9bba951082de235bde39bf`. [PR #13](https://github.com/tewesemara/bali-driver-guide/pull/13) digabung ke `main` pada commit `9521f2fc02daaa8c8c38fa5e6d040d476efe3426`.
- Supabase menerapkan migrasi `admin_owner_temporary_password` pada versi riwayat produksi `20261129173101`. PostgreSQL mengonfirmasi trigger identitas aktif dan reservasi tetap tertutup untuk anon dan authenticated.
- Edge Functions terverifikasi aktif dengan versi berikut.

| Fungsi | Sebelum | Sesudah |
| --- | --- | --- |
| admin-owner-invite | 2 | 3 |
| admin-owner-manage | 3 | 4 |
| driver-onboarding | 2 | 3 |
| partner-onboarding | 4 | 5 |

- Smoke test keempat endpoint produksi lulus. OPTIONS merespons 204 dengan origin yang sesuai untuk Hostinger dan GitHub Pages. Origin luar tidak mendapat `Access-Control-Allow-Origin`. POST tanpa token sah ditolak 401 pada tiga fungsi privat. POST invalid untuk pendaftaran publik ditolak 400.
- Hostinger merespons HTTP 200 di alamat HTTPS yang benar. Hash `index.html` masih cocok dengan versi lama `63c7cd956318cbfe352b62492825aa700ca11bf5`. Skill Hostinger Connector tersedia, tetapi operasi Hosting MCP tidak tersedia di sesi ini dan CLI tidak menemukan konfigurasi server. Frontend belum dipublikasikan dari rilis ini.
- Pengaturan Site URL dan Redirect URLs Supabase Auth belum dapat dibaca atau diperbarui melalui konektor. Login, logout, pemulihan email, dan onboarding positif di produksi belum diverifikasi dengan akun sungguhan.

### Menuntaskan publikasi

1. Publikasikan hanya `index.html`, `operations.js`, `sw.js`, `manifest.webmanifest`, `bdg-icon.svg` dan `excel-import-worker.js` dari commit rilis ke folder web subdomain. ZIP statis yang disiapkan di workspace sudah lulus tes integritas. Gunakan cadangan folder web untuk pemulihan cepat.
2. Periksa proyek Supabase Auth. Site URL produksi adalah `https://driver.kingdombali.com/`. Tambahkan root dan callback `?admin-invite=1` serta `?partner-activate=1`. Pertahankan entri GitHub Pages yang masih dipakai.
3. Cocokkan hash HTML dan worker produksi dengan commit rilis. Lakukan smoke test login, logout, dashboard, serta reset untuk akun yang alamatnya telah diverifikasi. Uji pembuatan Admin Owner dan rotasi password dengan akun uji yang disetujui. Uji akses lintas Mitra dan Driver pada database terisolasi sebelum menyatakan pemeriksaan hak akses selesai.

### Rollback

- Frontend. Unggah kembali aset dari snapshot Hostinger sebelum rilis atau dari commit `63c7cd956318cbfe352b62492825aa700ca11bf5`. Cek hash HTML, URL dan HTTPS setelah pemulihan.
- Edge Functions. Deploy ulang sumber produksi versi sebelumnya dari snapshot atau baseline Git, dengan konfigurasi autentikasi semula. Jika perlu mempertahankan Hostinger, pulihkan perilaku bisnis lama sambil tetap memakai perbaikan CORS, karena baseline tidak mengizinkan origin Hostinger.
- Database. Jangan restore arsip ke produksi. Jika frontend atau fungsi harus mundur, pertahankan migrasi aditif dan proteksi untuk akun yang sudah dibuat. Jika migrasi sendiri menyebabkan gangguan, siapkan migrasi koreksi yang ditinjau dan diuji, termasuk pemeriksaan akun sementara yang sudah terbit. Salinan definisi fungsi pra-rilis tersedia sebagai referensi.
- GitHub. Untuk menarik perubahan aplikasi dari `main`, buat commit revert melalui PR. Jangan reset atau force-push branch produksi.

### Pengembangan berikutnya

- Siapkan salinan database terisolasi agar pengujian SQL penuh, rate limit, dan hak akses tiap role bisa dijalankan berkala.
- Siapkan alur verifikasi alamat email dan pemulihan yang dapat dipakai oleh akun dengan password sementara.
- Audit per-fungsi temuan Advisor dan ukur dampak perubahan indeks sebelum rilis berikutnya.


## Final Production Deployment

Pemeriksaan ini mencatat rilis **tertunda**. PR #13 telah digabung sebagai
`9521f2fc02daaa8c8c38fa5e6d040d476efe3426` dan commit tersebut adalah leluhur
`main`. Pada saat pemeriksaan, satu-satunya perubahan setelah commit rilis
di `main` adalah laporan ini.

### Verifikasi file Hostinger

Snapshot HTTP diambil pada 30 November 2026 WITA. Root domain merespons
HTTPS 200. SHA-256 di bawah dihitung dari isi respons dan dari file commit
rilis, bukan metadata cache.

| Aset | HTTP | SHA-256 produksi | SHA-256 rilis |
| --- | --- | --- | --- |
| `index.html` | 200 | 8b7a802d0c133ab4cf780cbd89285f5b03f45ec97b894c09d91d70f4d3fa9565 | a1b7242479542e8ee86818aa19d3abe3107376ea6c68e05ab122e5b21f77dd85 |
| `operations.js` | 200 | 0ce86e53569e51199e7c7dbc4e21baa62e7ac141eb7ad246fda91e19e64a2b1d | 0ce86e53569e51199e7c7dbc4e21baa62e7ac141eb7ad246fda91e19e64a2b1d |
| `sw.js` | 200 | 8e50e3c7cfa969d9e17e32f66cfa7914e92e535a3cf39378c9bca4be8bd0f4a6 | 8e50e3c7cfa969d9e17e32f66cfa7914e92e535a3cf39378c9bca4be8bd0f4a6 |
| `manifest.webmanifest` | 200 | d0466db1348a06cce936aabcc141bf0d930ec29d3123b7c4760348e16a401c55 | d0466db1348a06cce936aabcc141bf0d930ec29d3123b7c4760348e16a401c55 |
| `bdg-icon.svg` | 200 | f7dc9b2727b7f63a17433321c02289f14b36df408475d10c278722e17ee0bfb4 | f7dc9b2727b7f63a17433321c02289f14b36df408475d10c278722e17ee0bfb4 |
| `excel-import-worker.js` | 404 | Tidak tersedia | 7cc4819a9ff6cef708110c03434ca5f9cf4f02bb56b5228a519816c61c228d9d |


Empat aset cocok. HTML masih identik dengan commit lama `63c7cd9` dan
worker belum tersedia. Salinan lima aset publik, waktu pengambilan, URL, dan
hash tersimpan dalam ZIP rollback lokal yang lulus tes integritas. Ini
merupakan salinan aset yang disajikan melalui HTTP. Document root dan file
konfigurasi server belum bisa diperiksa. Belum ada publikasi atau rollback
di Hostinger pada pemeriksaan ini.

### Pengujian dan batas verifikasi

- Rilis dari commit yang diminta lulus 12 skenario Chromium dengan backend
  simulasi, termasuk empat role pada tiga ukuran layar. Pemeriksaan sintaks
  tiga aset JavaScript, pengujian lokal empat Edge Function, dan SQL
  onboarding Admin Owner yang terisolasi lulus.
- Empat endpoint Supabase produksi kembali lulus preflight untuk domain
  Hostinger dan GitHub Pages. Origin asing tidak mendapat izin CORS. Token
  invalid ditolak pada tiga fungsi privat. Payload invalid pada fungsi
  pendaftaran Driver menghasilkan 400 sebelum penulisan data.
- RLS aktif pada seluruh 16 tabel aplikasi yang diperiksa. Security Advisor
  masih melaporkan lima tabel tanpa policy, 14 RPC SECURITY DEFINER yang
  dapat dijalankan authenticated, dan perlindungan kata sandi bocor belum
  aktif. Pemindaian enam aset rilis menemukan kunci klien legacy berperan
  anon dan tidak menemukan pola service role atau secret key.
- Status Site URL dan Redirect URLs belum dapat dibaca atau diubah melalui
  konektor Supabase di sesi ini. Pengujian login produksi per role,
  rotasi password akun Admin Owner sungguhan, redirect email, hak akses
  lintas akun, dan regresi UI pada frontend produksi baru masih tertunda.

### Menuntaskan rilis

Endpoint resmi Hostinger MCP merespons 401 dan memerlukan OAuth. Tool Hosting
MCP dan konfigurasi Hostinger CLI tidak tersedia pada sesi ini. Hubungkan
konektor dari Codex lalu lakukan sign-in Hostinger. Alternatif resmi adalah
File Manager hPanel dengan akun yang mengelola subdomain.

ZIP siap unggah disiapkan dan diverifikasi secara lokal. Paket yang sama
dapat dibuat dari checkout repositori tanpa menyertakan file lain:

```sh
git archive --format=zip --output=bdg-9521f2f.zip 9521f2fc02daaa8c8c38fa5e6d040d476efe3426 index.html operations.js sw.js manifest.webmanifest bdg-icon.svg excel-import-worker.js
```

Setelah memperoleh akses, verifikasi document root dan backup sisi server
terlebih dahulu. Bandingkan versi aktif untuk menghindari menimpa rilis yang
lebih baru. Unggah worker sebelum mengganti HTML, biarkan konfigurasi lain
di document root, lalu ulangi pemeriksaan enam hash lewat HTTPS. Periksa
Site URL dan tiga redirect di bagian sebelumnya melalui Supabase Dashboard
sebelum menguji alur akun di produksi. Jika publikasi menyebabkan masalah
kritis, pulihkan HTML dan aset sebelumnya dari snapshot dan periksa ulang
HTTPS. Database produksi tidak di-restore.
