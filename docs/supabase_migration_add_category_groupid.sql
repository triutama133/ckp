-- Supabase migration: Add group_id to categories and gold_types tables
-- Run this in Supabase SQL editor
-- NOTE: group_id is TEXT to match the schema where groups.id is TEXT

-- ======================================
-- PART 1: Categories table
-- ======================================

-- Add group_id column to categories
ALTER TABLE public.categories ADD COLUMN IF NOT EXISTS group_id text;

-- Add index for faster queries
CREATE INDEX IF NOT EXISTS categories_group_id_idx ON public.categories(group_id);

-- Add foreign key constraint (skip if already exists)
DO $$ 
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'categories_group_id_fkey'
  ) THEN
    ALTER TABLE public.categories ADD CONSTRAINT categories_group_id_fkey 
      FOREIGN KEY (group_id) REFERENCES public.groups(id) ON DELETE CASCADE;
  END IF;
END $$;

-- ======================================
-- PART 2: Gold types table  
-- ======================================

-- Add scope and group_id columns to gold_types
ALTER TABLE public.gold_types ADD COLUMN IF NOT EXISTS scope text DEFAULT 'personal';
ALTER TABLE public.gold_types ADD COLUMN IF NOT EXISTS group_id text;

-- Add index for faster queries on gold_types
CREATE INDEX IF NOT EXISTS gold_types_group_id_idx ON public.gold_types(group_id);

-- Add foreign key constraint (skip if already exists)
DO $$ 
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'gold_types_group_id_fkey'
  ) THEN
    ALTER TABLE public.gold_types ADD CONSTRAINT gold_types_group_id_fkey 
      FOREIGN KEY (group_id) REFERENCES public.groups(id) ON DELETE CASCADE;
  END IF;
END $$;


