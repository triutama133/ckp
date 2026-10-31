/*
Realtime integration test script for Supabase + CKP

Usage:
  1) Install deps:
     npm init -y
     npm install @supabase/supabase-js dotenv

  2) Create a `.env` file with:
     SUPABASE_URL=https://your-project.supabase.co
     SUPABASE_ANON_KEY=public-anon-key
     JWT_A=<jwt-for-user-A>
     JWT_B=<jwt-for-user-B>
     GROUP_ID=<group-id-to-test>

  3) Run:
     node scripts/realtime_test.js

What it does:
 - Creates two Supabase clients (A and B) authenticated as two different users
 - Attempts a SELECT on `group_members` for GROUP_ID from each client (verifies RLS)
 - Subscribes client B to `messages` changes for GROUP_ID
 - Inserts a test message using client A and verifies client B receives realtime event
 - Cleans up the test message

Note: This script only demonstrates functional checks. Run from a safe test project.
*/

import dotenv from 'dotenv';
import { createClient } from '@supabase/supabase-js';

dotenv.config();

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_ANON_KEY = process.env.SUPABASE_ANON_KEY;
const JWT_A = process.env.JWT_A; // invited/accepted member
const JWT_B = process.env.JWT_B; // another member
const GROUP_ID = process.env.GROUP_ID; // group to test

if (!SUPABASE_URL || !SUPABASE_ANON_KEY || !JWT_A || !JWT_B || !GROUP_ID) {
  console.error('Missing required env vars. See top of file for required variables.');
  process.exit(1);
}

function clientWithToken(token) {
  return createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: {
      headers: { Authorization: `Bearer ${token}` },
    },
  });
}

const clientA = clientWithToken(JWT_A);
const clientB = clientWithToken(JWT_B);

async function testSelectMembership(client, label) {
  try {
    console.log(`[${label}] Checking membership rows for group ${GROUP_ID}...`);
    const { data, error } = await client
      .from('group_members')
      .select('id, user_id, status')
      .eq('group_id', GROUP_ID);

    if (error) {
      console.log(`[${label}] SELECT error:`, error.message || error);
      return { ok: false, error };
    }
    console.log(`[${label}] SELECT returned ${Array.isArray(data) ? data.length : 0} rows`);
    return { ok: true, data };
  } catch (e) {
    console.log(`[${label}] SELECT exception:`, e);
    return { ok: false, error: e };
  }
}

async function testRealtimeMessageFlow() {
  console.log('\n-- Start realtime flow test --');

  // Subscribe client B to messages for GROUP_ID
  const channel = clientB.channel(`messages:${GROUP_ID}`);

  let received = false;
  let subscription; 
  try {
    subscription = channel.on('postgres_changes', { event: '*', schema: 'public', table: 'messages', filter: `group_id=eq.${GROUP_ID}` }, (payload) => {
      console.log('[B] Realtime event received:', JSON.stringify(payload, null, 2));
      if (payload.eventType === 'INSERT') {
        received = true;
      }
    });

    // Wait until channel status becomes SUBSCRIBED (or timeout)
    const subscribedPromise = new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('subscribe timeout')), 10000);
      channel.subscribe((status) => {
        console.log('[B] Channel status:', status);
        if (status === 'SUBSCRIBED') {
          clearTimeout(timeout);
          resolve();
        }
      });
    });

    try {
      await subscribedPromise;
    } catch (e) {
      console.log('[B] Subscribe promise error:', e.message || e);
      // proceed anyway but note subscription may not be ready
    }

    // Insert a test message as client A
    const testText = `realtime-test-${Date.now()}`;
    console.log('[A] Inserting test message via client A:', testText);
    const { data: insertData, error: insertErr } = await clientA.from('messages').insert([{ id: `tmsg_${Date.now()}`, group_id: GROUP_ID, user_id: null, text: testText, is_system: false }]).select().single();
    if (insertErr) {
      console.log('[A] Insert error:', insertErr.message || insertErr);
    } else {
      console.log('[A] Insert succeeded, id=', insertData.id);
    }

    // Wait up to 10s for event
    const start = Date.now();
    while (!received && Date.now() - start < 10000) {
      await new Promise((r) => setTimeout(r, 200));
    }

    if (received) {
      console.log('[Test] Realtime event delivered to client B — OK');
    } else {
      console.log('[Test] Realtime event NOT received by client B — check Realtime settings / RLS');
    }

    // Cleanup: remove test message (if inserted)
    if (insertData && insertData.id) {
      await clientA.from('messages').delete().eq('id', insertData.id);
      console.log('[A] Cleaned up test message');
    }
  } finally {
    try {
      await channel.unsubscribe();
    } catch (_) {}
  }
}

(async () => {
  console.log('Supabase Realtime test starting...');

  const resA = await testSelectMembership(clientA, 'ClientA');
  const resB = await testSelectMembership(clientB, 'ClientB');

  console.log('\nResults:');
  console.log(' ClientA ok:', resA.ok);
  console.log(' ClientB ok:', resB.ok);

  // If both can SELECT, continue to realtime message flow test
  await testRealtimeMessageFlow();

  console.log('\nTest complete');
  process.exit(0);
})();
