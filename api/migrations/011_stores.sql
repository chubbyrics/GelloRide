-- Pabili: how many shops the rider must buy from (service fee is per shop).
ALTER TABLE bookings ADD COLUMN IF NOT EXISTS stores integer NOT NULL DEFAULT 1;
