-- GelloRide database. Plain PostgreSQL (no extensions needed).

CREATE TABLE users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email         text NOT NULL,
  password_hash text,
  google_sub    text UNIQUE,
  full_name     text NOT NULL,
  phone         text,
  role          text NOT NULL CHECK (role IN ('customer', 'driver', 'admin')),
  created_at    timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX users_email_key ON users (lower(email));

CREATE TABLE drivers (
  user_id     uuid PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
  status      text NOT NULL DEFAULT 'pending'
              CHECK (status IN ('pending', 'approved', 'suspended')),
  online      boolean NOT NULL DEFAULT false,
  vehicle     text,
  plate       text,
  lat         double precision,
  lng         double precision,
  location_at timestamptz,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE bookings (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id    uuid NOT NULL REFERENCES users (id),
  driver_id      uuid REFERENCES users (id),
  service        text NOT NULL CHECK (service IN ('sakay', 'pabili', 'padala')),
  pickup_label   text NOT NULL,
  pickup_lat     double precision NOT NULL,
  pickup_lng     double precision NOT NULL,
  drop_label     text NOT NULL,
  drop_lat       double precision NOT NULL,
  drop_lng       double precision NOT NULL,
  km             double precision NOT NULL CHECK (km >= 0),
  fare           integer NOT NULL CHECK (fare >= 0),
  note           text,
  payment_method text NOT NULL DEFAULT 'cash'
                 CHECK (payment_method IN ('cash', 'gcash', 'maya', 'card')),
  payment_status text NOT NULL DEFAULT 'unpaid'
                 CHECK (payment_status IN ('unpaid', 'paid', 'review', 'refunded')),
  status         text NOT NULL DEFAULT 'pending'
                 CHECK (status IN ('pending', 'accepted', 'arrived', 'ongoing',
                                   'completed', 'cancelled')),
  rating         smallint CHECK (rating BETWEEN 1 AND 5),
  rating_comment text,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX bookings_customer_idx ON bookings (customer_id, created_at DESC);
CREATE INDEX bookings_driver_idx ON bookings (driver_id, created_at DESC);
CREATE INDEX bookings_status_idx ON bookings (status);

CREATE TABLE payments (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id   uuid NOT NULL REFERENCES bookings (id),
  provider     text NOT NULL,
  provider_ref text,
  amount       integer NOT NULL,           -- whole pesos
  status       text NOT NULL,              -- created, paid, review
  created_at   timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX payments_ref_key ON payments (provider, provider_ref)
  WHERE provider_ref IS NOT NULL;

-- Driver positions while a trip is active, for the trip record and disputes.
CREATE TABLE trip_points (
  id         bigserial PRIMARY KEY,
  booking_id uuid NOT NULL REFERENCES bookings (id),
  lat        double precision NOT NULL,
  lng        double precision NOT NULL,
  at         timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX trip_points_booking_idx ON trip_points (booking_id, at);
