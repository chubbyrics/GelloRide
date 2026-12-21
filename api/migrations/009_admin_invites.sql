-- Admins invited by email choose their own password the first time they sign in.
ALTER TABLE users ADD COLUMN IF NOT EXISTS invited_at timestamptz;
