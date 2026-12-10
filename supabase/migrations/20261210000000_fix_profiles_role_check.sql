-- ========================================================================
-- MIGRATION: FIX profiles_role_check CONSTRAINT TO ALLOW CUSTOMER ROLES
-- Allows 'admin', 'kasir', 'dapur', 'user', 'customer', 'pelanggan'
-- ========================================================================

-- 1. Ensure ENUM user_role includes 'user' and 'customer' if ENUM type exists
DO $$ BEGIN
    ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'user';
EXCEPTION
    WHEN undefined_object THEN NULL;
    WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'customer';
EXCEPTION
    WHEN undefined_object THEN NULL;
    WHEN duplicate_object THEN NULL;
END $$;

-- 2. Replace legacy profiles_role_check CHECK constraint on public.profiles
ALTER TABLE public.profiles
    DROP CONSTRAINT IF EXISTS profiles_role_check;

ALTER TABLE public.profiles
    ADD CONSTRAINT profiles_role_check
    CHECK (role::text IN ('admin', 'kasir', 'dapur', 'user', 'customer', 'pelanggan'));
