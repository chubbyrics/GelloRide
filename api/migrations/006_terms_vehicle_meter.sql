-- Terms acceptance, the rider's motorcycle colour, more rider documents,
-- and the running trip meter (kept by the server so it cannot be faked).
ALTER TABLE users ADD COLUMN terms_accepted_at timestamptz;
ALTER TABLE users ADD COLUMN terms_version text;

ALTER TABLE drivers ADD COLUMN color text;

ALTER TABLE user_photos DROP CONSTRAINT user_photos_kind_check;
ALTER TABLE user_photos ADD CONSTRAINT user_photos_kind_check
  CHECK (kind IN ('selfie', 'license', 'orcr', 'valid_id'));

ALTER TABLE bookings ADD COLUMN trip_km double precision NOT NULL DEFAULT 0;
ALTER TABLE bookings ADD COLUMN started_at timestamptz;
