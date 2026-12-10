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

-- 3. Atomic SECURITY DEFINER RPC so all roles (Pelanggan, Kasir, Admin)
--    receive strictly sequential daily numbers (#01, #02, ...) that
--    automatically reset to #01 when the WIB date changes.
CREATE OR REPLACE FUNCTION public.next_daily_queue_number()
RETURNS TABLE (queue_number INTEGER, date_code TEXT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_today DATE := (NOW() AT TIME ZONE 'Asia/Jakarta')::date;
    v_next INTEGER;
BEGIN
    INSERT INTO public.daily_queue_counters (queue_date, last_number, updated_at)
    VALUES (v_today, 1, NOW())
    ON CONFLICT (queue_date)
    DO UPDATE SET
        last_number = public.daily_queue_counters.last_number + 1,
        updated_at = NOW()
    RETURNING last_number INTO v_next;

    RETURN QUERY SELECT v_next, to_char(v_today, 'YYYYMMDD');
END;
$$;

GRANT EXECUTE ON FUNCTION public.next_daily_queue_number() TO anon, authenticated;
