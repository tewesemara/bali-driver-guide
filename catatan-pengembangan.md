# Catatan pengembangan 28 November 2026

## Pemeriksaan awal

- GitHub dapat diakses. Branch pengembangan berawal dari `19fb007`. GitHub Pages aktif dan menggunakan root branch `main`.
- Skema Supabase aktual memuat 11 tabel publik dengan RLS aktif pada semuanya. Kode awal sudah memiliki login empat peran, pengelolaan profil Mitra, pencarian Driver, pencatatan kunjungan dan komisi, serta RPC peninjauan klaim.
- Antarmuka klaim, riwayat kunjungan, laporan, dan ekspor belum tersambung. Saat koreksi kedua diminta setelah pembayaran, nominal awal pembayaran masih dipakai sebagai dasar. Mitra yang dibuat staf belum dapat langsung ditautkan ke akun Admin Mitra dari aplikasi.
- Audit produksi memakai metadata katalog dan Supabase Advisors. Advisor keamanan mencatat fungsi `SECURITY DEFINER` yang dapat dipanggil akun terautentikasi, proteksi kata sandi bocor pada Auth, dan tabel koreksi dengan RLS tanpa kebijakan akses langsung. Akses koreksi berjalan melalui fungsi yang memeriksa peran, keanggotaan Mitra, dan penerima pembayaran. Implementasi fungsi berhak khusus yang baru atau diperbarui dipindah ke skema di luar Data API. Advisor performa mencatat indeks FK yang belum tersedia, kebijakan permisif yang bertumpuk, dan indeks yang belum digunakan.

## Pekerjaan di branch pengembangan

| Cakupan | Hasil |
| --- | --- |
| WhatsApp dan impor | Validasi format Indonesia pada pendaftaran dan input Driver. Impor membaca nomor dengan awalan nol yang hilang dari sel angka, menampilkan pratinjau, dan menangani duplikat secara atomik di tiap kelompok. |
| Claim Account Driver | Konfirmasi email memicu pembuatan data Driver baru atau klaim bila nomor sudah ada. Staf dapat memeriksa dan memutus klaim. Driver melihat status klaim dan alasan penolakan. |
| Empat dashboard dan Mitra | Dashboard mengikuti peran. Staf dapat menautkan akun khusus terverifikasi ke Mitra. Owner dapat mengaktifkan kembali Mitra yang ditangguhkan. Tampilan tabel menyediakan gulir horizontal di layar sempit. |
| Kunjungan, komisi dan koreksi | Kunjungan dan komisi baru disimpan dalam satu transaksi. Mitra dapat mengedit komisi sebelum pembayaran dan mengajukan koreksi komisi lunas. Driver penerima memutus koreksi. Saat akun belum tertaut, Admin Mitra melihat instruksi pendaftaran dan klaim. |
| Laporan dan isolasi | Riwayat kunjungan, visualisasi harian, bulanan, tahunan, dan ekspor Excel. Query Mitra memeriksa keanggotaan di database. |
| Publikasi | Konfigurasi Pages yang aktif sudah diverifikasi. Migrasi dan frontend disiapkan di branch pengembangan. |

## Commit pengembangan

- `0619984` menyelesaikan klaim Driver, koreksi, impor Excel, kunjungan, dan laporan.
- `45c14d9` menyelesaikan penautan Admin Mitra dan pengaktifan kembali Mitra.
- `064eeea` membatasi fungsi database berhak khusus ke skema internal serta menambahkan pengujian browser dan catatan rilis.

## Hasil pengujian

- PostgreSQL 17 lokal dengan struktur tabel, kebijakan, constraint, grant, dan fungsi dari metadata produksi serta data sintetis. Kedua migrasi berhasil diterapkan pada salinan tersebut. `tests/operations.sql` mencakup 57 pemeriksaan dan berakhir dengan `ROLLBACK`.
- PostgREST lokal memverifikasi bentuk respons dan hak akses API untuk impor, klaim, kunjungan, pembayaran, koreksi, dan laporan. Dua permintaan impor bersamaan untuk nomor yang sama menghasilkan satu pembuatan dan satu lewati.
- Chromium menguji Owner, Admin Owner, Admin Mitra, dan Driver pada lebar 1440 px serta 390 px dengan respons API yang disimulasikan. Ekspor diverifikasi dengan membaca kembali isi workbook.
- GoTrue dan kotak email Mailpit lokal memverifikasi pendaftaran, konfirmasi, klaim untuk data yang sudah ada, pembuatan data Driver baru, login, dan pemulihan kata sandi. Chromium yang terhubung ke GoTrue dan PostgREST lokal juga memverifikasi status klaim, pemulihan sesi setelah muat ulang, dan logout.
- Verifikasi email produksi dan integrasi pada URL GitHub Pages menunggu penerapan produksi. Penerapan migrasi produksi, perubahan konfigurasi Auth produksi, dan merge ke `main` membutuhkan persetujuan.

## Verifikasi pendaftaran

Pendaftaran Driver menggunakan tautan konfirmasi email. OTP WhatsApp ditunda. Nomor WhatsApp tetap divalidasi formatnya dan dipakai untuk kontak serta pencocokan klaim. Pemeriksaan konfigurasi Auth produksi mengonfirmasi bahwa pendaftaran email aktif, konfirmasi email wajib, dan autentikasi nomor telepon nonaktif.

## Daftar Perbaikan No. 1

- Formulir pendaftaran dan pengaturan profil Mitra dibuka sesuai tindakan pengguna. Menu operasional tampil setelah persetujuan. Formulir Driver, pendaftaran Mitra, dan edit Mitra memakai daftar Kabupaten/Kota yang sama dan mempertahankan nilai profil lama.
- Migrasi `20261128141042` menambahkan penanda kunjungan tanpa komisi dan ID permintaan unik. Kunjungan, komisi, dan tindakan koreksi diaudit. Kunjungan dengan nominal belum ditentukan atau tanpa komisi dapat dibedakan dari nominal Rp0.
- Driver mendapat riwayat kunjungan sendiri. Laporan Owner, Admin Owner dan Mitra mendukung preset tanggal dan rentang pilihan, agregasi, serta riwayat pembayaran dalam tab Excel terpisah.
- Migrasi dan pengujian SQL dengan ROLLBACK dijalankan pada PostgreSQL lokal. Pengujian Chromium menggunakan respons API sintetis untuk empat peran pada 1440 dan 390 piksel. Verifikasi konfigurasi produksi dan penerapan rilis tetap bergantung pada persetujuan.

## Rujukan

- [Supabase RLS](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Advisor fungsi publik dengan hak pembuat](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable)
- [Proteksi kata sandi bocor](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection)

## Daftar Perbaikan No. 2

Admin Mitra aktif dapat menambahkan Driver ke tabel utama, dengan konfirmasi persetujuan Driver. Pencarian menyamakan kapitalisasi dan spasi nama serta format nomor WhatsApp. Formulir baru hanya tampil sesudah pencarian berhasil tanpa hasil. Data baru langsung dapat digunakan untuk kunjungan. Admin Mitra mengirim usulan koreksi melalui RPC tanpa akses langsung mengubah atau menghapus data Driver. Staf melihat sumber data, waktu, ID Mitra dan pengguna, serta usulan koreksi di Detail Driver. Penambahan dibatasi 20 data per jam per Mitra dan usulan koreksi 10 per jam per Mitra.

Pengujian lokal menggunakan PostgreSQL dengan `ROLLBACK` untuk 87 pemeriksaan, PostgREST untuk pengiriman lintas Mitra bersamaan, dan Chromium pada lebar 1440 serta 390 piksel dengan API simulasi. Hasil berikut berlaku untuk lingkungan uji. Migrasi dan pengujian alur akun pada produksi menunggu persetujuan.

| No. | Pemeriksaan | Hasil |
| --- | --- | --- |
| 1 | Huruf besar | LULUS |
| 2 | Huruf kecil | LULUS |
| 3 | Campuran huruf | LULUS |
| 4 | Sebagian nama | LULUS |
| 5 | Spasi berlebihan | LULUS |
| 6 | Format 08, 62 dan +62 | LULUS |
| 7 | Nomor berspasi dan bertanda hubung | LULUS |
| 8 | Driver terdaftar ditemukan | LULUS |
| 9 | Pencarian tanpa hasil | LULUS |
| 10 | Koneksi gagal dan tombol Tambah tersembunyi | LULUS |
| 11 | Tombol Tambah Driver Baru | LULUS |
| 12 | Tombol Batal | LULUS |
| 13 | Simpan Driver dari Mitra aktif | LULUS |
| 14 | Formulir tersembunyi setelah simpan | LULUS |
| 15 | Data dapat dilihat staf dan tampil pada Detail Driver | LULUS |
| 16 | Mitra lain menemukan Driver yang sama | LULUS |
| 17 | Mitra lain mencatat kunjungan untuk Driver tersebut | LULUS |
| 18 | Nomor duplikat ditolak | LULUS |
| 19 | Dua permintaan bersamaan menghasilkan satu baris | LULUS |
| 20 | Nomor tidak valid ditolak | LULUS |
| 21 | Pengiriman form berulang hanya memanggil RPC sekali | LULUS |
| 22 | Akses penambahan Mitra pending dan suspended ditolak | LULUS |
| 23 | Mitra tidak dapat menghapus Driver langsung | LULUS |
| 24 | Mitra tidak dapat mengubah Driver langsung | LULUS |
| 25 | Sumber penambahan tampil di Detail Driver | LULUS |
| 26 | Simulasi pendaftaran dan konfirmasi email memicu klaim untuk Driver yang ditambahkan Mitra | LULUS |
| 27 | Persetujuan staf menautkan klaim ke ID Driver semula | LULUS |
| 28 | Konfirmasi email maupun keputusan oleh Driver sendiri tidak menautkan klaim | LULUS |
| 29 | Audit merekam penambahan dan usulan koreksi | LULUS |
| 30 | RLS membatasi akses langsung dan RPC memeriksa peran serta keanggotaan | LULUS |
| 31 | Tampilan ponsel di Chromium | LULUS |
| 32 | Regresi impor Excel, kunjungan, komisi, klaim dan laporan | LULUS |

## Daftar Perbaikan No. 3

Dashboard Owner menyediakan status dan riwayat Driver di jendela Detail, konfirmasi perubahan status, alasan wajib saat menonaktifkan, serta filter dan statistik. RPC memvalidasi peran dan status sebelumnya, kemudian mencatat audit dalam transaksi yang sama. Trigger mencegah perubahan status melalui UPDATE langsung dari akun aplikasi. Penautan akun, kunjungan, dan komisi mengikuti data dan aturan yang sudah ada.

| No. | Pemeriksaan | Hasil uji lokal |
| --- | --- | --- |
| 1–5 | Detail, badge Menunggu, aktivasi, batal, dan tampilan Aktif | LULUS |
| 6–10 | Nonaktifkan, alasan wajib, batal, tampilan Tidak Aktif, dan aktifkan kembali | LULUS |
| 11–15 | RPC, pembaruan tampilan dan statistik, serta gabungan filter dan pencarian | LULUS |
| 16–17 | Pencarian Mitra untuk Driver Aktif dan Tidak Aktif | LULUS |
| 18–21 | Penolakan perubahan oleh Admin Owner, Mitra, Driver, dan UPDATE langsung tanpa jalur RPC | LULUS |
| 22–25 | Audit, riwayat, kunjungan, komisi belum dibayar, dan tautan akun | LULUS |
| 26–28 | Regresi klaim, aktivasi otomatis akun baru, dan konfirmasi email ulang untuk Driver Tidak Aktif | LULUS |
| 29 | Dua permintaan bersamaan. Satu diterapkan dan satu ditolak karena status berubah | LULUS |
| 30 | Regresi empat peran pada Chromium desktop dan ponsel serta 101 pemeriksaan SQL | LULUS |

## Rilis produksi 28 November 2026

Tiga migrasi diterapkan melalui Supabase. Supabase menetapkan versi riwayat berikut untuk berkas SQL repositori:

| Berkas migrasi | Versi produksi |
| --- | --- |
| `20261128114754_complete_operations.sql` | `20261128142738` |
| `20261128115237_complete_partner_management.sql` | `20261128142744` |
| `20261128141042_separate_visit_commission.sql` | `20261128142752` |

Ketiganya sudah tercatat sebagai diterapkan. Verifikasi produksi berjalan dalam transaksi baca-saja dan memeriksa RLS, izin RPC, trigger, serta respons laporan Owner.

Rilis Daftar Perbaikan No. 2 dan 3 menerapkan `20261128143931_partner_driver_intake.sql` sebagai versi produksi `20261128150940` dan `20261128150525_owner_driver_status.sql` sebagai versi `20261128150947`. Pemeriksaan produksi mengonfirmasi RLS Driver, izin RPC, dan trigger pelindung status.

## Daftar Perbaikan No. 4

Halaman Database Driver, Data Mitra, dan Data Admin Owner mengutamakan daftar serta menampilkan formulir dalam dialog. Pengguna dapat membatalkan perubahan, menyetujui pembuangan isian, atau memperbaiki isian jika penyimpanan gagal. Statistik, pencarian, filter, status, dan tindakan memakai data serta aturan yang sudah ada. Perbaikan ini tidak memerlukan migrasi database.

| No. | Pengujian | Hasil |
| --- | --- | --- |
| 1–3 | Halaman Driver, Mitra, dan Admin Owner dibuka dengan formulir tersembunyi | LULUS |
| 4–6 | Tombol tambah Driver, Mitra, dan Admin Owner membuka dialog | LULUS |
| 7–9 | Edit menampilkan data yang dipilih, Detail tersedia, Batal dan Tutup bekerja | LULUS |
| 10–12 | Simpan menutup dialog dan memuat ulang daftar. Simulasi kegagalan mempertahankan isian | LULUS |
| 13–15 | Tambah Driver mengirim data tanpa ID lama, konfirmasi edit, dan pengiriman ganda dicegah | LULUS |
| 16–17 | Perpindahan halaman menutup dialog. Pencarian dan filter berfungsi | LULUS |
| 18–21 | Impor Excel, status Driver, status Mitra, dan penunjukan Admin Owner | LULUS |
| 22–24 | Regresi pembatasan peran dan fitur utama di Chromium desktop, tablet, dan ponsel | LULUS |

Uji browser menggunakan API simulasi pada lebar 1440, 768, dan 390 piksel. Regresi database menjalankan 101 pemeriksaan PostgreSQL dengan ROLLBACK. Pemeriksaan baca-saja produksi mengonfirmasi RLS Driver, RLS Mitra, dan RPC penunjukan Admin Owner.

## Daftar Perbaikan No. 5

Owner dapat memeriksa email seluruh akun, melihat akses dan Mitra terkait, serta mengundang alamat baru. Akun undangan muncul sebagai Menunggu Aktivasi, tidak membuat data Driver, dan hanya mendapat akses Admin Owner setelah konfirmasi email serta penetapan password. Kirim ulang dibatasi satu percobaan per menit per alamat. Audit mencatat Owner, akun, sumber, pengiriman, dan aktivasi.

Aplikasi menyimpan satu role per akun. Penunjukan Driver atau Admin Mitra yang sudah ada ditahan sampai mekanisme mempertahankan akses disetujui. Pemeriksaan email dan profil akun-akun tersebut tetap tersedia.

| No. | Pengujian | Hasil |
| --- | --- | --- |
| 1–6 | Email baru, undangan, pengiriman ke Mailpit lokal, konfirmasi, pembuatan password, dan login lewat GoTrue lokal | LULUS |
| 7–8 | Penunjukan ulang role Driver atau Admin Mitra | BELUM DIUJI. Penunjukan ditahan dan blokir lama diuji |
| 9–11 | Pemeriksaan Admin Owner, duplikasi email, dan perlindungan role Owner | LULUS |
| 12–15 | Pembatasan Owner dan role publik Driver | LULUS |
| 16–18 | Email campuran huruf, spasi, serta hasil saat koneksi gagal | LULUS |
| 19–20 | Kirim ulang, pembatasan, dan hak akses menunggu aktivasi | LULUS |
| 21–25 | Keutuhan data, audit, RLS dan izin fungsi | LULUS |
| 26–27 | Pembaruan daftar dan regresi empat peran di Chromium serta 114 pemeriksaan SQL lokal | LULUS |

Pengiriman email melalui SMTP produksi belum diuji ke penerima nyata. Uji email mengandalkan GoTrue, PostgREST, dan Mailpit lokal.

Rilis produksi memasang Edge Function `admin-owner-invite` versi 1 dan mencatat `20261128153324_admin_owner_invites.sql` sebagai versi Supabase `20261128154033`. Endpoint menolak permintaan tanpa sesi dan token tidak valid. Pemeriksaan produksi memverifikasi trigger, RLS, serta pemisahan hak pengguna dan layanan server.

### Pekerjaan lanjutan — logo Admin Mitra

Tambahkan unggah, ganti, dan hapus logo di Pengaturan Profil. Kartu identitas menempatkan logo di kiri nama dan alamat jika tersedia. Gunakan susunan nama dan alamat untuk profil tanpa logo. Batasi perubahan dan akses penyimpanan logo ke Mitra yang bersangkutan.
