ALTER TABLE public.inventory_logs
ADD COLUMN IF NOT EXISTS unit text NOT NULL DEFAULT 'PCS',
ADD COLUMN IF NOT EXISTS party_name text NOT NULL DEFAULT '',
ADD COLUMN IF NOT EXISTS voucher_type text NOT NULL DEFAULT '',
ADD COLUMN IF NOT EXISTS voucher_no text NOT NULL DEFAULT '',
ADD COLUMN IF NOT EXISTS ref_challan_nos text NOT NULL DEFAULT '',
ADD COLUMN IF NOT EXISTS affects_stock boolean NOT NULL DEFAULT true;

NOTIFY pgrst, 'reload schema';
