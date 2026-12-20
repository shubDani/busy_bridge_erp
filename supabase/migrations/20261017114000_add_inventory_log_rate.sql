ALTER TABLE public.inventory_logs
ADD COLUMN IF NOT EXISTS rate numeric NOT NULL DEFAULT 0;

NOTIFY pgrst, 'reload schema';
