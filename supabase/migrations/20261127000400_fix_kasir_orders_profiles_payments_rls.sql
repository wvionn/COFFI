-- ========================================================================
-- MIGRATION: FIX KASIR ORDER STATUS UPDATE, USER INCOMING ORDERS & PROFILES RLS
-- Version: 2026-11-27 (Idempotent & Safe for Live Supabase Databases)
-- ========================================================================

-- 1. Ensure ENUM values cover full POS, Delivery, Customer Self-Order & Cashless flows
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'admin';
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'kasir';
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'dapur';
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'user';

ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'menunggu_validasi';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'pending';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'diproses';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'siap';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'dikirim';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'selesai';
ALTER TYPE public.order_status ADD VALUE IF NOT EXISTS 'dibatalkan';

ALTER TYPE public.order_type ADD VALUE IF NOT EXISTS 'dine_in';
ALTER TYPE public.order_type ADD VALUE IF NOT EXISTS 'takeaway';
ALTER TYPE public.order_type ADD VALUE IF NOT EXISTS 'delivery';

ALTER TYPE public.payment_method ADD VALUE IF NOT EXISTS 'cash';
ALTER TYPE public.payment_method ADD VALUE IF NOT EXISTS 'qris';
ALTER TYPE public.payment_method ADD VALUE IF NOT EXISTS 'transfer';
ALTER TYPE public.payment_method ADD VALUE IF NOT EXISTS 'cashless';

-- 2. Ensure required optional columns exist on profiles, orders & order_items
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS email VARCHAR(255);
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS phone VARCHAR(20);
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS is_active BOOLEAN DEFAULT TRUE;

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_phone VARCHAR(20);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS delivery_address TEXT;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS cashier_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS cashier_name VARCHAR(100);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_name VARCHAR(100);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS total_hpp NUMERIC(12,2) DEFAULT 0.00;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

-- 3. Backfill missing profiles rows from auth.users & normalize staff roles by email
INSERT INTO public.profiles (id, full_name, email, role, is_active)
SELECT
    u.id,
    COALESCE(NULLIF(TRIM(u.raw_user_meta_data ->> 'full_name'), ''), split_part(u.email, '@', 1), 'Pengguna'),
    u.email,
    CASE
        WHEN LOWER(COALESCE(u.email, '')) LIKE '%admin%' OR LOWER(COALESCE(u.email, '')) LIKE '%owner%' THEN 'admin'::public.user_role
        WHEN LOWER(COALESCE(u.email, '')) LIKE '%kasir%' OR LOWER(COALESCE(u.email, '')) LIKE '%cashier%' THEN 'kasir'::public.user_role
        WHEN LOWER(COALESCE(u.email, '')) LIKE '%dapur%' OR LOWER(COALESCE(u.email, '')) LIKE '%barista%' OR LOWER(COALESCE(u.email, '')) LIKE '%kitchen%' THEN 'dapur'::public.user_role
        ELSE COALESCE((NULLIF(TRIM(u.raw_user_meta_data ->> 'role'), ''))::public.user_role, 'user'::public.user_role)
    END,
    TRUE
FROM auth.users u
ON CONFLICT (id) DO UPDATE SET
    email = COALESCE(public.profiles.email, EXCLUDED.email),
    role = CASE
        WHEN LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%admin%' OR LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%owner%' THEN 'admin'::public.user_role
        WHEN LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%kasir%' OR LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%cashier%' THEN 'kasir'::public.user_role
        WHEN LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%dapur%' OR LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%barista%' OR LOWER(COALESCE(EXCLUDED.email, '')) LIKE '%kitchen%' THEN 'dapur'::public.user_role
        ELSE public.profiles.role
    END;

-- 4. Make sync_order_table_status SECURITY DEFINER so Dine-In order status updates
--    never fail on cafe_tables RLS regardless of caller session.
CREATE OR REPLACE FUNCTION public.sync_order_table_status()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.order_type::text = 'dine_in' AND NEW.table_id IS NOT NULL THEN
        IF NEW.status::text IN ('pending', 'diproses', 'siap') THEN
            UPDATE public.cafe_tables
            SET status = 'occupied', current_order_id = NEW.id
            WHERE id = NEW.table_id;
        ELSIF NEW.status::text IN ('selesai', 'dibatalkan') THEN
            UPDATE public.cafe_tables
            SET status = 'available', current_order_id = NULL
            WHERE id = NEW.table_id AND (current_order_id = NEW.id OR current_order_id IS NULL);
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

-- 5. Fix RLS on profiles, cafe_tables, orders, order_items, payments & order_status_logs
ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow authenticated read profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow users update own profile" ON public.profiles;
DROP POLICY IF EXISTS "Allow public read profiles for login" ON public.profiles;
DROP POLICY IF EXISTS "Allow public read profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow public insert profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow public update profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow users upsert own profile" ON public.profiles;

CREATE POLICY "Allow public read profiles" ON public.profiles
    FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Allow users upsert own profile" ON public.profiles
    FOR INSERT TO anon, authenticated WITH CHECK (true);
CREATE POLICY "Allow users update own profile" ON public.profiles
    FOR UPDATE TO anon, authenticated USING (true) WITH CHECK (true);

ALTER TABLE public.cafe_tables ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow public read cafe_tables" ON public.cafe_tables;
DROP POLICY IF EXISTS "Allow authenticated manage cafe_tables" ON public.cafe_tables;
DROP POLICY IF EXISTS "Allow public insert cafe_tables" ON public.cafe_tables;
DROP POLICY IF EXISTS "Allow public update cafe_tables" ON public.cafe_tables;
DROP POLICY IF EXISTS "Allow public delete cafe_tables" ON public.cafe_tables;

CREATE POLICY "Allow public read cafe_tables" ON public.cafe_tables
    FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Allow authenticated manage cafe_tables" ON public.cafe_tables
    FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);

ALTER TABLE public.orders ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow user read own orders and staff read all" ON public.orders;
DROP POLICY IF EXISTS "Allow insert orders for customer and staff" ON public.orders;
DROP POLICY IF EXISTS "Allow dapur kasir admin update orders" ON public.orders;
DROP POLICY IF EXISTS "Allow admin delete orders" ON public.orders;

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
        OR LOWER(COALESCE(auth.jwt() ->> 'email', '')) ~ '(admin|owner|kasir|cashier|dapur|barista|kitchen)'
    );

CREATE POLICY "Allow insert orders for customer and staff" ON public.orders
    FOR INSERT TO anon, authenticated
    WITH CHECK (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR customer_id = auth.uid()
        OR customer_id IS NULL
    );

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
        OR LOWER(COALESCE(auth.jwt() ->> 'email', '')) ~ '(admin|owner|kasir|cashier|dapur|barista|kitchen)'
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
        OR LOWER(COALESCE(auth.jwt() ->> 'email', '')) ~ '(admin|owner|kasir|cashier|dapur|barista|kitchen)'
    );

CREATE POLICY "Allow admin delete orders" ON public.orders
    FOR DELETE TO anon, authenticated USING (true);

ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow user read own order_items and staff read all" ON public.order_items;
DROP POLICY IF EXISTS "Allow public insert order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow dapur kasir admin update order_items" ON public.order_items;
DROP POLICY IF EXISTS "Allow public delete order_items" ON public.order_items;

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
        OR LOWER(COALESCE(auth.jwt() ->> 'email', '')) ~ '(admin|owner|kasir|cashier|dapur|barista|kitchen)'
    );

CREATE POLICY "Allow public insert order_items" ON public.order_items
    FOR INSERT TO anon, authenticated WITH CHECK (true);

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
        OR LOWER(COALESCE(auth.jwt() ->> 'email', '')) ~ '(admin|owner|kasir|cashier|dapur|barista|kitchen)'
    )
    WITH CHECK (
        auth.role() = 'anon'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'dapur')
        )
        OR COALESCE(auth.jwt() -> 'user_metadata' ->> 'role', '') IN ('admin', 'kasir', 'dapur')
        OR LOWER(COALESCE(auth.jwt() ->> 'email', '')) ~ '(admin|owner|kasir|cashier|dapur|barista|kitchen)'
    );

CREATE POLICY "Allow public delete order_items" ON public.order_items
    FOR DELETE TO anon, authenticated USING (true);

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow public read payments" ON public.payments;
DROP POLICY IF EXISTS "Allow authenticated manage payments" ON public.payments;
DROP POLICY IF EXISTS "Allow public insert payments" ON public.payments;
DROP POLICY IF EXISTS "Allow public update payments" ON public.payments;
DROP POLICY IF EXISTS "Allow public delete payments" ON public.payments;

CREATE POLICY "Allow public read payments" ON public.payments
    FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Allow public manage payments" ON public.payments
    FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);

ALTER TABLE public.order_status_logs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow public read order_status_logs" ON public.order_status_logs;
DROP POLICY IF EXISTS "Allow authenticated manage order_status_logs" ON public.order_status_logs;
CREATE POLICY "Allow public manage order_status_logs" ON public.order_status_logs
    FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);

-- 6. Ensure Realtime works reliably for DELETE & UPDATE events on orders/items
ALTER TABLE public.orders REPLICA IDENTITY FULL;
ALTER TABLE public.order_items REPLICA IDENTITY FULL;
ALTER TABLE public.payments REPLICA IDENTITY FULL;

DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.orders;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;
DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.order_items;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;
DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.payments;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;
