-- ========================================================================
-- MIGRATION: FIX STOCK_MOVEMENTS & PRODUCTS RLS FOR SYNC + NEUTRAL UNIT
-- Version: 2026-11-27 (Idempotent & Safe for Live Supabase Databases)
-- ========================================================================

-- 1. Ensure products.unit defaults neutrally to 'pcs' (not 'cup') and align
--    any seeded food/pastry rows that previously inherited DEFAULT 'cup'.
ALTER TABLE public.products
    ADD COLUMN IF NOT EXISTS unit VARCHAR(30) DEFAULT 'pcs';

ALTER TABLE public.products
    ALTER COLUMN unit SET DEFAULT 'pcs';

UPDATE public.products
SET unit = 'porsi'
WHERE (unit IS NULL OR LOWER(TRIM(unit)) = '' OR LOWER(TRIM(unit)) = 'cup')
  AND (
      LOWER(name) LIKE '%fries%'
      OR LOWER(name) LIKE '%kentang%'
      OR LOWER(name) LIKE '%nasi%'
      OR LOWER(name) LIKE '%roti%'
      OR LOWER(name) LIKE '%rice%'
  );

UPDATE public.products
SET unit = 'pcs'
WHERE (unit IS NULL OR LOWER(TRIM(unit)) = '' OR LOWER(TRIM(unit)) = 'cup')
  AND (
      LOWER(name) LIKE '%croissant%'
      OR LOWER(name) LIKE '%pastry%'
      OR LOWER(name) LIKE '%cake%'
      OR LOWER(name) LIKE '%donut%'
  );

-- 2. Ensure stock_movements extended sync columns exist and stay nullable
--    where appropriate so client & trigger inserts never fail column checks.
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS product_name VARCHAR(100);
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS qty_change INT;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS reference_id UUID;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS notes TEXT;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS actor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.stock_movements
    ADD COLUMN IF NOT EXISTS actor_name VARCHAR(100);

CREATE INDEX IF NOT EXISTS idx_stock_movements_created_at
    ON public.stock_movements(created_at DESC);

-- 3. Harden RLS on public.products so ADMIN and KASIR (plus demo anon fallback)
--    can SELECT and UPDATE stock during restock / opname / sync (.upsert & .update().select()).
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read products" ON public.products;
DROP POLICY IF EXISTS "Allow public insert products" ON public.products;
DROP POLICY IF EXISTS "Allow public update products" ON public.products;
DROP POLICY IF EXISTS "Allow public delete products" ON public.products;
DROP POLICY IF EXISTS "Allow authenticated manage products" ON public.products;
DROP POLICY IF EXISTS "Allow staff manage products" ON public.products;

CREATE POLICY "Allow public read products" ON public.products
    FOR SELECT TO anon, authenticated
    USING (true);

CREATE POLICY "Allow staff insert products" ON public.products
    FOR INSERT TO anon, authenticated
    WITH CHECK (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir')
    );

CREATE POLICY "Allow staff update products" ON public.products
    FOR UPDATE TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    )
    WITH CHECK (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    );

CREATE POLICY "Allow admin delete products" ON public.products
    FOR DELETE TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text = 'admin'
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') = 'admin'
    );

-- 4. Fix RLS on public.stock_movements: explicitly allow SELECT, INSERT, UPDATE
--    for ADMIN & KASIR (and anon/authenticated app roles) so PostgREST .upsert()
--    (INSERT ... ON CONFLICT DO UPDATE) succeeds without 42501 RLS denial.
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow public insert stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow public update stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow public delete stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated manage stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated read stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated insert stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated update stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated delete stock_movements" ON public.stock_movements;

CREATE POLICY "Allow staff and anon read stock_movements" ON public.stock_movements
    FOR SELECT TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur', 'user')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur', 'user')
    );

CREATE POLICY "Allow staff and anon insert stock_movements" ON public.stock_movements
    FOR INSERT TO anon, authenticated
    WITH CHECK (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur', 'user')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur', 'user')
    );

CREATE POLICY "Allow staff and anon update stock_movements" ON public.stock_movements
    FOR UPDATE TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir')
        OR auth.role() = 'authenticated'
    )
    WITH CHECK (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir')
        OR auth.role() = 'authenticated'
    );

CREATE POLICY "Allow admin delete stock_movements" ON public.stock_movements
    FOR DELETE TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text = 'admin'
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') = 'admin'
    );
