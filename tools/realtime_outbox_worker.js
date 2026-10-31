#!/usr/bin/env node
/*
  realtime_outbox_worker.js

  Polls `realtime_outbox` for unsent events and broadcasts them using
  a Supabase client created with the `service_role` key.

  Usage:
    - Create a small server or run as a process managed by systemd, PM2, or similar.
    - Provide environment variables: SUPABASE_URL, SUPABASE_SERVICE_ROLE, POLL_INTERVAL_MS (optional)

  Security:
    - The `SUPABASE_SERVICE_ROLE` key must be stored only on the server.
    - This worker bypasses RLS to read the outbox table and broadcast events.
*/

import dotenv from 'dotenv';
import { createClient } from '@supabase/supabase-js';

dotenv.config();

const SUPABASE_URL = process.env.SUPABASE_URL;
const SUPABASE_SERVICE_ROLE = process.env.SUPABASE_SERVICE_ROLE;
const POLL_INTERVAL_MS = parseInt(process.env.POLL_INTERVAL_MS || '2000', 10);

if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE) {
  console.error('Missing SUPABASE_URL or SUPABASE_SERVICE_ROLE in env');
  process.exit(1);
}

const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE, {
  realtime: { params: { eventsPerSecond: 100 } },
});

async function fetchOutboxBatch(limit = 50) {
  const { data, error } = await supabase
    .from('realtime_outbox')
    .select('*')
    .eq('sent', false)
    .order('created_at', { ascending: true })
    .limit(limit);
  if (error) throw error;
  return data || [];
}

async function markSent(id) {
  const { error } = await supabase
    .from('realtime_outbox')
    .update({ sent: true, sent_at: new Date().toISOString() })
    .eq('id', id);
  if (error) throw error;
}

async function broadcastEvent(outboxRow) {
  const channelName = `outbox:${outboxRow.table_name}`; // e.g. outbox:messages
  const ch = supabase.channel(channelName);

  // event name: use event_type or custom name
  const eventName = `${outboxRow.event_type.toLowerCase()}`; // 'insert' | 'update' | 'delete'

  try {
    await ch.send({ type: 'broadcast', event: eventName, payload: outboxRow.payload });
    // Note: Some Supabase runtimes may require subscribe() first; since worker
    // is using service_role it can send directly in many cases. If you see
    // errors, call ch.subscribe() first and wait for SUBSCRIBED.
  } catch (err) {
    // Fallback: try subscribe then send
    try {
      await new Promise((resolve, reject) => {
        const t = setTimeout(() => reject(new Error('subscribe timeout')), 5000);
        ch.subscribe((status) => {
          if (status === 'SUBSCRIBED') {
            clearTimeout(t);
            resolve();
          }
        });
      });
      await ch.send({ type: 'broadcast', event: eventName, payload: outboxRow.payload });
    } catch (e) {
      throw e;
    }
  }
}

async function workLoop() {
  while (true) {
    try {
      const rows = await fetchOutboxBatch(50);
      if (rows.length === 0) {
        await new Promise((r) => setTimeout(r, POLL_INTERVAL_MS));
        continue;
      }

      for (const row of rows) {
        try {
          console.log('Broadcasting outbox id=', row.id, 'table=', row.table_name, 'event=', row.event_type);
          await broadcastEvent(row);
          await markSent(row.id);
          console.log('Marked sent id=', row.id);
        } catch (err) {
          console.error('Failed to broadcast outbox id=', row.id, err.message || err);
          // don't mark sent; will retry later
        }
      }
    } catch (err) {
      console.error('Worker loop error:', err.message || err);
      await new Promise((r) => setTimeout(r, POLL_INTERVAL_MS));
    }
  }
}

(async () => {
  console.log('Starting realtime outbox worker...');
  try {
    await workLoop();
  } catch (e) {
    console.error('Fatal worker error:', e.message || e);
    process.exit(1);
  }
})();
