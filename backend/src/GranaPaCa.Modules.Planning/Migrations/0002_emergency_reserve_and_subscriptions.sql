CREATE TABLE planning.emergency_reserve (
    household_id               uuid PRIMARY KEY,
    target_months              int NOT NULL DEFAULT 6 CHECK (target_months IN (3, 6, 12)),
    linked_goal_id             uuid REFERENCES planning.goal(id) ON DELETE SET NULL,
    include_savings_accounts   boolean NOT NULL DEFAULT true,
    monthly_contribution_cents bigint CHECK (monthly_contribution_cents IS NULL OR monthly_contribution_cents >= 0),
    updated_at                 timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE planning.subscription_preference (
    id                  uuid PRIMARY KEY,
    household_id        uuid NOT NULL,
    merchant_normalized text NOT NULL,
    status              text NOT NULL CHECK (status IN ('confirmed', 'ignored', 'canceled')),
    expected_day        int CHECK (expected_day IS NULL OR expected_day BETWEEN 1 AND 31),
    notes               text,
    updated_at          timestamptz NOT NULL DEFAULT now(),
    UNIQUE (household_id, merchant_normalized)
);

CREATE INDEX ix_planning_subscription_preference_household
    ON planning.subscription_preference (household_id, status);
