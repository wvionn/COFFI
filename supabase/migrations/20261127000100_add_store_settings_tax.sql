-- ========================================================================
-- MIGRATION: STORE SETTINGS (DYNAMIC TAX PB1/PPN & SINGLE OUTLET BEKASI)
-- Version: 2026-11-27 (Idempotent)
-- ========================================================================

-- 1. Create public.store_settings table
CREATE TABLE IF NOT EXISTS public.store_settings (
    id VARCHAR(50) PRIMARY KEY DEFAULT 'default',
    outlet_name VARCHAR(100) NOT NULL DEFAULT 'COFFI Bekasi',
    is_tax_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    tax_rate NUMERIC(5,2) NOT NULL DEFAULT 10.00,
    tax_label VARCHAR(50) NOT NULL DEFAULT 'PB1 Tax',
    updated_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- 2. Add optional snapshot tax metadata columns to orders
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS tax_rate NUMERIC(5,2);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS tax_label VARCHAR(50);

-- 3. Auto update updated_at trigger
DROP TRIGGER IF EXISTS set_store_settings_updated_at ON public.store_settings;
CREATE TRIGGER set_store_settings_updated_at
    BEFORE UPDATE ON public.store_settings
    FOR EACH ROW EXECUTE PROCEDURE public.set_updated_at();

-- 4. Seed default store settings row
INSERT INTO public.store_settings (id, outlet_name, is_tax_enabled, tax_rate, tax_label)
VALUES ('default', 'COFFI Bekasi', TRUE, 10.00, 'PB1 Tax')
ON CONFLICT (id) DO NOTHING;

-- 5. Enable RLS & policies
ALTER TABLE public.store_settings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read store_settings" ON public.store_settings;
DROP POLICY IF EXISTS "Allow authenticated manage store_settings" ON public.store_settings;

CREATE POLICY "Allow public read store_settings" ON public.store_settings
    FOR SELECT TO anon, authenticated USING (true);

CREATE POLICY "Allow authenticated manage store_settings" ON public.store_settings
    FOR ALL TO authenticated USING (true) WITH CHECK (true);

-- 6. Enable Realtime subscription for store_settings
DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.store_settings;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;

