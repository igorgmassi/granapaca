CREATE TABLE banking.irpf_deduction (
    transaction_id     uuid PRIMARY KEY REFERENCES banking.transaction(id) ON DELETE CASCADE,
    household_id       uuid NOT NULL,
    is_deductible      boolean NOT NULL,
    deduction_category text NOT NULL CHECK (deduction_category IN ('health', 'education')),
    beneficiary_kind   text NOT NULL DEFAULT 'titular' CHECK (beneficiary_kind IN ('titular', 'dependent')),
    has_receipt        boolean NOT NULL DEFAULT false,
    notes              text,
    updated_at         timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX ix_banking_irpf_deduction_household
    ON banking.irpf_deduction (household_id);
