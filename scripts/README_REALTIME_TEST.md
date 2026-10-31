Realtime test for CKP + Supabase

Purpose
- Verify Realtime subscription behavior and RLS for group-based tables.

Prerequisites
- Node.js (16+)
- npm
- A Supabase project with Realtime enabled
- Two test users with JWTs (JWT_A and JWT_B). These can be generated via Supabase auth or using a server-side helper.

Files
- `scripts/realtime_test.js` — test script

Setup
1. From the workspace root run:

```bash
npm init -y
npm install @supabase/supabase-js dotenv
```

2. Create a `.env` file in the project root with the following values:

```
SUPABASE_URL=https://your-project.supabase.co
SUPABASE_ANON_KEY=public-anon-key
JWT_A=<jwt-for-user-A>
JWT_B=<jwt-for-user-B>
GROUP_ID=<group-id-to-test>
```

Notes
- Use anon key and user JWTs (do NOT use `service_role` key in clients).
- Ensure RLS policies are in place to prevent unauthorized reads. The test expects at least one of the JWTs to be a legitimate member of `GROUP_ID`.

Running

```bash
node scripts/realtime_test.js
```

Interpreting results
- If `ClientA`/`ClientB` SELECT returns errors about RLS, you need to update policies.
- If the realtime insertion is not delivered to client B, check Realtime settings (public access, enabled tables) and RLS policies for the `messages` table.

If you want, I can also generate example RLS SQL policies for `group_members` and `messages` to paste into the Supabase SQL editor.