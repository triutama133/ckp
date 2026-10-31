-- Supabase Migration: Add account_id to goals table
-- This allows goals to be linked to specific bank accounts
-- Date: 2025-02-13
-- Purpose: Support goal savings tied to specific accounts for balance synchronization

-- Add account_id column to goals table
ALTER TABLE public.goals ADD COLUMN IF NOT EXISTS account_id text;

-- Create index for account_id for better query performance
CREATE INDEX IF NOT EXISTS goals_account_id_idx ON public.goals(account_id);

-- Add foreign key constraint to accounts table
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'goals_account_id_fkey') THEN
    ALTER TABLE public.goals ADD CONSTRAINT goals_account_id_fkey 
      FOREIGN KEY (account_id) REFERENCES public.accounts(id) ON DELETE SET NULL;
  END IF;
END $$;
