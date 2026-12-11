# VPS Migration Guide (Service + Database)

Panduan ini menjelaskan strategi migrasi dari arsitektur saat ini (Supabase-managed cloud) ke arsitektur **self-hosted di VPS** untuk service backend dan database.

## 1. Tujuan Migrasi

Alasan umum migrasi ke VPS:
- kontrol penuh atas database, service, dan kebijakan data,
- biaya lebih prediktif saat scale,
- fleksibilitas custom logic backend.

Target hasil:
- backend API berjalan di VPS,
- PostgreSQL berjalan di VPS,
- realtime group tetap berjalan,
- data personal tetap local-first seperti keputusan produk saat ini.

## 2. Arsitektur Target (Direkomendasikan)

Komponen minimal production:
1. Reverse proxy: `Nginx` + TLS (`Let's Encrypt`).
2. API service: `Node.js/Express` (bisa reuse dari `docs/archive/vps-server-prototype/` lalu diperluas).
3. PostgreSQL: instance dedicated di VPS (atau managed Postgres eksternal).
4. Realtime layer:
   - opsi A: WebSocket service (Socket.IO),
   - opsi B: Postgres LISTEN/NOTIFY + WS gateway,
   - opsi C: Redis Pub/Sub + WS gateway.
5. Background worker/scheduler (cron/systemd/celery/bullmq) untuk job berkala.
6. Monitoring: healthcheck + metrics + log aggregation.

Skema deployment yang aman:
- API dan worker dalam container.
- Postgres tidak di-expose publik; akses hanya dari network internal.
- Backup Postgres otomatis harian ke storage terpisah.

## 3. Strategi Migrasi Bertahap (Tanpa Big-Bang)

## Fase 0: Persiapan
1. Bekukan perubahan schema besar.
2. Finalisasi schema canonical PostgreSQL (berdasarkan `supabase/db_schema.txt` + migration aktif).
3. Tentukan identitas user global (`user_id`) yang tidak berubah selama migrasi.
4. Siapkan feature flags di app:
   - `USE_VPS_API`,
   - `USE_VPS_REALTIME`,
   - `USE_VPS_DB_SYNC`.

## Fase 1: Siapkan VPS (Shadow Environment)
1. Provision VPS (CPU/RAM/disk sesuai kapasitas awal).
2. Install Docker + Docker Compose.
3. Deploy stack awal:
   - `postgres`,
   - `api`,
   - `realtime gateway` (opsional di awal),
   - `nginx`.
4. Terapkan schema dan seed data dasar.

## Fase 2: Data Migration Awal (Bulk)
1. Export data dari Supabase PostgreSQL (table yang dipakai app).
2. Import ke PostgreSQL VPS.
3. Verifikasi row count, FK integrity, dan data penting:
   - `users`, `groups`, `group_members`,
   - `accounts`, `categories`, `goals`,
   - `transactions`, `messages`,
   - `gold_*`, `notifications`, `device_tokens`.

## Fase 3: Dual-Write Terbatas (Opsional tapi disarankan)
1. Untuk fitur grup, tulis ke Supabase + VPS sementara.
2. Bandingkan hasil data periodik (consistency check).
3. Perbaiki mismatch sebelum cutover.

## Fase 4: Cutover Bertahap
1. Alihkan endpoint app ke VPS untuk fitur grup dulu.
2. Monitor error rate, latency, dan data consistency.
3. Jika stabil, matikan write path Supabase untuk fitur yang sudah pindah.

## Fase 5: Decommission
1. Supabase tetap read-only sementara (masa observasi).
2. Setelah masa aman, hentikan komponen Supabase yang tidak dipakai.

## 4. Mapping Komponen CKP Saat Ini ke VPS

1. `GroupService` remote provider:
- dari `supabase` ke `vps` (sudah ada pondasi di `lib/services/group_service.dart`).

2. Sync service:
- endpoint sync cloud diarahkan ke API VPS.
- personal data tetap local-only sesuai kebijakan terbaru.

3. Realtime:
- event group (`messages`, `transactions`, `accounts`, `goals`, dst) diteruskan via WS gateway.

4. Push:
- service push dipindah ke worker VPS dengan FCM server key.

## 5. Auth Strategy Saat Migrasi

Pilihan realistis:
1. **Transitional**: tetap pakai Supabase Auth sementara, backend VPS memverifikasi JWT.
2. **Final**: pindah ke auth sendiri (Keycloak/Auth0/Clerk/custom).

Rekomendasi:
- jangan migrasi auth di waktu yang sama dengan migrasi DB + realtime jika tim kecil.
- lakukan auth migration sebagai fase terpisah setelah core data stabil.

## 6. Security Baseline di VPS

Wajib minimum:
1. Nginx TLS + redirect HTTP -> HTTPS.
2. Firewall:
   - buka hanya `80/443`,
   - port DB internal only.
3. Secrets via env/secret manager (jangan hardcode).
4. DB user terpisah (app user non-superuser).
5. Audit log untuk endpoint sensitif (group membership, ownership transfer, delete).
6. Rate limiting + request validation.

## 7. Backup dan Recovery

## Backup
1. Full backup Postgres harian (`pg_dump`).
2. WAL/archive (jika butuh point-in-time recovery).
3. Simpan backup ke storage terpisah dari VPS (S3/backblaze/object storage).

## Recovery Drill
1. Restore backup ke environment staging minimal 1x per bulan.
2. Verifikasi aplikasi bisa query data pasca-restore.

## 8. Monitoring Minimum

Metric penting:
- API latency p95/p99,
- error rate 4xx/5xx,
- DB CPU/memory/disk,
- active websocket connections,
- queue/worker lag,
- failed job count.

Log penting:
- auth failure,
- sync conflict/error,
- realtime publish failure,
- DB constraint violation.

## 9. Rollback Plan

Jika cutover bermasalah:
1. Aktifkan kembali endpoint Supabase via feature flag.
2. Freeze write di VPS sementara.
3. Evaluasi gap data selama incident window.
4. Lakukan replay data yang tertinggal sebelum retry cutover.

## 10. Checklist Cutover (Praktis)

Pra-cutover:
1. Schema parity check lulus.
2. Row count check lulus.
3. Endpoint healthcheck hijau.
4. TLS valid dan domain siap.
5. Backup fresh tersedia.

Saat cutover:
1. Aktifkan `USE_VPS_API` untuk cohort kecil.
2. Pantau 30-60 menit.
3. Jika aman, naikkan traffic bertahap.

Pasca-cutover:
1. Jalankan consistency audit.
2. Pantau error & realtime delay 24-72 jam.
3. Dokumentasikan temuan dan finalisasi decommission plan.

## 11. Referensi Repo Terkait

- `docs/archive/vps-server-prototype/README.md`
- `docs/archive/vps-server-prototype/docker-compose.yml`
- `docs/archive/vps-server-prototype/db.sql`
- `docs/05-operations-runbook.md`

## 12. Catatan Penting untuk CKP Saat Ini

Karena kebijakan terbaru:
- `messages` sudah local-only + realtime grup,
- data personal tidak lagi disync cloud.

Maka migrasi VPS sebaiknya fokus dulu pada:
1. data dan realtime **scope grup**,
2. endpoint kolaborasi grup,
3. push notification server-side.

Ini membuat risk migrasi lebih kecil dibanding memindahkan seluruh data sekaligus.
