-- Track content updates on active alerts so incremental sync surfaces severity/message updates.
ALTER TABLE alerts.alert
    ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

UPDATE alerts.alert
SET updated_at = GREATEST(
    created_at,
    COALESCE(read_at, created_at),
    COALESCE(resolved_at, created_at)
);

CREATE INDEX IF NOT EXISTS ix_alert_household_updated
    ON alerts.alert (household_id, updated_at, id);
