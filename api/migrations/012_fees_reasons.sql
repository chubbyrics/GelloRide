-- Service fee is shown on the receipt; cancellations now carry a reason.
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS service_fee integer NOT NULL DEFAULT 0;
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS cancel_reason text;
ALTER TABLE driver_dropouts ADD COLUMN IF NOT EXISTS reason text;
