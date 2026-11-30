# Langganan BDG dan Midtrans Sandbox

Checkout memakai Midtrans Snap Sandbox. Owner dapat mengubah paket dan melihat transaksi di menu **Langganan & Pembayaran**. Harga dan durasi disalin saat order dibuat. Driver penguji dapat membeli, memperpanjang, dan melihat laporan di **Pratinjau Sandbox** setelah notifikasi diverifikasi.

## Sebelum publikasi

1. Ambil cadangan basis data dan simpan commit yang aktif pada GitHub Pages dan Hostinger.
2. Terapkan migrasi `20261130054214_bdg_premium_midtrans.sql` lewat mekanisme migrasi Supabase. Untuk verifikasi SQL tanpa menyimpan data sintetis, jalankan migrasi dan `tests/subscriptions.sql` dalam sebuah transaksi lalu jalankan `ROLLBACK`.
3. Deploy `subscription-checkout` dan `subscription-midtrans-webhook`. Checkout memverifikasi sesi via Supabase Auth di dalam handler. Webhook memverifikasi signature dan GET Status Sandbox. Keduanya memakai pengaturan `verify_jwt=false` untuk memungkinkan validasi tersebut di handler.
4. Pastikan secret Edge `MIDTRANS_SERVER_KEY_SANDBOX` tersedia. Checkout menerapkan header per-order `X-Override-Notification` dengan URL `https://wssbbcygkikepyhzudvf.supabase.co/functions/v1/subscription-midtrans-webhook`. Konfigurasi notifikasi merchant untuk integrasi lain tetap digunakan oleh transaksi lainnya.
5. Masukkan hanya ID Driver penguji yang sudah disiapkan ke `bdg_private.subscription_sandbox_testers`. Driver yang terdaftar untuk pengujian menggunakan jalur pratinjau. Selama rollout Sandbox, akun Driver biasa tetap memakai akses yang sudah berjalan.
6. Gunakan simulator resmi Midtrans untuk setiap paket. Periksa bukti settlement, refund, riwayat, isolasi akses antar-Driver, fungsi koreksi komisi untuk Gratis, dan regresi Owner/Admin Owner/Mitra sebelum merge atau publikasi.

## Pemulihan

Kosongkan allowlist penguji untuk menghentikan checkout Sandbox. Supabase tetap perlu menerima webhook untuk transaksi yang sudah dibuat. Balikkan frontend ke commit sebelum rollout pada GitHub Pages dan Hostinger jika diperlukan. Kembalikan `enforce_production` ke `false` untuk memulihkan hak akses lama. Simpan tabel, transaksi, dan audit log untuk rekonsiliasi. Pembatasan yang ditambahkan menggunakan kebijakan RLS restriktif, sehingga hak akses lama tetap tersedia lewat rollout ketika pengujian dinonaktifkan.

Full refund membatalkan periode yang dibeli oleh transaksi terkait. Partial refund mempertahankan periode. Keputusan tersebut perlu dimasukkan ke kebijakan publik sebelum pembayaran Production.

## Aktivasi Production

Setelah verifikasi merchant, rekening pencairan, dan metode pembayaran, siapkan secret dan endpoint Production terpisah. Finalisasi biaya, kebijakan langganan, dan prosedur refund. Uji dengan data terpisah dan dapatkan persetujuan Owner sebelum mengaktifkan pembayaran sungguhan atau mengubah `enforce_production`. Kode V1 hanya membuat dan menerapkan pembayaran Sandbox.
