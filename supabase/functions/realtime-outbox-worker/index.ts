import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.95.3";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const CLIENT_COOLDOWN_MS = 5000;
let lastClientRunAt = 0;

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE) {
  console.error("❌ Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY env");
}

const supabase = SUPABASE_URL && SUPABASE_SERVICE_ROLE
  ? createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE, {
    auth: { persistSession: false, autoRefreshToken: false },
    realtime: { params: { eventsPerSecond: 100 } },
  })
  : null;

async function fetchOutboxBatch(limit = 50) {
  if (!supabase) throw new Error("Server configuration missing");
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
  if (!supabase) throw new Error("Server configuration missing");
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
  if (!supabase) throw new Error("Server configuration missing");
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
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  if (!supabase || !SUPABASE_SERVICE_ROLE) {
    return new Response(
      JSON.stringify({ success: false, error: "Server configuration missing" }),
      { status: 500, headers: { "Content-Type": "application/json" } },
    );
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.startsWith("Bearer ")
    ? authHeader.slice("Bearer ".length).trim()
    : "";
  if (!bearer) {
    return new Response(
      JSON.stringify({ success: false, error: "Missing bearer token" }),
      { status: 401, headers: { "Content-Type": "application/json" } },
    );
  }

  const isServiceCaller = bearer === SUPABASE_SERVICE_ROLE;
  if (!isServiceCaller) {
    const { data: userData, error: userErr } = await supabase.auth.getUser(bearer);
    if (userErr || !userData?.user?.id) {
      return new Response(
        JSON.stringify({ success: false, error: "Unauthorized" }),
        { status: 401, headers: { "Content-Type": "application/json" } },
      );
    }

    const now = Date.now();
    if (now - lastClientRunAt < CLIENT_COOLDOWN_MS) {
      return new Response(
        JSON.stringify({ success: true, skipped: "cooldown" }),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }
    lastClientRunAt = now;
  }

  try {
    const result = await processOutbox();
    return new Response(JSON.stringify(result), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err) {
    console.error(`❌ Error: ${err}`);
    return new Response(
      JSON.stringify({
        success: false,
        error: err instanceof Error ? err.message : String(err),
      }),
      { status: 500, headers: { "Content-Type": "application/json" } },
    );
  }
});
