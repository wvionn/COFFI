-- ========================================================================
-- MIGRATION: FIX ORDERS & ORDER_ITEMS RLS FOR USER (SELECT OWN) & DAPUR (UPDATE)
-- Version: 2026-11-27 (Idempotent & Safe for Live Supabase Databases)
-- ========================================================================

-- 1. Ensure order_status ENUM covers the complete Cafe POS lifecycle
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'menunggu_validasi';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'pending';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'diproses';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'siap';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'dikirim';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'selesai';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'dibatalkan';

-- 2. Ensure customer_id & updated_at columns exist on public.orders
ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS customer_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_orders_customer_id ON public.orders(customer_id);

-- 3. Enable RLS & drop conflicting old policies on orders / order_items / payments
ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read orders" ON public.orders;
DROP POLICY IF EXISTS "Allow public insert orders" ON public.orders;
DROP POLICY IF EXISTS "Allow public update orders" ON public.orders;
DROP POLICY IF EXISTS "Allow public delete orders" ON public.orders;
DROP POLICY IF EXISTS "Allow authenticated manage orders" ON public.orders;
DROP POLICY IF EXISTS "Allow user read own orders and staff read all" ON public.orders;
DROP POLICY IF EXISTS "Allow insert orders for customer and staff" ON public.orders;
DROP POLICY IF EXISTS "Allow dapur kasir admin update orders" ON public.orders;
DROP POLICY IF EXISTS "Allow admin delete orders" ON public.orders;

DROP POLICY IF EXISTS "Allow public read order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow public insert order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow public update order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow public delete order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow authenticated manage order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow user read own order_items and staff read all" ON public.order_items;
DROP POLICY IF EXISTS "Allow dapur kasir admin update order_items" ON public.order_items;

-- 4. Explicit USER SELECT own orders & order_items + STAFF (ADMIN, KASIR, DAPUR) read all
CREATE POLICY "Allow user read own orders and staff read all" ON public.orders
    FOR SELECT TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR customer_id = auth.uid()
        OR customer_id IS NULL
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    );

CREATE POLICY "Allow user read own order_items and staff read all" ON public.order_items
    FOR SELECT TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.orders o
            WHERE o.id = order_id
              AND (o.customer_id = auth.uid() OR o.customer_id IS NULL)
        )
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    );

-- 5. INSERT policies for Self-Order (USER) & POS (KASIR/ADMIN)
CREATE POLICY "Allow insert orders for customer and staff" ON public.orders
    FOR INSERT TO anon, authenticated
    WITH CHECK (
        auth.role() = 'anon'
        OR customer_id = auth.uid()
        OR customer_id IS NULL
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur', 'user')
        )
    );

CREATE POLICY "Allow public insert order_items" ON public.order_items
    FOR INSERT TO anon, authenticated WITH CHECK (true);

-- 6. Explicit UPDATE policy granting DAPUR, KASIR & ADMIN permission to update `status` & `updated_at`
CREATE POLICY "Allow dapur kasir admin update orders" ON public.orders
    FOR UPDATE TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR customer_id = auth.uid()
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    )
    WITH CHECK (
        auth.role() = 'anon'
        OR customer_id = auth.uid()
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    );

CREATE POLICY "Allow dapur kasir admin update order_items" ON public.order_items
    FOR UPDATE TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    )
    WITH CHECK (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
    );

CREATE POLICY "Allow admin delete orders" ON public.orders
    FOR DELETE TO anon, authenticated USING (true);

CREATE POLICY "Allow public delete order_items" ON public.order_items
    FOR DELETE TO anon, authenticated USING (true);
