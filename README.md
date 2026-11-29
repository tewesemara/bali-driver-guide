# Bali Driver & Guide

Aplikasi web statis untuk pengelolaan Driver, Mitra, kunjungan, dan komisi. GitHub Pages menyajikan aplikasi dari root branch `main`. Perubahan diuji di branch `development/whatsapp-validation` sebelum dirilis.

## Akun dan pekerjaan

| Peran | Pekerjaan |
| --- | --- |
| Owner | Kelola Driver dan Mitra, tunjuk Admin Owner, tinjau klaim, serta lihat kunjungan, komisi, dan laporan lintas Mitra. Owner dapat menolak, menonaktifkan, dan mengaktifkan kembali Mitra. |
| Admin Owner | Kelola dan impor data Driver, kelola profil dan Admin Mitra, setujui pendaftaran Mitra, tinjau klaim, serta pantau kunjungan dan komisi. |
| Admin Mitra | Kelola profil Mitra sendiri. Setelah aktif, cari Driver, catat kunjungan beserta komisi, edit komisi, catat pembayaran, dan ajukan koreksi setelah pembayaran. Riwayat dan laporan mengikuti keanggotaan Mitra. |
| Driver | Daftar dengan nomor WhatsApp Indonesia dan konfirmasi email. Jika nomor sudah tercatat, lihat status klaim setelah login. Akun yang tertaut dapat melihat komisi sendiri dan memutuskan koreksi pembayaran yang diterima. |

Untuk sementara, verifikasi pendaftaran Driver hanya melalui tautan konfirmasi email. Nomor WhatsApp tetap wajib untuk kontak dan pencocokan klaim. OTP WhatsApp ditunda hingga pengembangan berikutnya.

Owner dan Admin Owner membuka **Data Mitra → Tambah Mitra**, mengisi data objek wisata serta nama, WhatsApp, dan email khusus Admin Mitra, lalu memilih **Simpan Mitra & Buat Akun**. Admin Mitra membuka tautan dari email, membuat password sendiri, dan masuk memakai email serta password. Fitur operasional tersedia setelah aktivasi dan persetujuan staf melalui **Aksi → Setujui**. Jika pengiriman gagal atau tautan kedaluwarsa, pilih **Kirim Ulang Email Aktivasi** melalui kolom Aksi. Untuk objek wisata lama tanpa akun, lengkapi data di **Edit**, lalu pilih **Buat Akun Admin Mitra** dan konfirmasi alamat tujuan. Staf memeriksa identitas pemohon klaim dengan menghubungi nomor pada data Driver sebelum menyetujui klaim.

## Operasional Mitra

Klik **Tambah Objek Wisata** untuk membuka formulir pendaftaran. Setelah Owner atau Admin Owner menyetujui objek wisata, gunakan menu operasional untuk mencari Driver dan mencatat kunjungan. Menu **Pengaturan Profil** membuka formulir edit.

Nominal komisi dapat dikosongkan saat mencatat kunjungan. Dari **Kunjungan Hari Ini** atau **Komisi Belum Ditentukan**, tentukan nominal atau pilih **Tidak Ada Komisi**. Nilai Rp0 yang sengaja dimasukkan tetap tercatat sebagai nominal yang sudah ditentukan. Kolom Kabupaten/Kota di formulir Driver dan Mitra menggunakan daftar yang sama.

## Impor dan laporan

- Di tab pertama Excel gunakan kolom `Nama Driver` dan `WhatsApp`. Kolom opsional adalah `Kabupaten/Kota`, `Alamat`, `Jenis Kendaraan`, `Nomor Polisi`, dan `Nomor SIM`.
- Format WhatsApp sebagai teks agar awalan `0` dan digit tetap utuh. Format Indonesia `08…`, `62…`, dan `+62…` dinormalisasi. Impor menyediakan pratinjau, pilihan melewati atau memperbarui duplikat, dan hasil per kelompok maksimal 50 baris. Kolom yang tidak ada di file tidak menimpa data yang sudah tersimpan.
- Laporan dikelompokkan menurut tanggal kunjungan di Asia/Makassar. Pilih ringkasan harian, bulanan, atau tahunan dan rentang WITA. Ekspor Excel mencakup tab aktivitas dan pembayaran. Kolom komisi ditentukan mencakup nominal yang menunggu persetujuan dan memakai koreksi terbaru yang telah disetujui Driver. Kolom pembayaran tercatat menyimpan nominal pembayaran awal. Ekspor menghasilkan berkas `.xlsx` untuk periode yang sedang ditampilkan.

## Pengujian dan rilis

- Jalankan frontend lokal dengan `python -m http.server 8765 --bind 127.0.0.1`. Jalankan `python tests/browser.py` dengan Playwright, Chromium, dan curl tersedia. Untuk Chromium sistem, isi `BDG_CHROMIUM` dengan lokasi executable. Pengujian browser menyimulasikan respons Supabase.
- Jalankan `psql -X -v ON_ERROR_STOP=1 -f tests/operations.sql` pada database uji terisolasi yang memuat skema terbaru dan migrasi berurutan di folder `supabase/migrations`. Skrip memakai data sintetis dan `ROLLBACK`. File `schema.sql` adalah skema historis untuk versi awal aplikasi.
- Migrasi pengembangan bergantung pada skema proyek Supabase yang sudah berjalan dan diterapkan sesuai urutan nama file. Riwayat migrasi terkait proyek sudah memiliki versi `20261128101313`. Verifikasi riwayat yang tampil sebelum menerapkan versi baru.
- Setelah persetujuan produksi, terapkan migrasi dan verifikasi fungsi database serta hak akses dengan akun uji. Setelah persetujuan merge, gabungkan branch pengembangan ke `main` dan verifikasi deployment Pages serta login dan pemulihan akun dari URL publik.

[Catatan pengerjaan dan pengujian](catatan-pengembangan.md)

### Rilis pembuatan akun Mitra

- Verifikasi konfigurasi Supabase Auth untuk pengiriman email ke penerima eksternal dan izinkan URL `https://tewesemara.github.io/bali-driver-guide/?partner-activate=1`. Template Magic Link dan Reset Password perlu menyertakan tautan konfirmasi.
- Simpan referensi commit produksi dan definisi skema, izin fungsi, serta trigger sebelum perubahan. Deploy Edge Function `partner-onboarding` dengan pengaturan JWT gateway yang sama dengan `admin-owner-invite`. Fungsi memvalidasi token melalui Auth dan peran staf melalui database. Terapkan migrasi pendamping, jalankan pemeriksaan akses dan pengiriman, lalu publikasikan frontend.
- Jika rilis perlu dibatalkan, pulihkan situs dari commit sebelum rilis dan cabut `EXECUTE` untuk `service_role` pada kedua RPC `public.prepare_partner_onboarding(uuid,text,uuid,jsonb)` dan `public.finish_partner_onboarding(uuid,boolean)`. Setelah permintaan yang sedang berjalan selesai dan situs lama terkonfirmasi aktif, pulihkan izin `authenticated` untuk `public.staff_register_partner(text,text,text,text,text,text)`, `public.staff_link_partner_admin(uuid,text)`, dan `bdg_private.staff_link_partner_admin(uuid,text)`. Pertahankan tabel onboarding, audit, dan trigger agar akun yang sudah dibuat tetap tercatat dan dapat menuntaskan aktivasi melalui **Lupa Password**. Jangan hapus akun, kunjungan, atau komisi untuk membatalkan rilis.

### Pengelolaan Admin Owner

Owner membuka **Data Admin Owner → Aksi → Edit** untuk mengubah profil. Jika email diubah, Admin Owner masuk dengan alamat yang masih aktif, memilih **Verifikasi Perubahan Email** di dashboard, lalu mengikuti konfirmasi Supabase. Admin Owner yang masih diundang menyelesaikan aktivasi terlebih dahulu. Alamat login berubah setelah verifikasi berhasil.

**Hapus Permanen** mencabut akun dan undangan Admin Owner. Identitas pelaku dilepas dari riwayat operasional. Rincian transaksi tetap disimpan. Lihat bagian penghapusan permanen untuk kebijakan penghapusan dan rollback.

Untuk rollback rilis, kembalikan frontend ke commit sebelum rilis dan cabut `EXECUTE` dari `service_role` pada kedua fungsi `manage_admin_owner(uuid,uuid,text,text,text,text,text)` di skema `public` dan `bdg_private`. Biarkan tabel, trigger sinkronisasi, dan audit tetap tersedia untuk data yang sudah diproses. Pencabutan akses dan soft delete yang sudah berhasil tetap berlaku.

### Pendaftaran Driver dan Mitra tanpa pengiriman email

Aplikasi membuat Driver melalui Edge Function `driver-onboarding` dengan batas percobaan per proyek, sumber jaringan, email, dan nomor WhatsApp. Driver bisa masuk dengan email dan password setelah pendaftaran. Jika nomor cocok dengan data Driver lama, klaim tetap memerlukan persetujuan.

Staf membuat atau melengkapi akun Mitra dengan password sementara. Sampaikan password tersebut melalui jalur yang aman. Admin Mitra harus menggantinya saat login pertama. Setelah penggantian, masuk kembali dengan password baru. Persetujuan Mitra dan sesi baru dibutuhkan untuk operasi. Akun undangan lama masih bisa memakai pengiriman ulang lewat alur sebelumnya setelah SMTP berfungsi.

Supabase Confirm Email tetap aktif untuk jalur undangan Admin Owner dan jalur Auth lama. Untuk akun baru tanpa email, `bdg_email_verification: unverified` di metadata server membedakan konfirmasi teknis Supabase dari verifikasi alamat. Pemulihan email untuk alamat tersebut memerlukan mekanisme verifikasi kepemilikan di masa mendatang. Akun lama tetap memakai pemulihan Supabase.

Untuk mengaktifkan kembali verifikasi, pulihkan alur signup Driver dan undangan Mitra yang sudah tersedia di backend. Hentikan endpoint publik baru dengan mencabut `EXECUTE` pada fungsi pembatas pendaftaran dari `service_role`. Pertahankan pemeriksaan RLS, pembatasan pemulihan, dan jalur ganti password untuk akun yang telah dibuat dengan cara baru. Untuk rollback sesudah akun baru dibuat, pulihkan jalur pembuatan akun secara bertahap sambil mempertahankan halaman dan Edge Function yang diperlukan untuk penggantian password akun Mitra yang sudah diterbitkan. Jangan menghapus status verifikasi atau mengaktifkan akun tertunda secara massal.

### Penghapusan permanen

Owner membuka **Aksi → Hapus Permanen** pada daftar Mitra, Admin Owner, atau Driver. Dialog menampilkan akun dan data terkait serta jumlah kunjungan, komisi, koreksi, dan komisi belum dibayar. Ketik **HAPUS** untuk menjalankan operasi. Penghapusan data aktif dan akun Auth berada dalam satu transaksi PostgreSQL. Tombol yang sama dapat diulang dalam dialog apabila respons jaringan hilang.

Data Mitra atau Driver yang dirujuk transaksi disisakan sebagai referensi anonim **Mitra Terhapus** atau **Driver Terhapus** agar total laporan dan komisi tidak berubah. Referensi anonim dikecualikan dari daftar dan pencarian operasional. Identitas akun, sesi, tautan akun, dan permintaan terkait ikut dibersihkan. Audit penghapusan menyimpan Owner, waktu, jenis tindakan, jumlah data, dan ID operasi. Penghapusan ditahan jika akun terhubung ke role atau objek lain, atau dokumen terkait masih perlu diperiksa. Berkas di luar kendali aplikasi perlu ditangani pada layanan penyimpanannya.

Backup, arsip, dan log infrastruktur yang dikelola Supabase tetap mengikuti kebijakan retensi proyek. Konfirmasi jadwal retensi langsung ke penyedia. Rollback kode dapat menonaktifkan jalur penghapusan baru dengan mencabut `EXECUTE` pada `erase_bdg_account` dan mengembalikan frontend. Rollback tidak mengembalikan akun atau identitas yang telah dihapus. Pertahankan kolom penanda dan penyaringan referensi anonim pada rollback agar riwayat yang sudah dianonimkan tetap dapat dibaca dengan benar.
