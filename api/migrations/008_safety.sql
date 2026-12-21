-- Safety: SOS, trip sharing, issue reports, account deletion, admin levels and MFA, action log, error log.
ALTER TABLE users ADD COLUMN IF NOT EXISTS deleted_at timestamptz;
ALTER TABLE users ADD COLUMN IF NOT EXISTS admin_level text NOT NULL DEFAULT 'super';
ALTER TABLE users ADD COLUMN IF NOT EXISTS totp_secret text;
ALTER TABLE users ADD COLUMN IF NOT EXISTS totp_enabled boolean NOT NULL DEFAULT false;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS idem_key text;
CREATE UNIQUE INDEX IF NOT EXISTS bookings_idem_key ON bookings (customer_id, idem_key) WHERE idem_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS trip_shares (
  token      text PRIMARY KEY,
  booking_id uuid NOT NULL REFERENCES bookings (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);
CREATE TABLE IF NOT EXISTS issue_reports (
  id         bigserial PRIMARY KEY,
  booking_id uuid REFERENCES bookings (id) ON DELETE SET NULL,
  user_id    uuid REFERENCES users (id) ON DELETE SET NULL,
  kind       text NOT NULL,
  message    text,
  status     text NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS sos_events (
  id         bigserial PRIMARY KEY,
  user_id    uuid REFERENCES users (id) ON DELETE SET NULL,
  booking_id uuid REFERENCES bookings (id) ON DELETE SET NULL,
  lat        double precision,
  lng        double precision,
  handled    boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS deletion_requests (
  id         bigserial PRIMARY KEY,
  email      text NOT NULL,
  done       boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS admin_logs (
  id       bigserial PRIMARY KEY,
  admin_id uuid REFERENCES users (id) ON DELETE SET NULL,
  action   text NOT NULL,
  at       timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS client_errors (
  id       bigserial PRIMARY KEY,
  user_id  uuid,
  platform text,
  version  text,
  message  text,
  stack    text,
  at       timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE trip_shares ENABLE ROW LEVEL SECURITY;
ALTER TABLE issue_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE sos_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE deletion_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE admin_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE client_errors ENABLE ROW LEVEL SECURITY;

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
