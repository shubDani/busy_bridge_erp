ALTER TABLE public.items
ADD COLUMN IF NOT EXISTS hsn_code text;

NOTIFY pgrst, 'reload schema';
