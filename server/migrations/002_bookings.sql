CREATE EXTENSION IF NOT EXISTS btree_gist;

CREATE TABLE lots (
    id text PRIMARY KEY,
    name text NOT NULL,
    timezone text NOT NULL DEFAULT 'UTC' CHECK (timezone = 'UTC'),
    open_hour integer NOT NULL DEFAULT 0 CHECK (open_hour >= 0),
    close_hour integer NOT NULL DEFAULT 24 CHECK (close_hour <= 24),
    hourly_cents integer NOT NULL CHECK (hourly_cents BETWEEN 0 AND 10000000),
    currency text NOT NULL DEFAULT 'USD' CHECK (currency = 'USD'),
    rate_version integer NOT NULL DEFAULT 1 CHECK (rate_version > 0),
    paused boolean NOT NULL DEFAULT false,
    CHECK (open_hour < close_hour)
);

-- A manual rate edit must invalidate quotes even if the operator forgets the version.
CREATE FUNCTION advance_rate_version() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.hourly_cents <> OLD.hourly_cents THEN
        NEW.rate_version := OLD.rate_version + 1;
    END IF;
    RETURN NEW;
END
$$;
CREATE TRIGGER lot_rate_changed BEFORE UPDATE OF hourly_cents ON lots
    FOR EACH ROW EXECUTE FUNCTION advance_rate_version();

CREATE TABLE spaces (
    number integer PRIMARY KEY CHECK (number > 0),
    lot_id text NOT NULL REFERENCES lots(id),
    enabled boolean NOT NULL DEFAULT true
);

CREATE TABLE allocations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    kind text NOT NULL CHECK (kind IN ('reservation', 'closure')),
    space integer NOT NULL REFERENCES spaces(number),
    starts_at timestamptz NOT NULL,
    ends_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    cancelled_at timestamptz,
    reason text,
    driver_id uuid REFERENCES users(id),
    request_key uuid,
    rate_version integer,
    hourly_cents integer,
    currency text,
    total_cents integer,
    reference text GENERATED ALWAYS AS
        ('PS-' || upper(left(replace(id::text, '-', ''), 12))) STORED UNIQUE,
    UNIQUE (driver_id, request_key),
    CHECK (starts_at < ends_at),
    CHECK (
        (kind = 'closure' AND reason IS NOT NULL AND driver_id IS NULL AND request_key IS NULL)
        OR
        (kind = 'reservation' AND driver_id IS NOT NULL AND request_key IS NOT NULL
         AND rate_version IS NOT NULL AND hourly_cents IS NOT NULL AND hourly_cents >= 0
         AND currency IS NOT NULL AND total_cents IS NOT NULL
         AND extract(epoch FROM ends_at - starts_at) IN
             (3600, 7200, 10800, 14400, 18000, 21600, 25200, 28800)
         AND total_cents = hourly_cents * (extract(epoch FROM ends_at - starts_at) / 3600))
    ),
    -- Adjacent intervals may touch. Only cancellation releases an interval.
    CONSTRAINT no_space_overlap EXCLUDE USING gist (
        space WITH =, tstzrange(starts_at, ends_at, '[)') WITH &&
    ) WHERE (cancelled_at IS NULL)
);

CREATE INDEX driver_history ON allocations (driver_id, starts_at DESC);
INSERT INTO lots (id, name, hourly_cents) VALUES ('demo', 'Park Smart', 100);
INSERT INTO spaces (number, lot_id) SELECT generate_series(1, 20), 'demo';
