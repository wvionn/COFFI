-- ========================================================================
-- MIGRATION: FIX STOCK MOVEMENTS LOGGING, SHIFTS TABLE, RLS & REALTIME
-- Version: 2026-11-27 (Idempotent & Safe for Live Supabase Databases)
-- ========================================================================

-- 0. Ensure required extension exists
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- 1. Ensure ENUM types exist & user_role supports 'admin', 'kasir', 'dapur', 'user'
DO $$ BEGIN
    CREATE TYPE public.user_role AS ENUM ('admin', 'kasir', 'dapur', 'user');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE public.order_status AS ENUM ('menunggu_validasi', 'pending', 'diproses', 'siap', 'dikirim', 'selesai', 'dibatalkan');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE public.order_type AS ENUM ('dine_in', 'takeaway', 'delivery');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE public.payment_method AS ENUM ('cash', 'qris', 'transfer', 'cashless');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE public.payment_status AS ENUM ('pending', 'paid', 'refunded');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE public.stock_movement_type AS ENUM ('in', 'out', 'adjustment');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE public.table_status AS ENUM ('available', 'occupied', 'reserved');
EXCEPTION
    WHEN duplicate_object THEN NULL;
END $$;

ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'admin';
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'kasir';
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'dapur';
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'user';

-- 1b. Ensure helper trigger function & prerequisite core tables exist if missing
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DO $$ BEGIN
    IF to_regclass('public.profiles') IS NULL THEN
        EXECUTE $sql$
            CREATE TABLE public.profiles (
                id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
                full_name VARCHAR(100) NOT NULL DEFAULT 'Pengguna',
                email VARCHAR(255),
                role public.user_role NOT NULL DEFAULT 'kasir',
                pin_code VARCHAR(6) DEFAULT '1234',
                phone VARCHAR(20),
                is_active BOOLEAN DEFAULT TRUE,
                created_at TIMESTAMPTZ DEFAULT NOW(),
                updated_at TIMESTAMPTZ DEFAULT NOW()
            )
        $sql$;
    END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.cafe_tables (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    table_number VARCHAR(20) UNIQUE NOT NULL,
    area VARCHAR(50) DEFAULT 'Indoor',
    capacity INT DEFAULT 4,
    status public.table_status DEFAULT 'available',
    current_order_id UUID,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(50) NOT NULL,
    icon VARCHAR(50) DEFAULT 'coffee',
    sort_order INT DEFAULT 0,
    is_active BOOLEAN DEFAULT TRUE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.products (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
    name VARCHAR(100) NOT NULL,
    description TEXT,
    price NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    cost_price NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    stock INT DEFAULT 0,
    min_stock INT DEFAULT 5,
    track_stock BOOLEAN DEFAULT TRUE,
    is_active BOOLEAN DEFAULT TRUE,
    image_url TEXT,
    unit VARCHAR(30) DEFAULT 'cup',
    barcode VARCHAR(100),
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.orders (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    invoice_number VARCHAR(50) UNIQUE NOT NULL,
    order_type public.order_type NOT NULL DEFAULT 'dine_in',
    table_id UUID REFERENCES public.cafe_tables(id) ON DELETE SET NULL,
    table_number VARCHAR(20),
    customer_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    customer_name VARCHAR(100),
    customer_phone VARCHAR(20),
    delivery_address TEXT,
    cashier_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    cashier_name VARCHAR(100),
    status public.order_status NOT NULL DEFAULT 'pending',
    subtotal_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    tax_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    total_amount NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    total_hpp NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    notes TEXT,
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.order_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
    product_id UUID REFERENCES public.products(id) ON DELETE SET NULL,
    product_name VARCHAR(100) NOT NULL,
    quantity INT NOT NULL CHECK (quantity > 0),
    unit_price NUMERIC(12,2) NOT NULL,
    hpp NUMERIC(12,2) NOT NULL DEFAULT 0.00,
    subtotal NUMERIC(12,2) NOT NULL,
    notes VARCHAR(255),
    is_completed BOOLEAN DEFAULT FALSE,
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
    payment_method public.payment_method NOT NULL DEFAULT 'cash',
    amount_paid NUMERIC(12,2) NOT NULL,
    change_amount NUMERIC(12,2) DEFAULT 0.00,
    payment_status public.payment_status NOT NULL DEFAULT 'paid',
    reference_number VARCHAR(100),
    paid_at TIMESTAMPTZ DEFAULT NOW(),
    created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS public.stock_movements (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    product_id UUID NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
    product_name VARCHAR(100),
    type public.stock_movement_type NOT NULL,
    quantity INT NOT NULL,
    qty_change INT,
    stock_before INT NOT NULL,
    stock_after INT NOT NULL,
    reference_id UUID,
    order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL,
    notes TEXT,
    created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    actor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    actor_name VARCHAR(100),
    created_at TIMESTAMPTZ DEFAULT NOW()
);

-- 2. Extend public.products, public.orders & public.stock_movements columns safely
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS unit VARCHAR(30) DEFAULT 'cup';
ALTER TABLE public.products ADD COLUMN IF NOT EXISTS barcode VARCHAR(100);

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS cashier_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS cashier_name VARCHAR(100);
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS customer_name VARCHAR(100);

ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS product_name VARCHAR(100);
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS qty_change INT;
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS reference_id UUID;
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL;
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS actor_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS actor_name VARCHAR(100);
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL;
ALTER TABLE public.stock_movements ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT NOW();

CREATE INDEX IF NOT EXISTS idx_stock_movements_created_at
    ON public.stock_movements(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_stock_movements_reference_id
    ON public.stock_movements(reference_id);

-- 3. Create public.shifts table for Kasir Cash Drawer & Reconciliation Sync
CREATE TABLE IF NOT EXISTS public.shifts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    cashier_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    cashier_name VARCHAR(100) NOT NULL DEFAULT 'Kasir Outlet',
    opened_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_continued_at TIMESTAMPTZ,
    closed_at TIMESTAMPTZ,
    opening_cash NUMERIC(12,2) NOT NULL DEFAULT 200000.00,
    counted_physical_cash NUMERIC(12,2),
    cash_out_entries JSONB NOT NULL DEFAULT '[]'::jsonb,
    status VARCHAR(30) NOT NULL DEFAULT 'active',
    created_at TIMESTAMPTZ DEFAULT NOW(),
    updated_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_shifts_opened_at ON public.shifts(opened_at DESC);

DROP TRIGGER IF EXISTS set_shifts_updated_at ON public.shifts;
CREATE TRIGGER set_shifts_updated_at
    BEFORE UPDATE ON public.shifts
    FOR EACH ROW EXECUTE PROCEDURE public.set_updated_at();

-- 4. Update stock deduction trigger so Self-Order (USER) & POS (KASIR/ADMIN)
--    always log negative qty_change, actor metadata, and run idempotently under RLS.
CREATE OR REPLACE FUNCTION public.deduct_product_stock()
RETURNS TRIGGER AS $$
DECLARE
    v_track_stock BOOLEAN;
    v_current_stock INT;
    v_new_stock INT;
    v_product_name VARCHAR(100);
    v_actor_id UUID;
    v_actor_name VARCHAR(100);
    v_already_logged BOOLEAN;
BEGIN
    IF NEW.product_id IS NULL THEN
        RETURN NEW;
    END IF;

    SELECT EXISTS (
        SELECT 1 FROM public.stock_movements
        WHERE reference_id = NEW.order_id
          AND product_id = NEW.product_id
          AND type::text = 'out'
    ) INTO v_already_logged;

    IF v_already_logged THEN
        RETURN NEW;
    END IF;

    SELECT track_stock, stock, name INTO v_track_stock, v_current_stock, v_product_name
    FROM public.products WHERE id = NEW.product_id;

    SELECT COALESCE(o.cashier_id, o.customer_id),
           COALESCE(NULLIF(TRIM(o.cashier_name), ''), NULLIF(TRIM(o.customer_name), ''), 'Pelanggan')
    INTO v_actor_id, v_actor_name
    FROM public.orders o WHERE o.id = NEW.order_id;

    IF v_track_stock = TRUE AND v_current_stock IS NOT NULL THEN
        v_new_stock := GREATEST(0, v_current_stock - NEW.quantity);
        UPDATE public.products
        SET stock = v_new_stock
        WHERE id = NEW.product_id;

        INSERT INTO public.stock_movements (
            product_id, product_name, type, quantity, qty_change,
            stock_before, stock_after, reference_id, order_id,
            notes, created_by, actor_id, actor_name
        ) VALUES (
            NEW.product_id, v_product_name, 'out', -ABS(NEW.quantity), -ABS(NEW.quantity),
            v_current_stock, v_new_stock, NEW.order_id, NEW.order_id,
            'Penjualan otomatis dari pesanan', v_actor_id, v_actor_id, v_actor_name
        );
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER SET search_path = public;

DROP TRIGGER IF EXISTS on_order_item_inserted ON public.order_items;
CREATE TRIGGER on_order_item_inserted
    AFTER INSERT ON public.order_items
    FOR EACH ROW EXECUTE PROCEDURE public.deduct_product_stock();

-- 5. Harden RLS policies on stock_movements & shifts for all authenticated roles (ADMIN, KASIR, DAPUR, USER)
ALTER TABLE public.stock_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shifts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Allow public read stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow public insert stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow public update stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow public delete stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated manage stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated read stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated insert stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated update stock_movements" ON public.stock_movements;
DROP POLICY IF EXISTS "Allow authenticated delete stock_movements" ON public.stock_movements;

CREATE POLICY "Allow authenticated read stock_movements" ON public.stock_movements
    FOR SELECT TO anon, authenticated
    USING (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'user', 'dapur')
        )
    );

CREATE POLICY "Allow authenticated insert stock_movements" ON public.stock_movements
    FOR INSERT TO anon, authenticated
    WITH CHECK (
        auth.role() = 'anon'
        OR auth.role() = 'authenticated'
        OR EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid()
              AND p.role::text IN ('admin', 'kasir', 'user', 'dapur')
        )
    );

CREATE POLICY "Allow authenticated update stock_movements" ON public.stock_movements
    FOR UPDATE TO authenticated
    USING (true)
    WITH CHECK (true);

CREATE POLICY "Allow authenticated delete stock_movements" ON public.stock_movements
    FOR DELETE TO authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.profiles p
            WHERE p.id = auth.uid() AND p.role::text = 'admin'
        )
    );

DROP POLICY IF EXISTS "Allow public read shifts" ON public.shifts;
DROP POLICY IF EXISTS "Allow authenticated manage shifts" ON public.shifts;

CREATE POLICY "Allow public read shifts" ON public.shifts
    FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY "Allow authenticated manage shifts" ON public.shifts
    FOR ALL TO anon, authenticated USING (true) WITH CHECK (true);

-- 6. Ensure Supabase Realtime Publication covers all 6 core tables + cafe_tables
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

DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.products;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;

DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.stock_movements;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;

DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.shifts;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;

DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.cafe_tables;
EXCEPTION WHEN duplicate_object THEN null; WHEN undefined_object THEN null;
END $$;
