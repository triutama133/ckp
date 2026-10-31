import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.95.3";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL");
const SUPABASE_SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

console.log(`🚀 Edge Function initialized`);
console.log(`   SUPABASE_URL: ${SUPABASE_URL ? '✓' : '✗'}`);
console.log(`   SUPABASE_SERVICE_ROLE_KEY: ${SUPABASE_SERVICE_ROLE ? '✓ SET' : '✗ NOT SET'}`);

if (!SUPABASE_URL) {
  console.error("❌ Missing SUPABASE_URL env");
  Deno.exit(1);
}

if (!SUPABASE_SERVICE_ROLE) {
  console.error("❌ Missing SUPABASE_SERVICE_ROLE_KEY env - please set it in Supabase dashboard");
  console.log("   Instructions: Supabase > Project Settings > Edge Functions > Environment Variables");
  console.log("   Add: SUPABASE_SERVICE_ROLE_KEY = your-service-role-key");
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE || "temp", {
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
    // Send directly with service role
    await ch.send({
      type: "broadcast",
      event: eventName,
      payload: outboxRow.payload,
    });
  } catch (err) {
    // Fallback: subscribe first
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
        // Don't mark sent; will retry next call
      }
    }

    return { success: true, processed: rows.length };
  } catch (err) {
    console.error("Outbox processing error:", err);
    return { success: false, error: err.message };
  }
}

serve(async (req) => {
  console.log(`\n📨 [${new Date().toISOString()}] Realtime worker invoked`);
  console.log(`   Method: ${req.method}`);
  
  if (req.method !== "POST") {
    console.log(`   ❌ Method not allowed`);
    return new Response("Method not allowed", { status: 405 });
  }

  // If SERVICE_ROLE_KEY is set, use it. Otherwise, try to process anyway with limited permissions
  if (!SUPABASE_SERVICE_ROLE) {
    console.warn(`⚠️  SERVICE_ROLE_KEY not set - will attempt with available permissions`);
  }

  try {
    const result = await processOutbox();
    console.log(`   ✅ Result: ${JSON.stringify(result)}`);
    
    return new Response(JSON.stringify(result), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    console.error(`   ❌ Error: ${err}`);
    return new Response(
      JSON.stringify({
        success: false,
        error: err.message
      }),
      { status: 500, headers: { "Content-Type": "application/json" } }
    );
  }
});
