-- Outbox table + trigger to publish domain events for realtime delivery
-- Intended for production when WAL/replication is not available.
-- Worker (server-side) will read from `realtime_outbox` and broadcast events using
-- the Supabase Realtime service with a server-side `service_role` key.

-- Create outbox table
CREATE TABLE IF NOT EXISTS public.realtime_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_name text NOT NULL,
  event_type text NOT NULL, -- INSERT, UPDATE, DELETE
  record_id text, -- primary key or identifier of the affected row
  payload jsonb, -- minimal payload for consumers
  sent boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz
);

-- Helper function to push to outbox
CREATE OR REPLACE FUNCTION public.push_realtime_outbox(p_table text, p_event text, p_record_id text, p_payload jsonb)
RETURNS void AS $$
BEGIN
  INSERT INTO public.realtime_outbox(table_name, event_type, record_id, payload)
  VALUES (p_table, p_event, p_record_id, p_payload);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Trigger function for messages table: write minimal payload to outbox
CREATE OR REPLACE FUNCTION public.realtime_outbox_trigger()
RETURNS trigger AS $$
DECLARE
  payload jsonb;
  rid text;
BEGIN
  IF (TG_OP = 'DELETE') THEN
    payload := row_to_json(OLD)::jsonb;
    rid := COALESCE(OLD.id::text, NULL);
    PERFORM public.push_realtime_outbox(TG_TABLE_NAME, TG_OP, rid, payload);
    RETURN OLD;
  ELSE
    payload := row_to_json(NEW)::jsonb;
    rid := COALESCE(NEW.id::text, NULL);
    PERFORM public.push_realtime_outbox(TG_TABLE_NAME, TG_OP, rid, payload);
    RETURN NEW;
  END IF;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Attach trigger to messages table (adjust table name if different)
DROP TRIGGER IF EXISTS trig_realtime_outbox_messages ON public.messages;
CREATE TRIGGER trig_realtime_outbox_messages
AFTER INSERT OR UPDATE OR DELETE ON public.messages
FOR EACH ROW EXECUTE FUNCTION public.realtime_outbox_trigger();

-- Note: For other domain tables (accounts, transactions, etc.) consider attaching
-- the same trigger or a table-specific trigger that emits a smaller payload.
