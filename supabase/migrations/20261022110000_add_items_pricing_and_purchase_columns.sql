-- Add purchase price, sale price, and vendor memory columns to public.items
ALTER TABLE public.items
ADD COLUMN IF NOT EXISTS purchase_price numeric DEFAULT 0,
ADD COLUMN IF NOT EXISTS sale_price numeric DEFAULT 0,
ADD COLUMN IF NOT EXISTS last_supplier text DEFAULT '',
ADD COLUMN IF NOT EXISTS last_purchase_rate numeric DEFAULT 0,
ADD COLUMN IF NOT EXISTS last_purchase_date text DEFAULT '',
ADD COLUMN IF NOT EXISTS last_purchase_invoice text DEFAULT '';

NOTIFY pgrst, 'reload schema';

