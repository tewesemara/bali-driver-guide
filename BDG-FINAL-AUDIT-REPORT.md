# Audit kesiapan produksi Bali Driver & Guide

Audit tahap P0 pada 6 Desember 2026 WITA. Rilis frontend **tayang**. Verifikasi end-to-end dengan akun uji masih tertunda.

## Kondisi awal dan temuan

- GitHub `main` menunjuk ke `b4a5cd1606d6d61d38ccfcd09c1bef6ad15a1bee`. Konten publik Hostinger yang diperiksa (`index.html`, `install.html`, `operations.js`, `data-format.js`, manifest dan service worker) identik dengan commit `fabd212c1730917ac207010574bec56d4c090655` di `deploy/driver-kingdombali`. Waktu terakhir modifikasi HTML yang dilaporkan Hostinger adalah 5 Desember 2026 pukul 20.20 WITA. hPanel mengonfirmasi commit tersebut sebagai deployment terakhir yang selesai pada 5 Desember 2026 pukul 20.20 WITA.
- Branch deployment memuat perbaikan inisialisasi login dan rangkaian perubahan frontend yang belum masuk ke `main`. Branch itu juga tidak memuat sumber `supabase/functions/partner-public-onboarding/index.ts` yang terdapat di `main`. Supabase mencatat fungsi tersebut aktif pada versi 9. Sumber pada kandidat sinkronisasi sudah dibandingkan dengan fungsi aktif dan cocok.
- Reproduksi Chromium terhadap HTML dan aset produksi dengan Auth disimulasikan menunjukkan bahwa alamat email tidak valid mencapai endpoint pemulihan dan klik ganda memicu dua permintaan.
- Suite browser mock untuk `main` berhenti saat field editor Driver menampilkan nama dengan spasi yang sudah dinormalisasi. Asersi mengharapkan spasi ganda. Pada versi yang cocok dengan Hostinger, suite berhenti saat kontrol “Segarkan status Mitra” tidak ditemukan dalam pratinjau Owner. Keduanya berasal dari asersi yang tertinggal dari perubahan normalisasi nama dan desain pratinjau hanya baca. Setelah diperbarui, suite menemukan bug onboarding Mitra yang dicatat di bawah.
- HTTPS memberi HTTP 200 melalui curl. Navigasi Chromium langsung dari lingkungan audit mengalami `ERR_CERT_AUTHORITY_INVALID`. Chrome Cloud terkelola berhasil menampilkan layar login melalui HTTPS. Pengujian interaksi pemulihan memakai salinan lokal dan simulasi Auth. Status rantai sertifikat dari perangkat pelanggan belum diverifikasi.
- Pemeriksaan statis pola kredensial umum pada snapshot kedua branch tidak menemukan kecocokan. Pemeriksaan pola kredensial pada seluruh ref yang tersedia menemukan satu fixture uji Midtrans di riwayat. Pemeriksaan 478 blob tidak menemukan JWT dengan pola yang diperiksa. Secret di environment produksi dan backend belum diverifikasi.
- Backup kode lokal berupa Git bundle seluruh ref yang diambil dan riwayatnya. `git bundle verify` lulus dan clone uji dari bundle memulihkan commit `main` yang dicatat. hPanel menampilkan snapshot file 6 Desember 2026 pukul 02.23 untuk `domains/driver.kingdombali.com/public_html`, termasuk `index.html` dan `sw.js`. Pemulihan belum dijalankan. Halaman Database Backups proyek Supabase mengonfirmasi bahwa paket Free tidak menyertakan backup terjadwal. Cadangan manual belum tersedia untuk diverifikasi. Dari Cloud Desktop, koneksi TCP PostgreSQL ke session pooler pada port 5432 ditolak sebelum autentikasi, sedangkan jalur langsung IPv6 tidak terjangkau. Uji ulang dengan klien PostgreSQL 17 dalam kontainer juga tidak menerima respons dari session pooler. Koneksi HTTPS Supabase untuk audit tetap tersedia.

## Perbaikan dalam draft

`index.html` memvalidasi email ketika pengguna meminta reset password, menampilkan status pemrosesan, serta menonaktifkan tombol selama permintaan berjalan. Tombol aktif kembali setelah sukses atau gagal. Pesan konfirmasi pendaftaran Mitra memakai istilah Admin BDG. Penyimpanan password baru kini memakai batas minimum 8 karakter dan maksimum 72 byte yang selaras dengan onboarding serta menolak submit kedua selama permintaan berjalan. `index.html` juga membuka formulir Tambah Objek Wisata untuk Admin Mitra terverifikasi yang belum terhubung ke objek wisata. Sebelumnya, tombol terlihat ketika keanggotaan kosong, tetapi aturan navigasi menyembunyikan formulir dan tombol simpan tetap nonaktif. Setelah objek wisata dibuat dengan status pending, aturan lama untuk dua menu operasional tetap berlaku.

`sw.js` meminta dokumen navigasi dari jaringan tanpa menyimpannya di cache HTTP browser. Halaman cadangan saat offline tetap tersedia.

`tests/browser.py` menyelaraskan simulasi pratinjau Owner, tahap pendaftaran Driver, konfirmasi email, dan kunjungan dua tahap dengan antarmuka kandidat. Kasus regresi memeriksa onboarding Mitra, menu pending, persetujuan Driver, normalisasi plat, serta satu permintaan ketika aksi simpan atau reset diklik dua kali. Perubahan database dan migrasi nihil.

## Supabase Advisor dan integritas

Angka setelah perbaikan frontend berasal dari pemeriksaan ulang terhadap database produksi. Pemeriksaan dilakukan sebelum deployment frontend. Hasil Advisor di bawah adalah snapshot database.

| Advisor | Temuan aktual saat audit | Setelah perbaikan frontend |
| --- | --- | --- |
| Security | 15 fungsi SECURITY DEFINER dapat dipanggil pengguna masuk, 13 tabel privat ber-RLS tanpa policy, 1 peringatan perlindungan kata sandi bocor | Jumlah sama pada pemeriksaan ulang produksi |
| Performance | 27 foreign key tanpa indeks pendukung, 4 temuan evaluasi RLS, 9 temuan multiple permissive policies, 4 indeks belum tercatat dipakai | Jumlah sama pada pemeriksaan ulang produksi |
| Health | 0 temuan | Belum diukur ulang |

Proyek `wssbbcygkikepyhzudvf` berstatus `ACTIVE_HEALTHY`. Katalog Postgres menunjukkan 45 foreign key di `public` dan 19 di `bdg_private`, semuanya berstatus tervalidasi. Ini merupakan hasil inspeksi katalog. Kueri agregat tidak menemukan nomor WhatsApp Driver tidak valid atau ganda setelah normalisasi, kunjungan dengan lebih dari satu catatan komisi, atau bonus ganda per program, Driver, dan siklus. Relasi yang tidak dilindungi foreign key belum diperiksa. Pemeriksaan statis fungsi persetujuan Mitra mengonfirmasi pemeriksaan peran Admin dan status pending. Isolasi antar akun masih perlu dibuktikan dengan sesi uji Supabase. Log agregat 24 jam mencatat dua entri Postgres dengan tingkat error. Penyebab dan dampaknya belum diverifikasi.

Pemeriksaan ulang mencakup 27 foreign key pada 20 tabel. Median dan ukuran heap terbesar tabel yang ditandai sama-sama 8 KiB. Statistik saat ini belum menunjukkan alasan untuk menerapkan migrasi indeks sekaligus. Prioritaskan evaluasi indeks `bdg_bonus_payments(driver_id)` ketika laporan bonus bertambah karena indeks unik yang ada berawalan `program_id`. Evaluasi juga `driver_claims(user_id)` berdasarkan rencana eksekusi pada volume representatif. Indeks unik `commission_records(visit_id)` sudah mendukung pencarian maksimum satu komisi per kunjungan. Indeks yang ditandai belum digunakan dipertahankan. Waktu pengamatan statistik belum cukup untuk menyimpulkan bahwa indeks aman dihapus.

Katalog produksi juga mengonfirmasi batas unik untuk satu komisi per kunjungan, satu bonus per program, Driver, dan siklus, serta satu pencatatan kunjungan per Mitra dan ID permintaan. Batas ini melengkapi pengujian klik ganda pada antarmuka.

[Security Advisor](https://supabase.com/dashboard/project/wssbbcygkikepyhzudvf/advisors/security) · [Performance Advisor](https://supabase.com/dashboard/project/wssbbcygkikepyhzudvf/advisors/performance)

## Hasil pengujian

| Pengujian | Status | Bukti atau batasan |
| --- | --- | --- |
| HTTPS publik dan pencocokan aset Hostinger | PASS | HTTP 200 via curl dan enam aset identik |
| Layar login pada URL produksi melalui Chrome Cloud | PASS | Form login tampil melalui HTTPS. Pemeriksaan ini berhenti sebelum autentikasi |
| Format dan idempotensi data | PASS | 25 contoh pada suite Node |
| Validasi request dan preflight fungsi Edge | PASS | Empat handler disimulasikan pada suite Node |
| Form permintaan pemulihan dan klik ganda | PASS | Chromium lokal dengan Auth disimulasikan, satu permintaan untuk klik ganda dan nol untuk email tidak valid. Snapshot produksi mengirim dua permintaan untuk klik ganda |
| Simpan password baru dan rotasi password sementara Mitra | PASS | Simulasi handler menolak password pendek, input di atas 72 byte dan konfirmasi berbeda. Submit berulang hanya memicu satu panggilan backend |
| Suite browser berbasis mock pada kandidat | PASS | Owner, Admin Owner, Mitra, dan Driver pada lebar 1.440, 768, dan 390 piksel di Chromium |
| Login Admin BDG, Mitra, dan Driver, sesi, logout, Google | BLOCKED | Belum diuji dengan akun terisolasi |
| Registrasi Driver hingga aktif, registrasi Mitra hingga disetujui, konfirmasi, dan reset lewat email | BLOCKED | Pengiriman SMTP dan penerimaan di kotak masuk uji belum terverifikasi |
| Mitra pending dengan dua akses dan isolasi antar akun | BLOCKED | Verifikasi otorisasi backend dengan peran uji belum dijalankan |
| Pendaftaran Driver oleh Mitra, pencarian duplikat, persetujuan Driver dan koreksi data | BLOCKED | Alur end-to-end belum dijalankan |
| Kunjungan, komisi hingga dibayar, visibilitas Driver, bonus dan pencegahan transaksi ganda | BLOCKED | Alur transaksi menggunakan akun terisolasi belum dijalankan |
| Dashboard dan laporan Admin BDG, Mitra, dan Driver, Excel dan QR | BLOCKED | Pengujian menyeluruh belum dijalankan |
| Langganan dan Midtrans sandbox | BLOCKED | Akses sandbox dan pengujian callback belum terverifikasi |
| Helpdesk dan AI | BLOCKED | Pengujian menyeluruh dan isolasi data belum dijalankan |
| Manifest, ikon dan navigasi PWA | PASS | Chromium mengaktifkan service worker kandidat, memeriksa ikon 192×192 dan 512×512, menampilkan halaman offline, lalu memuat ulang halaman instalasi ketika kembali online. Cache Storage tetap kosong pada alur ini |
| Tujuan QR yang dikonfigurasi | PASS | Keempat tujuan aktif untuk Driver, Mitra, BDG dan instalasi mengarah ke domain produksi. Diperiksa melalui konfigurasi baca-saja. Pemindaian kode cetak dan pencatatan kunjungan QR belum diuji |
| Instalasi PWA pada Android, iPhone, Windows dan logout setelah sesi nyata | BLOCKED | Memerlukan perangkat target dan akun uji. Hostinger menyajikan manifest publik sebagai `text/plain` dan worker dengan masa cache HTTP tujuh hari. Verifikasi MIME manifest dan kebijakan cache worker di hPanel sebelum rilis |
| Chrome, Edge, Firefox, Safari dan performa sebelum/sesudah | BLOCKED | Pengujian yang selesai menggunakan Chromium lokal. Pengukuran performa belum dilakukan |

## Kesesuaian Edge Function autentikasi

Isi file sumber kandidat cocok dengan lima fungsi aktif yang diperiksa setelah normalisasi akhir baris dan spasi akhir file. Pemeriksaan meliputi `partner-public-onboarding` v9, `driver-onboarding` v15, `partner-onboarding` v17, `admin-owner-invite` v14, dan `admin-owner-manage` v15 beserta modul bersama `_shared/site.ts`. Hasil ini memverifikasi sumber kode. Pengaturan SMTP, secret operasi dan pengiriman email aktual masih perlu diuji.

## Kesiapan lingkungan pengujian

Katalog branching Supabase hanya menampilkan branch default produksi. Tidak ada branch staging yang terdaftar. Permintaan membuat `bdg-release-qa` ditolak oleh Supabase karena fitur branching memerlukan paket Pro atau lebih tinggi. Tidak ada branch atau biaya yang dibuat. Inspeksi agregat produksi menemukan akun Owner dan Admin Mitra. Akun Driver untuk pengujian end-to-end belum terverifikasi.

Supabase mencatat 49 versi migrasi produksi, semuanya dengan SQL yang tersimpan di riwayat migrasi. Kandidat GitHub memuat 15 file migrasi dan tidak ada penanda versi yang sama dalam perbandingan ini. Penanda berbeda tidak menentukan apakah isi SQL setara. Migrasi perlu dipetakan dan skema dasar yang dapat dibangun ulang perlu diverifikasi sebelum menerapkan migrasi dari GitHub. Rilis frontend hanya memuat perubahan aset dan tidak menjalankan migrasi.

## Deployment dan rollback

Hostinger menyelesaikan deployment frontend pada 6 Desember 2026 sekitar pukul 15.20 WITA. Commit rilis `25d03e7b938c346a87730ae562d9e78ae3d05af5` diterbitkan dari branch `deploy/driver-kingdombali` ke document root `public_html` untuk `driver.kingdombali.com`. Commit hanya mengubah `index.html` dan `sw.js`. Pemeriksaan HTTPS mencocokkan kedua file, `operations.js`, dan `install.html` dengan commit rilis. Smoke test Chrome membuka layar login, memverifikasi pesan validasi untuk permintaan pemulihan tanpa alamat email, dan membuka formulir pendaftaran Mitra.

Pemilik mengizinkan deployment frontend dengan database Supabase Free yang sudah ada, tanpa backup database baru. Rilis tidak menerapkan migrasi, perubahan Edge Function, atau perubahan data pelanggan. Backup file Hostinger dan salinan dua file versi `fabd212c1730917ac207010574bec56d4c090655` tersedia untuk pemulihan. Uji login dengan akun nyata, verifikasi penerimaan email, dan transaksi utama masih tertunda. Sinkronisasi branch `main` tetap melalui PR #22. Kandidat sinkronisasi mempertahankan fungsi Edge pendaftaran Mitra dan draft SQL bonus dari `main`.

Jika rilis berikutnya menimbulkan regresi, kembalikan arsip situs yang sudah diverifikasi ke document root `driver.kingdombali.com`, cocokkan kembali aset ke commit tercatat, lalu uji login dan transaksi utama. Untuk kandidat frontend ini, rollback tidak membutuhkan pemulihan database. Pemulihan database produksi di masa depan memerlukan verifikasi titik pemulihan dan penilaian terhadap transaksi setelah titik tersebut.

## Pemeliharaan dan kelayakan komersial

Prioritaskan backup Supabase dan Hostinger, pengujian end-to-end dengan akun terisolasi, validasi email dari pengirim BDG hingga kotak masuk uji, dan audit hak akses setiap fungsi SECURITY DEFINER serta isolasi antar peran. Evaluasi indeks berdasarkan penggunaan dan ukuran tabel. Verifikasi kelayakan biaya sebelum mengaktifkan perlindungan kata sandi bocor jika paket memerlukannya. Kelayakan komersial belum dapat dikonfirmasi sampai pengujian P0, alur transaksi dan rollback terverifikasi.
