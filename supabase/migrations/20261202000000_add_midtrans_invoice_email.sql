-- ========================================================================
-- MIGRATION: MIDTRANS CORE API (QRIS / VA) & INVOICE EMAIL SUPPORT
-- Version: 2026-12-02 (Idempotent & Safe for Live Supabase Databases)
-- ========================================================================

-- 1. Store recipient email on orders (supports logged-in & guest checkout invoices)
ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS customer_email VARCHAR(255);

-- 2. Store Midtrans Core API charge metadata & email dispatch timestamp on payments
ALTER TABLE public.payments
    ADD COLUMN IF NOT EXISTS midtrans_transaction_id VARCHAR(120),
    ADD COLUMN IF NOT EXISTS midtrans_order_id VARCHAR(120),
    ADD COLUMN IF NOT EXISTS qr_string TEXT,
    ADD COLUMN IF NOT EXISTS qr_url TEXT,
    ADD COLUMN IF NOT EXISTS va_number VARCHAR(64),
    ADD COLUMN IF NOT EXISTS bank_name VARCHAR(40),
    ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS invoice_emailed_at TIMESTAMPTZ;

CREATE INDEX IF NOT EXISTS idx_payments_midtrans_order_id
    ON public.payments(midtrans_order_id);

-- 3. Ensure `failed` exists in payment_status enum if enum type is used
DO $$ BEGIN
    ALTER TYPE public.payment_status ADD VALUE IF NOT EXISTS 'failed';
EXCEPTION
    WHEN undefined_object THEN NULL;
    WHEN duplicate_object THEN NULL;
END $$;

-- 4. Ensure Realtime publishes payments updates so Flutter QRIS sheet reacts instantly
DO $$ BEGIN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.payments;
EXCEPTION
    WHEN duplicate_object THEN NULL;
    WHEN undefined_object THEN NULL;
END $$;
