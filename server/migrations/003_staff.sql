CREATE TABLE lot_staff (
    lot_id text NOT NULL REFERENCES lots(id),
    user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    PRIMARY KEY (lot_id, user_id)
);
INSERT INTO lot_staff (lot_id, user_id) SELECT 'demo', id FROM users WHERE role = 'staff';

-- Record physical occupancy separately from the reserved interval. An early
-- departure or a no-show must not silently release a driver's remaining time.
ALTER TABLE allocations
    ADD COLUMN checked_in_at timestamptz,
    ADD COLUMN checked_out_at timestamptz,
    ADD COLUMN no_show_at timestamptz,
    ADD CONSTRAINT valid_visit CHECK (
        (checked_in_at IS NULL AND checked_out_at IS NULL AND no_show_at IS NULL)
        OR (kind = 'reservation' AND cancelled_at IS NULL AND
            ((no_show_at IS NOT NULL AND checked_in_at IS NULL AND checked_out_at IS NULL)
             OR (no_show_at IS NULL AND checked_in_at IS NOT NULL
                 AND (checked_out_at IS NULL OR checked_out_at >= checked_in_at))))
    );

-- Guard against admitting a second driver while a prior vehicle is overdue.
CREATE UNIQUE INDEX one_occupant_per_space ON allocations (space)
    WHERE checked_in_at IS NOT NULL AND checked_out_at IS NULL;

-- Keep the human-readable snapshots when an account or allocation is removed.
CREATE TABLE audit_events (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    lot_id text NOT NULL REFERENCES lots(id),
    actor_id uuid REFERENCES users(id) ON DELETE SET NULL,
    actor text NOT NULL,
    allocation_id uuid REFERENCES allocations(id) ON DELETE SET NULL,
    space integer,
    reference text,
    action text NOT NULL CHECK (action IN
        ('check_in', 'check_out', 'no_show', 'close', 'reopen', 'pause', 'resume')),
    at timestamptz NOT NULL DEFAULT clock_timestamp(),
    reason text,
    CHECK (action IN ('check_in', 'check_out', 'no_show')
           OR (reason IS NOT NULL AND length(trim(reason)) BETWEEN 1 AND 240))
);
CREATE INDEX recent_lot_events ON audit_events(lot_id, at DESC, id DESC);
