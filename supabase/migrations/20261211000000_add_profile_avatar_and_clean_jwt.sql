-- Add avatar_url column to public.profiles so profile photos are stored in the
-- database table instead of auth.users.raw_user_meta_data (JWT token).
ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS avatar_url TEXT;

-- Clean any oversized base64 avatar_url previously written into JWT user_metadata
-- so Authorization headers stay compact and REST calls never fail with Failed to fetch.
UPDATE auth.users
SET raw_user_meta_data = raw_user_meta_data - 'avatar_url'
WHERE raw_user_meta_data ? 'avatar_url'
  AND LENGTH(raw_user_meta_data ->> 'avatar_url') > 512;
