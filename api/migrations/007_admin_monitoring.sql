-- Admin tools: block accounts, remember who cancelled, count riders giving up jobs.
ALTER TABLE users ADD COLUMN IF NOT EXISTS blocked boolean NOT NULL DEFAULT false;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS cancelled_by text;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS cancelled_after_accept boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS driver_dropouts (
  id         bigserial PRIMARY KEY,
  driver_id  uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  booking_id uuid NOT NULL,
  at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS driver_dropouts_idx ON driver_dropouts (driver_id, at DESC);
ALTER TABLE driver_dropouts ENABLE ROW LEVEL SECURITY;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
    REVOKE ALL ON ALL TABLES IN SCHEMA public FROM anon;
    REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM anon;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
    REVOKE ALL ON ALL TABLES IN SCHEMA public FROM authenticated;
    REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM authenticated;
  END IF;
END $$;
