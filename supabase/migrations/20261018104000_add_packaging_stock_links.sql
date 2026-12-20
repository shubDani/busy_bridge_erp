ALTER TABLE public.items
ADD COLUMN IF NOT EXISTS packaging_parent_id text,
ADD COLUMN IF NOT EXISTS packaging_factor numeric DEFAULT 0;

NOTIFY pgrst, 'reload schema';

