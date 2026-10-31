# Realtime Outbox Worker - Supabase Edge Function

Menggantikan Node.js worker dengan Supabase Edge Function (serverless, gratis, hosted di Supabase).

## Setup

### 1. Deploy Function ke Supabase

```bash
# Install Supabase CLI
npm install -g supabase

# Login ke Supabase
supabase login

# Deploy function
supabase functions deploy realtime-outbox-worker --project-id YOUR_PROJECT_ID
```

### 2. Configure Secrets (dari Dashboard Supabase)

Di Supabase dashboard → Functions → realtime-outbox-worker:
- Tidak perlu secrets, function otomatis access DB dengan service role

### 3. Trigger Function dengan Scheduled Job

#### Option A: Via Supabase Cron (Built-in)
Tambah ke `supabase/config.toml`:
```toml
[functions.realtime-outbox-worker]
import_map = "./import_map.json"

[functions.realtime-outbox-worker.cron]
schedule = "*/2 * * * *"  # Every 2 minutes
```

Deploy dengan:
```bash
supabase push
```

#### Option B: Via HTTP (pilih salah satu)

**Manual trigger** (development):
```bash
curl -X POST https://YOUR_PROJECT.supabase.co/functions/v1/realtime-outbox-worker \
  -H "Authorization: Bearer YOUR_ANON_KEY"
```

**Via Flutter app** (setiap 2 menit):
```dart
Timer.periodic(Duration(minutes: 2), (_) async {
  try {
    await Supabase.instance.client.functions.invoke(
      'realtime-outbox-worker',
      method: HttpMethod.post,
    );
  } catch (e) {
    print('Worker trigger error: $e');
  }
});
```

**Via External Cron Service** (free options):
- EasyCron
- Cron-job.org
- AWS Lambda + EventBridge

POST ke: `https://YOUR_PROJECT.supabase.co/functions/v1/realtime-outbox-worker`

## How It Works

1. Function dipanggil (via cron, HTTP, atau timer)
2. Query `realtime_outbox` untuk unsent events
3. Broadcast setiap event ke `outbox:TABLE_NAME` channel
4. Mark as sent dalam DB
5. Retry failed events pada call berikutnya

## Benefits

✅ **Serverless** - no server to manage atau pay  
✅ **Scalable** - auto-scaling built-in  
✅ **Secure** - service role key di Supabase, tidak di client  
✅ **Fast** - Deno runtime, cold start < 1s  
✅ **Integrated** - native Supabase, tidak perlu external service  

## Troubleshooting

### Check Logs
```bash
supabase functions logs realtime-outbox-worker --project-id YOUR_PROJECT_ID
```

### Test Function
```bash
supabase functions serve  # local test
curl http://localhost:54321/functions/v1/realtime-outbox-worker -X POST
```

### Verify Trigger
Setup uptime monitor atau check function invocation count di Dashboard.

## Old Node.js Worker (Deprecated)

File `tools/realtime_outbox_worker.js` tidak perlu lagi. Bisa dihapus setelah Edge Function berhasil deployed.

Untuk development local saja, masih bisa jalankan Node.js worker dengan:
```bash
npm run start:worker
```
