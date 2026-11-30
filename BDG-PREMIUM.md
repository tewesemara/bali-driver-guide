# Langganan BDG dan Midtrans Sandbox

Checkout memakai Midtrans Snap Sandbox. Owner dapat mengubah paket dan melihat transaksi di menu **Langganan & Pembayaran**. Harga dan durasi disalin saat order dibuat. Driver penguji dapat membeli, memperpanjang, dan melihat laporan di **Pratinjau Sandbox** setelah notifikasi diverifikasi.

## Sebelum publikasi

1. Ambil cadangan basis data dan simpan commit yang aktif pada GitHub Pages dan Hostinger.
2. Terapkan migrasi `20261130054214_bdg_premium_midtrans.sql` lewat mekanisme migrasi Supabase. Untuk verifikasi SQL tanpa menyimpan data sintetis, jalankan migrasi dan `tests/subscriptions.sql` dalam sebuah transaksi lalu jalankan `ROLLBACK`.
3. Deploy `subscription-checkout` dan `subscription-midtrans-webhook`. Checkout memverifikasi sesi via Supabase Auth di dalam handler. Webhook memverifikasi signature dan GET Status Sandbox. Keduanya memakai pengaturan `verify_jwt=false` untuk memungkinkan validasi tersebut di handler.
4. Simpan Server Key Sandbox sebagai `MIDTRANS_SERVER_KEY_SANDBOX` dan Signature Secret Key Sandbox sebagai `MIDTRANS_SIGNATURE_SECRET_KEY_SANDBOX`. [Panduan Midtrans Access Keys](https://docs.midtrans.com/docs/access-keys#signature-secret-key). Checkout menerapkan header per-order `X-Override-Notification` dengan URL `https://wssbbcygkikepyhzudvf.supabase.co/functions/v1/subscription-midtrans-webhook`. Konfigurasi notifikasi merchant untuk integrasi lain tetap digunakan oleh transaksi lainnya.
5. Masukkan hanya ID Driver penguji yang sudah disiapkan ke `bdg_private.subscription_sandbox_testers`. Driver yang terdaftar untuk pengujian menggunakan jalur pratinjau. Selama rollout Sandbox, akun Driver biasa tetap memakai akses yang sudah berjalan.
6. Gunakan simulator resmi Midtrans untuk setiap paket. Periksa bukti settlement, refund, riwayat, isolasi akses antar-Driver, fungsi koreksi komisi untuk Gratis, dan regresi Owner/Admin Owner/Mitra sebelum merge atau publikasi.

## Pemulihan

Kosongkan allowlist penguji untuk menghentikan checkout Sandbox. Supabase tetap perlu menerima webhook untuk transaksi yang sudah dibuat. Balikkan frontend ke commit sebelum rollout pada GitHub Pages dan Hostinger jika diperlukan. Kembalikan `enforce_production` ke `false` untuk memulihkan hak akses lama. Simpan tabel, transaksi, dan audit log untuk rekonsiliasi. Pembatasan yang ditambahkan menggunakan kebijakan RLS restriktif, sehingga hak akses lama tetap tersedia lewat rollout ketika pengujian dinonaktifkan.

Full refund membatalkan periode yang dibeli oleh transaksi terkait. Partial refund mempertahankan periode. Keputusan tersebut perlu dimasukkan ke kebijakan publik sebelum pembayaran Production.

## Aktivasi Production

Setelah verifikasi merchant, rekening pencairan, dan metode pembayaran, siapkan secret dan endpoint Production terpisah. Finalisasi biaya, kebijakan langganan, dan prosedur refund. Uji dengan data terpisah dan dapatkan persetujuan Owner sebelum mengaktifkan pembayaran sungguhan atau mengubah `enforce_production`. Kode V1 hanya membuat dan menerapkan pembayaran Sandbox.

## Laporan verifikasi 30 November 2026

Migrasi Supabase `20261130054214_bdg_premium_midtrans` sudah diterapkan. Kedua Edge Function aktif. Empat tabel aplikasi ditambahkan: `subscription_plans`, `driver_subscriptions`, `subscription_payments`, dan `subscription_payment_events`. Allowlist penguji dan pengaturan rollout berada di skema privat. Satu akun sintetis dibuat untuk percobaan langsung dan hanya akun itu diizinkan membuka Sandbox selama verifikasi.

| Skenario | Hasil |
|---|---|
| Pembelian 1, 6, dan 12 bulan | Snapshot dan aktivasi lulus di SQL. Percobaan checkout bulanan langsung membuat order Rp20.000, lalu Midtrans menolak autentikasi dengan HTTP 401. Checkout resmi ketiga paket menunggu kredensial valid. |
| Berhasil, pending, capture, gagal, cancel, expire, fraud challenge | Lulus pada simulasi respons resmi di tes Edge Function dan transisi SQL. Settlement resmi melalui simulator belum terverifikasi. |
| Full refund dan partial refund | Lulus di SQL dan tes Edge Function dengan respons tiruan. Refund resmi belum terverifikasi. |
| Notifikasi ganda dan palsu | Satu periode per pembayaran pada tes SQL. Webhook yang dideploy menolak signature palsu dengan HTTP 401. |
| Manipulasi harga dan ID Driver | Harga server dan identitas dari sesi lulus di tes Edge Function. Percobaan langsung menyimpan Rp20.000 meski klien mengirim nominal lain. |
| Akses Driver lain, perubahan harga oleh Driver, aktivasi manual | Ditolak oleh RLS atau hak eksekusi pada tes SQL. |
| Perpanjangan sebelum dan setelah habis, kedaluwarsa | Lulus di SQL. Masa aktif memakai waktu server dan histori pembayaran dipertahankan. |
| Perubahan harga Owner dan penonaktifan paket | Lulus di SQL. Snapshot transaksi lama tetap sama. |
| Pembatasan Premium dan isolasi | Lulus pada tes SQL dan browser tiruan. Pratinjau penguji menggunakan RPC Sandbox. Akses lama untuk Driver biasa dipertahankan selama rollout Sandbox. |
| Fungsi lama | Suite browser lulus untuk Owner, Admin Owner, Mitra, dan Driver pada 1440, 768, dan 390 piksel. Tes permintaan untuk empat Edge Function lama lulus. |
| Supabase Security Advisor | Dua catatan INFO pada tabel privat baru dengan RLS tanpa kebijakan klien, sesuai konfigurasi. Peringatan fungsi lama dan pengaturan proteksi kata sandi tercatat di tingkat proyek. |
| GitHub Pages dan Hostinger | Kedua situs publik merespons HTTP 200 untuk versi lama. Merge, publikasi versi baru, dan backup penuh Hostinger menunggu checkout serta settlement Sandbox resmi. |

Pengujian SQL menjalankan fixture sintetis di dalam transaksi yang di-rollback. Backup kode sebelum perubahan tersedia dari commit `f2d6243aa41f74ca7288c6699a3bed726cbe8f2e`. Snapshot database penuh dan salinan akun hosting belum diverifikasi di sesi ini.

### Uji Sandbox setelah pembaruan Server Key

Ketiga paket (1, 6, dan 12 bulan) berhasil membuka Snap Checkout. Simulator resmi BCA VA menerima transaksi uji Rp20.000. Midtrans mengirim webhook, tetapi verifikasi lama menolaknya dengan HTTP 401 karena Midtrans sekarang menggunakan Signature Secret Key terpisah. Webhook diperbarui untuk memerlukan secret tersebut. Status settlement di BDG dan aktivasi Premium belum terverifikasi.

Setelah Signature Secret Key disimpan, uji resmi BCA VA Rp100.000 untuk paket 6 bulan lulus dari checkout hingga aktivasi. Supabase mencatat `paid` dan satu periode Premium Sandbox sampai 30 Mei 2027 pukul 14.07 WITA. Dua notifikasi Midtrans menghasilkan satu aktivasi. Transaksi Rp20.000 terdahulu masih `pending` di BDG karena notifikasinya tiba sebelum Signature Secret Key tersedia. Refund resmi masih perlu diverifikasi.

### Verifikasi kandidat integrasi

- HTML publik Hostinger identik dengan baseline `f2d6243aa41f74ca7288c6699a3bed726cbe8f2e`. Permintaan untuk `subscriptions.js` mengembalikan HTTP 404. Cabang fitur belum masuk ke `main`, yang juga menjadi sumber publikasi GitHub Pages.
- Paket aktif di Supabase: bulanan Rp20.000, semester Rp100.000, tahunan Rp180.000. Supabase mencatat transaksi Sandbox bulanan dan semester sebagai `paid`, serta transaksi tahunan sebagai `pending`. Status ini dibaca dari database dan tidak melibatkan pembayaran baru.
- Suite browser dengan respons tiruan lulus untuk Owner, Admin Owner, Mitra, dan Driver di 1440, 768, dan 390 piksel. Suite Edge Function lama dan langganan lulus dengan respons tiruan.
- Suite SQL dijalankan di Supabase dalam transaksi yang di-rollback. Asersi snapshot dan ringkasan Owner memperhitungkan transaksi yang sudah ada. Asersi RLS, status pembayaran, idempotensi, perpanjangan, dan kedaluwarsa lulus.
- Kandidat menampilkan nama dan status akun Driver, membandingkan harga paket dengan harga bulanan, dan menambahkan filter status serta referensi Midtrans pada laporan Owner. Migrasi dan Edge Function menggunakan implementasi yang sudah ada di cabang Sandbox.
- Pembatasan Premium untuk Driver umum masih belum aktif karena `enforce_production` bernilai `false`. Fitur checkout tersedia bagi Driver penguji. Ringkasan Gratis untuk Driver umum saat pembatasan diberlakukan, settlement Sandbox tahunan, dan refund resmi masih perlu diverifikasi.
- Akses administratif Hostinger belum tersedia. Backup yang berhasil dibuat mencakup bundle Git dan HTML publik. Backup penuh hosting dan database, deployment, login Owner dan Driver di produksi, serta screenshot hasil produksi dan Snap Sandbox masih tertunda.
