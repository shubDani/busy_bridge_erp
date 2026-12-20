-- Per-user ownership column + Row Level Security (RLS) + Realtime setup
-- Ensures each user's Supabase Auth ID isolates and authorizes their own cloud data.

ALTER TABLE public.items ADD COLUMN IF NOT EXISTS owner_id uuid DEFAULT auth.uid();
ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS owner_id uuid DEFAULT auth.uid();

CREATE INDEX IF NOT EXISTS idx_items_owner ON public.items (owner_id);
CREATE INDEX IF NOT EXISTS idx_inventory_logs_owner ON public.inventory_logs (owner_id);

ALTER TABLE public.items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Owner access items" ON public.items;
CREATE POLICY "Owner access items" ON public.items
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() OR owner_id IS NULL)
  WITH CHECK (owner_id = auth.uid());

DROP POLICY IF EXISTS "Owner access logs" ON public.inventory_logs;
CREATE POLICY "Owner access logs" ON public.inventory_logs
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() OR owner_id IS NULL)
  WITH CHECK (owner_id = auth.uid());

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.items;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.inventory_logs;
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;
