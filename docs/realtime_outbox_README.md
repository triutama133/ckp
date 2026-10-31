Realtime Outbox Worker — README
================================

What this does
--------------
This repository includes a database-side outbox (see `scripts/outbox_and_trigger.sql`) and a server-side worker `tools/realtime_outbox_worker.js`.

- The DB trigger writes a minimal event row to `public.realtime_outbox` when `public.messages` changes.
- The worker runs on a trusted server, reads unsent outbox rows, and broadcasts them to a channel using the Supabase `service_role` key.

Why use an outbox
-----------------
When WAL/replication is unavailable in a Supabase project, an outbox + worker provides reliable, auditable delivery of domain events to consumers while keeping application tables protected by RLS.

Setup
-----
1. Run SQL in Supabase Console -> SQL Editor:

```sql
-- creates realtime_outbox, push function, trigger
\i scripts/outbox_and_trigger.sql
```

2. Deploy the worker to a server (or run locally for testing):

```bash
# install deps
npm init -y
npm install @supabase/supabase-js dotenv

# set env: SUPABASE_URL, SUPABASE_SERVICE_ROLE
export SUPABASE_URL="https://...supabase.co"
export SUPABASE_SERVICE_ROLE="<service_role_key>"

# run
node tools/realtime_outbox_worker.js
```

3. Client-side: subscribe to broadcast channel

Clients can subscribe to the broadcast channel `outbox:messages` (or `outbox:<table_name>`) and listen for `broadcast` events.

Example (supabase-js):
```js
const client = createClient(SUPABASE_URL, SUPABASE_ANON_KEY);
const ch = client.channel('outbox:messages');
ch.on('broadcast', { event: '*' }, (payload) => console.log('payload', payload));
ch.subscribe();
```

Security notes
--------------
- Never expose `SUPABASE_SERVICE_ROLE` in client code. Keep it on server infrastructure only.
- The outbox approach reads domain activity and broadcasts payloads—ensure the payload contains only non-sensitive fields.
- After Supabase enables WAL/replication for your project, prefer `postgres_changes` with RLS rather than custom outbox.

Rollout plan
------------
1. Deploy outbox + worker in a staging environment.
2. Adjust payloads to include only necessary fields (avoid sensitive PII).
3. Monitor worker logs and outbox growth; implement retention/archival if needed.
4. When Supabase enables replication, migrate to `postgres_changes` and remove outbox trigger.
