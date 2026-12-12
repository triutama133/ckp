// Supabase Edge Function: delete-user
// Deletes the authenticated caller's personal data, removes them from groups
// (reassigning or deleting solo groups), deletes public.users, and deletes
// the auth.users record so the account cannot log back in.
//
// Auth: requires Authorization: Bearer <user_jwt>.
// Env required: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

type Json = Record<string, unknown>;

function json(data: Json, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function rolePriority(role: string | null | undefined): number {
  if (role === "owner") return 0;
  if (role === "admin") return 1;
  return 2;
}

serve(async (req) => {
  if (req.method !== "POST") {
    return json({ error: "Method not allowed" }, 405);
  }

  if (!SUPABASE_URL || !SERVICE_ROLE_KEY) {
    return json({ error: "Server configuration missing" }, 500);
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    const token = authHeader.startsWith("Bearer ")
      ? authHeader.slice("Bearer ".length).trim()
      : "";
    if (!token) {
      return json({ error: "Missing bearer token" }, 401);
    }

    const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: userData, error: userErr } = await admin.auth.getUser(token);
    if (userErr || !userData?.user?.id) {
      return json({ error: "Unauthorized", details: userErr?.message }, 401);
    }
    const callerId = userData.user.id;

    // Helper to fail fast on any DB error.
    const must = async (
      label: string,
      op: PromiseLike<{ error: { message: string } | null }>,
    ) => {
      const { error } = await op;
      if (error) throw new Error(`${label}: ${error.message}`);
    };

    // 1. Inspect every group the caller belongs to or created.
    const { data: myMemberships, error: memErr } = await admin
      .from("group_members")
      .select("group_id")
      .eq("user_id", callerId);
    if (memErr) throw new Error(`group_members lookup: ${memErr.message}`);

    const { data: createdGroups, error: grpErr } = await admin
      .from("groups")
      .select("id, created_by")
      .eq("created_by", callerId);
    if (grpErr) throw new Error(`groups lookup: ${grpErr.message}`);

    const groupIds = new Set<string>();
    for (const row of myMemberships ?? []) {
      if (row.group_id) groupIds.add(String(row.group_id));
    }
    for (const row of createdGroups ?? []) {
      if (row.id) groupIds.add(String(row.id));
    }

    const groupChildTables = [
      "transactions",
      "goals",
      "categories",
      "accounts",
      "gold_transactions",
      "gold_holdings",
      "gold_types",
    ];

    for (const gid of groupIds) {
      const { data: remaining, error: remErr } = await admin
        .from("group_members")
        .select("id, user_id, role, joined_at")
        .eq("group_id", gid)
        .neq("user_id", callerId)
        .eq("status", "accepted")
        .is("deleted_at", null);
      if (remErr) throw new Error(`remaining members(${gid}): ${remErr.message}`);

      if (!remaining || remaining.length === 0) {
        // Solo / abandoned group: remove all group data in FK order.
        for (const table of [
          ...groupChildTables,
          "messages",
          "group_invites",
          "group_key_envelopes",
          "group_members",
        ]) {
          await must(
            `delete ${table} group=${gid}`,
            admin.from(table).delete().eq("group_id", gid),
          );
        }
        await must(
          `delete group ${gid}`,
          admin.from("groups").delete().eq("id", gid),
        );
      } else {
        // Shared group with active members: transfer ownership if needed and
        // detach the deleting user's identity without wiping group history.
        remaining.sort((a, b) => {
          const p = rolePriority(a.role) - rolePriority(b.role);
          if (p !== 0) return p;
          return String(a.joined_at ?? "").localeCompare(String(b.joined_at ?? ""));
        });
        const successor = remaining[0];
        const isCreator = (createdGroups ?? []).some((g) => g.id === gid);

        if (isCreator && successor?.user_id) {
          await must(
            `transfer group ${gid} creator`,
            admin
              .from("groups")
              .update({
                created_by: successor.user_id,
                updated_at: new Date().toISOString(),
              })
              .eq("id", gid),
          );
          if (successor.role !== "owner") {
            await must(
              `promote successor ${successor.id}`,
              admin
                .from("group_members")
                .update({ role: "owner", updated_at: new Date().toISOString() })
                .eq("id", successor.id),
            );
          }
        }

        await must(
          `anonymize messages group=${gid}`,
          admin
            .from("messages")
            .update({ user_id: null })
            .eq("group_id", gid)
            .eq("user_id", callerId),
        );
        for (const table of groupChildTables) {
          await must(
            `detach ${table} group=${gid}`,
            admin
              .from(table)
              .update({ user_id: null })
              .eq("group_id", gid)
              .eq("user_id", callerId),
          );
        }
        await must(
          `delete group_invites created_by=${callerId} group=${gid}`,
          admin
            .from("group_invites")
            .delete()
            .eq("group_id", gid)
            .eq("created_by", callerId),
        );
        await must(
          `delete membership group=${gid}`,
          admin
            .from("group_members")
            .delete()
            .eq("group_id", gid)
            .eq("user_id", callerId),
        );
      }
    }

    // 2. Remove all remaining user-owned personal rows & user profile.
    for (const table of [
      ...groupChildTables,
      "messages",
      "notifications",
      "device_tokens",
      "group_key_envelopes",
      "user_keys",
      "group_members",
    ]) {
      await must(
        `delete ${table} user=${callerId}`,
        admin.from(table).delete().eq("user_id", callerId),
      );
    }
    await must(
      `delete group_invites created_by=${callerId}`,
      admin.from("group_invites").delete().eq("created_by", callerId),
    );
    await must(
      `delete public.users ${callerId}`,
      admin.from("users").delete().eq("id", callerId),
    );

    // 3. Delete the Supabase Auth user last.
    const { error: authDelErr } = await admin.auth.admin.deleteUser(callerId);
    if (authDelErr) {
      throw new Error(`auth.deleteUser: ${authDelErr.message}`);
    }

    return json({ ok: true, deleted_user_id: callerId });
  } catch (e) {
    return json({ error: "Failed to delete account", details: String(e) }, 500);
  }
});
