// Supabase Edge Function: send_push (FCM HTTP v1)
// Expects JSON: { user_id, title, body }
// Auth: caller must send a user JWT (Authorization: Bearer <jwt>) and may only
// push to themselves or to users who share a group where the caller is an
// accepted member. Server-side callers may use the service-role key instead.
// Env required:
// - SUPABASE_URL
// - SUPABASE_SERVICE_ROLE_KEY
// - FIREBASE_SERVICE_ACCOUNT_JSON (full JSON string of service account key)
// Optional:
// - FIREBASE_PROJECT_ID (fallback to service account project_id)
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const serviceAccountRaw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON") ?? "";
const projectIdEnv = Deno.env.get("FIREBASE_PROJECT_ID") ?? "";

type ServiceAccount = {
  client_email: string;
  private_key: string;
  token_uri?: string;
  project_id?: string;
};

function base64UrlEncode(input: Uint8Array): string {
  return btoa(String.fromCharCode(...input))
    .replace(/\+/g, "-")
    .replace(/\//g, "_")
    .replace(/=+$/g, "");
}

function toUtf8Bytes(str: string): Uint8Array {
  return new TextEncoder().encode(str);
}

async function createSignedJwt(sa: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "RS256", typ: "JWT" };
  const payload = {
    iss: sa.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: sa.token_uri ?? "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  };

  const encodedHeader = base64UrlEncode(
    toUtf8Bytes(JSON.stringify(header)),
  );
  const encodedPayload = base64UrlEncode(
    toUtf8Bytes(JSON.stringify(payload)),
  );
  const signingInput = `${encodedHeader}.${encodedPayload}`;

  const pem = sa.private_key
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\n/g, "");
  const keyBytes = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));

  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    keyBytes.buffer,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    { name: "RSASSA-PKCS1-v1_5" },
    cryptoKey,
    toUtf8Bytes(signingInput),
  );
  const encodedSig = base64UrlEncode(new Uint8Array(signature));
  return `${signingInput}.${encodedSig}`;
}

async function getGoogleAccessToken(sa: ServiceAccount): Promise<string> {
  const assertion = await createSignedJwt(sa);
  const form = new URLSearchParams({
    grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
    assertion,
  });

  const tokenRes = await fetch(sa.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: form.toString(),
  });
  if (!tokenRes.ok) {
    throw new Error(`token endpoint failed: ${tokenRes.status} ${await tokenRes.text()}`);
  }
  const tokenBody = await tokenRes.json();
  const accessToken = tokenBody?.access_token as string | undefined;
  if (!accessToken) throw new Error("missing access_token from google");
  return accessToken;
}

const MAX_TITLE = 100;
const MAX_BODY = 500;

function restHeaders(): Record<string, string> {
  return { "apikey": serviceKey, "Authorization": `Bearer ${serviceKey}` };
}

async function getCallerId(bearer: string): Promise<string | null> {
  const res = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { "apikey": serviceKey, "Authorization": `Bearer ${bearer}` },
  });
  if (!res.ok) return null;
  const user = await res.json();
  return typeof user?.id === "string" ? user.id : null;
}

// True when target belongs (any status) to a group where caller is accepted.
// Covers both group notifications and invites to not-yet-accepted users.
async function sharesGroup(callerId: string, targetId: string): Promise<boolean> {
  const mine = await fetch(
    `${supabaseUrl}/rest/v1/group_members?user_id=eq.${encodeURIComponent(callerId)}` +
      `&status=eq.accepted&deleted_at=is.null&select=group_id`,
    { headers: restHeaders() },
  );
  if (!mine.ok) return false;
  const groupIds = ((await mine.json()) ?? [])
    .map((r: { group_id: string }) => r.group_id)
    .filter(Boolean);
  if (groupIds.length === 0) return false;

  const inList = groupIds.map((g: string) => `"${g.replace(/"/g, "")}"`).join(",");
  const theirs = await fetch(
    `${supabaseUrl}/rest/v1/group_members?user_id=eq.${encodeURIComponent(targetId)}` +
      `&group_id=in.(${encodeURIComponent(inList)})&deleted_at=is.null&select=id&limit=1`,
    { headers: restHeaders() },
  );
  if (!theirs.ok) return false;
  return ((await theirs.json()) ?? []).length > 0;
}

serve(async (req) => {
  try {
    if (req.method !== "POST") {
      return new Response("Method not allowed", { status: 405 });
    }
    if (!supabaseUrl || !serviceKey || !serviceAccountRaw) {
      return new Response("Missing env vars", { status: 500 });
    }
    const sa = JSON.parse(serviceAccountRaw) as ServiceAccount;
    if (!sa.client_email || !sa.private_key) {
      return new Response("Invalid FIREBASE_SERVICE_ACCOUNT_JSON", { status: 500 });
    }
    const projectId = projectIdEnv || sa.project_id;
    if (!projectId) {
      return new Response("Missing FIREBASE_PROJECT_ID/project_id", { status: 500 });
    }

    const authHeader = req.headers.get("Authorization") ?? "";
    const bearer = authHeader.startsWith("Bearer ") ? authHeader.slice(7) : "";
    if (!bearer) return new Response("Missing bearer token", { status: 401 });

    const payload = await req.json();
    const user_id = String(payload?.user_id ?? "").trim();
    const title = String(payload?.title ?? "").trim().slice(0, MAX_TITLE);
    const body = String(payload?.body ?? "").trim().slice(0, MAX_BODY);
    if (!user_id || !title || !body) {
      return new Response("Invalid payload", { status: 400 });
    }

    if (bearer !== serviceKey) {
      const callerId = await getCallerId(bearer);
      if (!callerId) return new Response("Unauthorized", { status: 401 });
      if (callerId !== user_id && !(await sharesGroup(callerId, user_id))) {
        return new Response("Forbidden: no shared group with target", { status: 403 });
      }
    }

    const tokensRes = await fetch(
      `${supabaseUrl}/rest/v1/device_tokens?user_id=eq.${encodeURIComponent(user_id)}&select=token`,
      { headers: restHeaders() },
    );
    const tokens = await tokensRes.json();
    const tokenList = (tokens ?? []).map((t: { token: string }) => t.token).filter(Boolean);
    if (tokenList.length === 0) {
      return new Response(JSON.stringify({ ok: true, sent: 0 }), { status: 200 });
    }

    const accessToken = await getGoogleAccessToken(sa);
    const endpoint = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;
    const results: Array<{ token: string; ok: boolean; status?: number; body?: unknown }> = [];

    for (const token of tokenList) {
      const res = await fetch(endpoint, {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": `Bearer ${accessToken}`,
        },
        body: JSON.stringify({
          message: {
            token,
            notification: { title, body },
            data: { user_id: String(user_id) },
            android: {
              priority: "high",
              notification: { channel_id: "push_notifications" },
            },
            apns: {
              headers: { "apns-priority": "10" },
              payload: { aps: { sound: "default", "content-available": 1 } },
            },
          },
        }),
      });
      if (res.ok) {
        results.push({ token, ok: true, body: await res.json() });
      } else {
        const errText = await res.text();
        results.push({ token, ok: false, status: res.status, body: errText });
        // Cleanup stale tokens reported by FCM so future sends are cleaner.
        if (errText.includes("UNREGISTERED")) {
          await fetch(`${supabaseUrl}/rest/v1/device_tokens?token=eq.${encodeURIComponent(token)}`, {
            method: "DELETE",
            headers: {
              "apikey": serviceKey,
              "Authorization": `Bearer ${serviceKey}`,
            },
          });
        }
      }
    }

    const sent = results.filter((r) => r.ok).length;
    return new Response(JSON.stringify({ ok: true, sent, total: tokenList.length, results }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(`Error: ${e}`, { status: 500 });
  }
});
