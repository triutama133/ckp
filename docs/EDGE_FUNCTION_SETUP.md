# Setup Supabase Edge Function via Dashboard

## Step 1: Buka Supabase Dashboard

1. Pergi ke https://app.supabase.com
2. Pilih project Anda
3. Di sidebar kiri, cari **"Functions"** (atau **"Edge Functions"**)

## Step 2: Create New Function

1. Klik **"Create a new function"** atau **"+"**
2. Masukkan nama: `realtime-outbox-worker`
3. Pilih language: **TypeScript** (default)
4. Klik **"Create function"**

## Step 3: Copy Code

Supabase akan membuka editor. Hapus placeholder code dan paste ini:

```typescript
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.95.3";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE) {
  console.error("Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY env");
  Deno.exit(1);
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE, {
  realtime: { params: { eventsPerSecond: 100 } },
});

async function fetchOutboxBatch(limit = 50) {
  const { data, error } = await supabase
    .from("realtime_outbox")
    .select("*")
    .eq("sent", false)
    .order("created_at", { ascending: true })
    .limit(limit);

  if (error) {
    console.error("Error fetching outbox:", error);
    throw error;
  }
  return data || [];
}

async function markSent(id: string) {
  const { error } = await supabase
    .from("realtime_outbox")
    .update({ sent: true, sent_at: new Date().toISOString() })
    .eq("id", id);

  if (error) {
    console.error("Error marking sent:", error);
    throw error;
  }
}

async function broadcastEvent(outboxRow: any) {
  const channelName = `outbox:${outboxRow.table_name}`;
  const ch = supabase.channel(channelName);
  const eventName = outboxRow.event_type.toLowerCase();

  try {
    await ch.send({
      type: "broadcast",
      event: eventName,
      payload: outboxRow.payload,
    });
  } catch (err) {
    console.log(`Fallback: subscribing to ${channelName} before send`);
    await new Promise<void>((resolve, reject) => {
      const t = setTimeout(() => reject(new Error("subscribe timeout")), 5000);
      ch.subscribe((status: string) => {
        if (status === "SUBSCRIBED") {
          clearTimeout(t);
          resolve();
        }
      });
    });
    await ch.send({
      type: "broadcast",
      event: eventName,
      payload: outboxRow.payload,
    });
  }
}

async function processOutbox() {
  try {
    const rows = await fetchOutboxBatch(50);
    console.log(`Processing ${rows.length} outbox rows`);

    for (const row of rows) {
      try {
        console.log(`Broadcasting id=${row.id} table=${row.table_name} event=${row.event_type}`);
        await broadcastEvent(row);
        await markSent(row.id);
        console.log(`Marked sent id=${row.id}`);
      } catch (err) {
        console.error(`Failed to broadcast id=${row.id}:`, err);
      }
    }

    return { success: true, processed: rows.length };
  } catch (err) {
    console.error("Outbox processing error:", err);
    return { success: false, error: String(err) };
  }
}

serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  const result = await processOutbox();
  return new Response(JSON.stringify(result), {
    headers: { "Content-Type": "application/json" },
  });
});
```

## Step 4: Deploy

1. Klik **"Deploy"** button (top right)
2. Tunggu build selesai (1-2 menit)
3. Akan muncul URL: `https://YOUR_PROJECT_ID.functions.supabase.co/realtime-outbox-worker`

## Step 5: Setup Scheduling

### Option A: Via External Cron Service (FREE)

Gunakan https://cron-job.org (gratis, reliable)

1. Buka https://cron-job.org
2. **Login/Register** (free)
3. Klik **"Create Cronjob"**
4. Atur:
   - **URL**: `https://YOUR_PROJECT_ID.functions.supabase.co/realtime-outbox-worker`
   - **Method**: POST
   - **Execution time**: Every 2 minutes
   - **Schedule**: Enabled
5. Klik **"Create"**

Sekarang setiap 2 menit, worker akan jalan otomatis.

### Option B: Via Flutter App (Run in App)

Tambah di `main.dart` atau `app_state.dart`:

```dart
// Run worker every 2 minutes
Timer.periodic(Duration(minutes: 2), (_) async {
  try {
    await Supabase.instance.client
      .functions
      .invoke('realtime-outbox-worker', method: HttpMethod.post);
  } catch (e) {
    print('Worker error: $e');
  }
});
```

## Step 6: Verify It's Working

1. Di dashboard, klik function
2. Klik **"Logs"** tab
3. Trigger test:
   ```bash
   curl -X POST https://YOUR_PROJECT_ID.functions.supabase.co/realtime-outbox-worker \
     -H "Authorization: Bearer YOUR_ANON_KEY" \
     -H "Content-Type: application/json"
   ```
4. Lihat logs - harus muncul output dari function

## Troubleshooting

### Function gagal deploy?
- Check error di **"Logs"** tab
- Pastikan syntax TypeScript benar
- Try redeploy

### "Missing env variables"?
- Supabase otomatis inject `SUPABASE_URL` dan `SUPABASE_SERVICE_ROLE_KEY`
- Tidak perlu setup manual secrets

### Logs tidak muncul?
- Trigger manual test (curl di atas)
- Check apakah `realtime_outbox` table ada di DB

---

**Selesai!** Edge Function sekarang running dan polling outbox setiap 2 menit.
