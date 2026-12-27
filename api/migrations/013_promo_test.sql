-- First-ride promo for new passengers, and "test ride" marks (with a reason) kept out of the earnings.
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS discount integer NOT NULL DEFAULT 0;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS is_test boolean NOT NULL DEFAULT false;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS test_reason text;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS test_marked_by uuid;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS test_marked_at timestamptz;
