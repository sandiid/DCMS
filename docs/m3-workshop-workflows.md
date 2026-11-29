# DCMS M3 — Operasional Charger, Komponen, Perbaikan & Pengadaan

**Status per 2026-11-29:** PostgreSQL + Supabase Edge Function deployed, kode Flutter committed, SQL transaction tests passed. Android end-to-end, multi-device concurrency, device backup, and real-company rollout **not yet verified**.

## Cakupan M3

| Modul | Fitur | Cara akses |
|---|---|---|
| Pengujian charger | PASS / FAIL / incomplete, baterai kompatibel, SOP, durasi, pengukuran, catatan, actor Auth | Detail charger → Inspeksi, Kesiapan & Perbaikan |
| Kesiapan charger | Review terpisah: HOLD, NOT READY, READY FOR USE | Halaman Inspeksi → Review |
| Perbaikan | Buka kerusakan, prioritas, diagnosis, proses, menunggu komponen, selesai/batal | Halaman Inspeksi → Perbaikan |
| Kekurangan komponen | Lapor nama komponen dan jumlah, status open/ordered/resolved/cancelled | Halaman Inspeksi → Kekurangan |
| Katalog komponen | Nomor part, nama, kategori, spesifikasi, opsional owner | Dashboard → Komponen, Stok & Pengadaan |
| Stok komponen | Stok per lokasi, penerimaan dan alasan asal stok | Halaman Komponen → Stok |
| Transfer komponen | Pindah kuantitas antar lokasi, validasi stok atomik, cek kompatibilitas, otorisasi Supervisor/Admin | Halaman Komponen → Transfer |
| Permintaan pengadaan | Request → approved → ordered → received; barang diterima menambah stok atomik satu kali | Halaman Komponen → Pengadaan |
| Perintah tertunda | SQLite outbox terpisah dari inventaris lama, replay operation UUID, kendali pengguna | Dashboard → Periksa Antrean Operasi Cloud |

### Aturan bisnis yang ditegakkan di PostgreSQL

1. **PASS tidak berarti siap pakai.** PASS wajib dilengkapi konfirmasi kecocokan baterai, referensi SOP, dan durasi. Kesiapan harus direview terpisah oleh Supervisor/Admin.
2. FAIL atau INCOMPLETE setelah READY mencabut READY. Membuka perbaikan atau laporan kekurangan komponen juga mencabut READY.
3. Charger tidak dapat menjadi READY jika ada perbaikan/kekurangan yang belum selesai. Charger yang selesai diperbaiki perlu pengujian PASS **setelah** perbaikan terakhir.
4. Pemeriksaan yang mengubah kesiapan menggunakan `SELECT ... FOR UPDATE` pada charger sehingga inspeksi, perbaikan, kekurangan, dan review tidak saling race pada dua perangkat.
5. Hanya Supervisor/Admin dapat mengubah keputusan READY, menutup perbaikan, mengelola katalog komponen, menerima stok, mentransfer komponen, dan memproses status pengadaan.
6. Transfer hanya mengurangi stok jika tersedia. Lokasi tujuan bertambah dalam transaksi **yang sama**; kepemilikan komponen yang melekat pada charger harus cocok. Konfirmasi kompatibilitas wajib dan tidak menggantikan pemeriksaan teknis nyata.
7. Receiving pengadaan hanya dapat dilakukan dari status `ordered`; menerima ulang dengan operation ID yang sama **tidak menggandakan stok**. State transition yang tidak sah ditolak.
8. Seluruh workflow command menggunakan `operation_id` UUID per organisasi untuk idempotensi. Aktor ditentukan dari JWT yang diverifikasi oleh Edge Function, bukan nilai yang diberikan Android.
9. Tabel baru RLS SELECT untuk anggota aktif organisasi saja. Mutasi tabel langsung oleh `anon` dan `authenticated` ditolak; RPC `dcms_workflow_command` hanya dieksekusi oleh backend service role.
10. Ketika migrasi foto SQLite berstatus `pending_photos`, perubahan workflow workshop diblokir sampai migrasi selesai.

## Source map

- `supabase/sql-reference/m3_workflow_schema.sql`: tabel, constraints, foreign keys, RLS, client grants.
- `supabase/sql-reference/m3_workflow_rpc.sql`: SQL RPC idempotent + role/stock/readiness invariants; sudah diperbarui untuk locking concurrency.
- `supabase/sql-reference/m3_workflow_fk_indexes.sql`: indeks reviewer/shortage.
- `supabase/functions/workshop-workflows/index.ts`: validasi JWT, confirmed email, org dan body; pemanggilan RPC service-only.
- `lib/features/workflows/data/workshop_workflow_repository.dart`: server reads, immutable operation & HTTP gateway; commands staged in separate outbox before sending.
- `lib/features/workflows/data/workflow_outbox.dart`: `dcms_workflow_outbox.db` per-user pending operation, cache identifier organisasi dan idempotent replay.
- `lib/features/workflows/presentation/charger_workflow_screen.dart`: inspeksi, readiness, repair, shortage.
- `lib/features/workflows/presentation/workshop_parts_screen.dart`: katalog, stok, transfer, pengadaan.
- `lib/features/workflows/presentation/pending_workflows_screen.dart`: retry/drop pending operations.
- `test/workflow_operation_test.dart`: immutable retry payload dan ID handling.
- `project-map.md`: dependensi lintas modul, termasuk modul lama SQLite yang tetap dilestarikan.

## Cara menjalankan

```powershell
cd D:\MyProject\DCMS
git pull origin main
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter run --dart-define-from-file=dcms.local.json
```

Masuk dengan akun Supabase Auth yang menjadi anggota aktif `DCMS Workshop`. Bila inventaris lama masih di SQLite, backup dan migrasikan data terlebih dahulu. Jangan mendaftarkan aset riil baru ke workshop cloud yang masih kosong bila nanti akan mengimpor UUID dan kode aset dari HP lama.

### Tes Android yang wajib sebelum produksi

- [ ] Login Admin, Supervisor, dan Teknisi; akses dibatasi sesuai role (uji HTTP 403).
- [ ] Registrasi dummy charger Workshop *hanya setelah migrasi lama diselesaikan atau dinyatakan tidak ada data lokal*.
- [ ] Catat PASS dengan SOP/durasi; pastikan readiness belum READY.
- [ ] Supervisor mereview READY, kemudian tes FAIL: readiness kembali NOT READY.
- [ ] Buka repair dan shortage; pastikan READY ditolak sampai ditutup, dan perlu PASS setelah perbaikan.
- [ ] Buat part dan dua lokasi workshop; terima 5 unit, transfer 3; stok asal 2 tujuan 3.
- [ ] Transfer 999 unit ditolak tanpa mengubah stok.
- [ ] Ajukan purchase 4 unit; setujui, tandai ordered, receive; stok bertambah tepat 4.
- [ ] Matikan jaringan pada saat transfer/receipt, lalu restart app; operasi belum pasti muncul di **Antrean Operasi Cloud**, retry dengan UUID yang sama tidak menggandakan stok.
- [ ] Uji akun dicabut aksesnya: perintah offline yang belum terkirim ditolak saat replay ke backend.
- [ ] Uji dua perangkat mengubah kesiapan dan membuka perbaikan bersamaan: kondisi READY tidak boleh salah.
- [ ] Periksa Security Advisor Supabase dan Android release build, lalu verifikasi foto, QR, audit, dan Excel masih berfungsi.

### Batas saat ini

- SQLite outbox **hanya** untuk perintah workflow M3. Fitur charger utama, Excel import dan foto masih menggunakan alur online dari M2.4; belum ada sinkronisasi offline dua-arah menyeluruh.
- Perintah disimpan pada database aplikasi privat, **belum terenkripsi oleh aplikasi**; evaluasi perlindungan device-level, Android backup, dan kebijakan perusahaan sebelum menyimpan data sensitif secara offline.
- Jika login/user membership belum pernah diverifikasi online pada perangkat, operasi offline tidak dapat diantrikan. Membership cache hanya digunakan untuk staging; backend selalu memeriksa keanggotaan aktif saat replay.
- Pengiriman ulang saat koneksi kembali masih dikendalikan pengguna melalui tombol **Antrean Operasi Cloud**, belum ada background scheduler.
- Backup PostgreSQL + Storage yang diuji dan disimpan offsite belum dibuat. Backup ZIP lama bukan backup cloud.
- Nilai stok belum memiliki modul reservasi pesanan. Pembayaran/purchasing vendor belum terintegrasi.
- Verifikasi teknis kompatibilitas komponen membutuhkan prosedur kerja perusahaan; checkbox tidak boleh dianggap verifikasi elektronik otomatis.

**Keamanan:** Jangan commit data pelanggan, serial asli, foto alat nyata atau service-role key ke GitHub. Supabase Security Advisor sebelumnya menandai leaked-password protection belum aktif.
