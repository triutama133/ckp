import dotenv from 'dotenv';
import { createClient } from '@supabase/supabase-js';
import fs from 'fs';

// Usage:
// 1) Install deps: npm install @supabase/supabase-js dotenv prompts
// 2) Create a minimal .env with SUPABASE_URL and SUPABASE_ANON_KEY, or set env vars
// 3) Run: node scripts/create_test_users.mjs

import prompts from 'prompts';

dotenv.config();

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_ANON_KEY = process.env.SUPABASE_ANON_KEY;

if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
  console.error('Missing SUPABASE_URL or SUPABASE_ANON_KEY in environment or .env');
  process.exit(1);
}

const client = createClient(SUPABASE_URL, SUPABASE_ANON_KEY);

async function ensureUser(email, password, label) {
  try {
    console.log(`\n[${label}] Ensuring user ${email}`);
    // Try sign in first
    try {
      const { data, error } = await client.auth.signInWithPassword({ email, password });
      if (error) {
        // If sign in fails, attempt sign up
        console.log(`[${label}] Sign-in failed: ${error.message || error}`);
      } else if (data?.session?.access_token) {
        console.log(`[${label}] Sign-in success`);
        return data.session.access_token;
      }
    } catch (e) {
      // fallthrough to signup
    }

    // Sign up
    const { data: signUpData, error: signUpErr } = await client.auth.signUp({ email, password });
    if (signUpErr) {
      console.log(`[${label}] Sign-up error: ${signUpErr.message || signUpErr}`);
      // If user already exists but cannot sign in (e.g., confirm required), try to get a session via signInWithPassword again
      const { data: s2, error: e2 } = await client.auth.signInWithPassword({ email, password });
      if (e2) {
        console.log(`[${label}] Sign-in after signup failed: ${e2.message || e2}`);
        return null;
      }
      return s2?.session?.access_token ?? null;
    }

    // After signup, sign in to get token (some projects automatically log in)
    const { data: s, error: e } = await client.auth.signInWithPassword({ email, password });
    if (e) {
      console.log(`[${label}] Sign-in after signup failed: ${e.message || e}`);
      return null;
    }
    return s?.session?.access_token ?? null;
  } catch (err) {
    console.log(`[${label}] Unexpected error: ${err}`);
    return null;
  }
}

(async () => {
  const response = await prompts([
    { type: 'text', name: 'userAEmail', message: 'Email for test user A', initial: 'usera+test@example.com' },
    { type: 'text', name: 'userAPw', message: 'Password for test user A', initial: 'P@ssw0rd123' },
    { type: 'text', name: 'userBEmail', message: 'Email for test user B', initial: 'userb+test@example.com' },
    { type: 'text', name: 'userBPw', message: 'Password for test user B', initial: 'P@ssw0rd123' },
    { type: 'text', name: 'groupId', message: 'Group ID to use for tests (existing group)', initial: '' },
    { type: 'confirm', name: 'writeEnv', message: 'Write .env file with tokens?', initial: true }
  ]);

  const jwtA = await ensureUser(response.userAEmail, response.userAPw, 'UserA');
  const jwtB = await ensureUser(response.userBEmail, response.userBPw, 'UserB');

  console.log('\nResults:');
  console.log(' JWT_A:', jwtA ? 'OK (token obtained)' : 'FAILED');
  console.log(' JWT_B:', jwtB ? 'OK (token obtained)' : 'FAILED');

  if (response.writeEnv) {
    const envLines = [
      `SUPABASE_URL=${SUPABASE_URL}`,
      `SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY}`,
      `JWT_A=${jwtA ?? ''}`,
      `JWT_B=${jwtB ?? ''}`,
      `GROUP_ID=${response.groupId ?? ''}`,
    ];
    fs.writeFileSync('.env', envLines.join('\n'));
    console.log('\n.wrote .env file with obtained tokens (empty if failed)');
  }

  process.exit(0);
})();
