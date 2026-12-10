-- ========================================================================
-- MIGRATION: DAILY AUTO-RESET QUEUE NUMBER (#01, #02, #03... PER DAY WIB)
-- Resets automatically to 1 every midnight Asia/Jakarta (WIB)
-- ========================================================================

-- 1. Ensure queue_number column exists on public.orders
ALTER TABLE public.orders
    ADD COLUMN IF NOT EXISTS queue_number INTEGER;

-- 2. Daily counter table keyed by WIB calendar date (YYYY-MM-DD)
CREATE TABLE IF NOT EXISTS public.daily_queue_counters (
    queue_date DATE PRIMARY KEY,
    last_number INTEGER NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 3. Atomic SECURITY DEFINER RPC with advisory lock & self-sync against
--    existing orders created today so all roles (Pelanggan, Kasir, Admin)
--    receive strictly sequential daily numbers (#01, #02, #03...) that
--    never collide and automatically reset to #01 at 00:00 WIB.
CREATE OR REPLACE FUNCTION public.next_daily_queue_number()
RETURNS TABLE (queue_number INTEGER, date_code TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
    v_start_wib TIMESTAMPTZ := (v_today::timestamp AT TIME ZONE 'Asia/Jakarta');
    v_date_code TEXT := to_char(v_today, 'YYYYMMDD');
    v_prefix TEXT := 'INV/' || v_date_code || '/';
    v_max_existing INTEGER := 0;
    v_next INTEGER;
BEGIN
    PERFORM pg_advisory_xact_lock(hashtext('cafeku_daily_queue_' || v_date_code));

    SELECT COALESCE(MAX(
        GREATEST(
            CASE
                WHEN COALESCE(o.queue_number, 0) < 5000 THEN COALESCE(o.queue_number, 0)
                ELSE 0
            END,
            CASE
                WHEN o.invoice_number LIKE v_prefix || '%'
                     AND substring(o.invoice_number FROM length(v_prefix) + 1) ~ '^[0-9]+$'
                     AND substring(o.invoice_number FROM length(v_prefix) + 1)::INTEGER < 5000
                THEN substring(o.invoice_number FROM length(v_prefix) + 1)::INTEGER
                ELSE 0
            END
        )
    ), 0)
    INTO v_max_existing
    FROM public.orders o
    WHERE o.created_at >= v_start_wib
       OR o.invoice_number LIKE v_prefix || '%';

    INSERT INTO public.daily_queue_counters (queue_date, last_number, updated_at)
    VALUES (v_today, v_max_existing + 1, NOW())
    ON CONFLICT (queue_date)
    DO UPDATE SET
        last_number = GREATEST(public.daily_queue_counters.last_number, v_max_existing) + 1,
        updated_at = NOW()
    RETURNING last_number INTO v_next;

    RETURN QUERY SELECT v_next, v_date_code;
END;
$$;

GRANT EXECUTE ON FUNCTION public.next_daily_queue_number() TO anon, authenticated;
