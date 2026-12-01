-- BANK-M06: Soft-delete tombstones on categorization rules so incremental sync propagates deletions.
ALTER TABLE categorization.rule
    ADD COLUMN IF NOT EXISTS deleted_at timestamptz;

CREATE INDEX IF NOT EXISTS ix_rule_household_deleted
    ON categorization.rule (household_id, deleted_at, id)
    WHERE deleted_at IS NOT NULL;
