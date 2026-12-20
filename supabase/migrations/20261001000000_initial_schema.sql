-- Initial base schema for BusyBridge ERP (Supabase PostgreSQL)
-- Run this first on a new Supabase project before subsequent migrations.

CREATE TABLE IF NOT EXISTS public.items (
  id text PRIMARY KEY,
  name text NOT NULL DEFAULT '',
  alias text NOT NULL DEFAULT '',
  "group" text NOT NULL DEFAULT '',
  stock numeric NOT NULL DEFAULT 0,
  length text NOT NULL DEFAULT '',
  "codeType" text NOT NULL DEFAULT 'AA',
  secret text NOT NULL DEFAULT '',
  unit text NOT NULL DEFAULT 'PCS',
  mrp text NOT NULL DEFAULT '',
  hsn_code text NOT NULL DEFAULT '',
  format text NOT NULL DEFAULT 'QR',
  updated_at timestamptz DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.inventory_logs (
  id text PRIMARY KEY,
  item_id text NOT NULL DEFAULT '',
  item_name text NOT NULL DEFAULT '',
  action text NOT NULL DEFAULT '',
  change numeric NOT NULL DEFAULT 0,
  balance numeric NOT NULL DEFAULT 0,
  timestamp timestamptz DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_items_name ON public.items (name);
CREATE INDEX IF NOT EXISTS idx_inventory_logs_item_id ON public.inventory_logs (item_id);
CREATE INDEX IF NOT EXISTS idx_inventory_logs_timestamp ON public.inventory_logs (timestamp DESC);
