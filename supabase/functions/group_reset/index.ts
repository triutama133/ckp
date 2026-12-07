import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

if (!SUPABASE_URL || !SERVICE_ROLE_KEY) {
  console.error("Missing SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY env");
}

type Json = Record<string, unknown>;

function json(data: Json, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) {
    return json({ error: "Server configuration missing" }, 500);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.startsWith("Bearer ")
      ? authHeader.slice("Bearer ".length)
      : "";
    if (!token) return json({ error: "Missing bearer token" }, 401);

    const body = await req.json();
    const groupId = String(body?.group_id ?? "").trim();
    const resetAt = String(body?.reset_at ?? new Date().toISOString()).trim();
    if (!groupId) return json({ error: "group_id is required" }, 400);

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // Validate caller identity from JWT and ensure caller is group creator or accepted owner/admin.
    const { data: userData, error: userErr } = await admin.auth.getUser(token);
    if (userErr || !userData?.user?.id) {
      return json({ error: "Unauthorized", details: userErr?.message }, 401);
    }
    const callerId = userData.user.id;

    const { data: groupRow, error: groupErr } = await admin
      .from("groups")
      .select("id, created_by")
      .eq("id", groupId)
      .is("deleted_at", null)
      .maybeSingle();
    if (groupErr) return json({ error: "Group check failed", details: groupErr.message }, 500);
    if (!groupRow) return json({ error: "Group not found" }, 404);

    const { data: member, error: memberErr } = await admin
      .from("group_members")
      .select("id, role")
      .eq("group_id", groupId)
      .eq("user_id", callerId)
      .eq("status", "accepted")
      .is("deleted_at", null)
      .maybeSingle();
    if (memberErr) return json({ error: "Membership check failed", details: memberErr.message }, 500);

    const isCreator = groupRow.created_by === callerId;
    const isAdminRole = member?.role === "owner" || member?.role === "admin";
    if (!isCreator && !isAdminRole) {
      return json(
        { error: "Forbidden: only group owner or admin can reset group data" },
        403,
      );
    }

    const countRows = async (table: string) => {
      const { count, error } = await admin
        .from(table)
        .select("id", { count: "exact", head: true })
        .eq("group_id", groupId)
        .is("deleted_at", null);
      if (error) throw error;
      return count ?? 0;
    };

    const counts = {
      accounts: await countRows("accounts"),
      goals: await countRows("goals"),
      gold_holdings: await countRows("gold_holdings"),
      transactions: await countRows("transactions"),
      gold_transactions: await countRows("gold_transactions"),
      messages: await countRows("messages"),
    };

    const run = async (table: string, payload: Json) => {
      const { error } = await admin.from(table).update(payload).eq("group_id", groupId);
      if (error) throw new Error(`${table}: ${error.message}`);
    };

    await run("accounts", { balance: 0, updated_at: resetAt });
    await run("goals", { current_amount: 0, updated_at: resetAt });
    await run("gold_holdings", { grams: 0, purchase_price: 0, updated_at: resetAt });
    await run("transactions", { deleted_at: resetAt, updated_at: resetAt });
    await run("gold_transactions", { deleted_at: resetAt, updated_at: resetAt });
    await run("messages", { deleted_at: resetAt, updated_at: resetAt });

    return json({
      ok: true,
      group_id: groupId,
      reset_at: resetAt,
      affected_rows_estimate: counts,
      caller_id: callerId,
    });
  } catch (e) {
    return json({ error: "Unhandled error", details: String(e) }, 500);
  }
});
