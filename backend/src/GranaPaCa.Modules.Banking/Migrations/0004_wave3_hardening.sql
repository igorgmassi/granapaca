-- Wave 3 security and contract hardening for banking schema.

-- 1. BANK-M07: Enforce strict append-only even during purge (DELETE only, never UPDATE or TRUNCATE).
CREATE OR REPLACE FUNCTION banking.enforce_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'DELETE' AND current_setting('granapaca.purge', true) = 'on' THEN
        RETURN OLD;
    END IF;
    RAISE EXCEPTION 'Table %.% is append-only (ADR-012)', TG_TABLE_SCHEMA, TG_TABLE_NAME;
END;
$$;

DROP TRIGGER IF EXISTS trg_transaction_version_no_truncate ON banking.transaction_version;
CREATE TRIGGER trg_transaction_version_no_truncate
    BEFORE TRUNCATE ON banking.transaction_version
    FOR EACH STATEMENT EXECUTE FUNCTION banking.enforce_append_only();

DROP TRIGGER IF EXISTS trg_adjustment_no_truncate ON banking.adjustment;
CREATE TRIGGER trg_adjustment_no_truncate
    BEFORE TRUNCATE ON banking.adjustment
    FOR EACH STATEMENT EXECUTE FUNCTION banking.enforce_append_only();

-- Allow purge DELETE on banking.adjustment without issuing UPDATE on undoes_id.
DO $$
DECLARE
    fk_name text;
BEGIN
    SELECT con.conname
    INTO fk_name
    FROM pg_constraint con
    JOIN pg_class rel ON rel.oid = con.conrelid
    JOIN pg_namespace nsp ON nsp.oid = rel.relnamespace
    JOIN pg_attribute att ON att.attrelid = rel.oid AND att.attnum = ANY(con.conkey)
    WHERE nsp.nspname = 'banking'
      AND rel.relname = 'adjustment'
      AND con.contype = 'f'
      AND att.attname = 'undoes_id'
    LIMIT 1;

    IF fk_name IS NOT NULL THEN
        EXECUTE format('ALTER TABLE banking.adjustment DROP CONSTRAINT %I', fk_name);
    END IF;
END $$;

ALTER TABLE banking.adjustment
    ADD CONSTRAINT adjustment_undoes_id_fkey
    FOREIGN KEY (undoes_id) REFERENCES banking.adjustment(id)
    DEFERRABLE INITIALLY DEFERRED;

-- 2. BANK-M09: Prevent concurrent duplicate undos of the same adjustment.
CREATE UNIQUE INDEX IF NOT EXISTS ux_banking_adjustment_undoes_id
    ON banking.adjustment (undoes_id)
    WHERE undoes_id IS NOT NULL;

-- 3. BANK-M06 / UX-H02: Track transaction metadata mutations (tags, splits) for incremental sync.
ALTER TABLE banking.transaction
    ADD COLUMN IF NOT EXISTS updated_at timestamptz NOT NULL DEFAULT now();

UPDATE banking.transaction t
SET updated_at = GREATEST(
    t.created_at,
    t.updated_at,
    COALESCE((SELECT MAX(v.ingested_at) FROM banking.transaction_version v WHERE v.transaction_id = t.id), t.created_at),
    COALESCE((SELECT MAX(a.created_at) FROM banking.adjustment a WHERE a.transaction_id = t.id), t.created_at),
    COALESCE((SELECT MAX(tt.tagged_at) FROM banking.transaction_tag tt WHERE tt.transaction_id = t.id), t.created_at),
    COALESCE((SELECT MAX(s.created_at) FROM banking.transaction_split s WHERE s.transaction_id = t.id), t.created_at)
);

CREATE INDEX IF NOT EXISTS ix_transaction_household_updated
    ON banking.transaction (household_id, updated_at, id);

-- Enforce global uniqueness of Pluggy external_item_id across households atomically (BANK-M10).
CREATE UNIQUE INDEX IF NOT EXISTS ux_banking_connection_pluggy_item
    ON banking.connection (external_item_id)
    WHERE provider = 'pluggy';

-- 4. UX-M01: Allow explicit manual clearing of category and essentiality via new_value = NULL
-- while preserving undo semantics (undoes_id IS NOT NULL falls back to classified value if new_value IS NULL).
CREATE OR REPLACE VIEW banking.transaction_effective AS
WITH latest_version AS (
    SELECT DISTINCT ON (v.transaction_id)
        v.id AS version_id,
        v.transaction_id,
        v.version_number,
        v.content_hash,
        v.occurred_on,
        v.purchase_on,
        v.description AS original_description,
        v.merchant_cnpj,
        v.amount_cents,
        v.currency,
        v.status,
        v.bill_id,
        v.installment_number,
        v.installment_total,
        v.is_removed,
        v.ingested_at,
        v.payment_method AS original_payment_method,
        v.is_atypical
    FROM banking.transaction_version v
    ORDER BY v.transaction_id, v.version_number DESC
)
SELECT
    t.id,
    t.household_id,
    t.account_id,
    a.connection_id,
    a.name AS account_name,
    a.kind AS account_kind,
    a.last_four_digits,
    c.institution_name,
    c.brand_color,
    lv.version_id,
    lv.version_number,
    lv.occurred_on,
    lv.purchase_on,
    lv.original_description,
    lv.merchant_cnpj,
    lv.amount_cents,
    lv.currency,
    lv.status,
    lv.bill_id,
    lv.installment_number,
    lv.installment_total,
    lv.ingested_at,
    COALESCE(adj_desc.new_value, lv.original_description) AS effective_description,
    COALESCE(adj_kind.new_value, cl.tx_kind, CASE WHEN lv.amount_cents < 0 THEN 'expense' ELSE 'income' END) AS effective_kind,
    CASE
        WHEN adj_cat.id IS NOT NULL AND adj_cat.undoes_id IS NULL THEN adj_cat.new_value
        ELSE COALESCE(adj_cat.new_value, cl.category)
    END AS effective_category,
    CASE
        WHEN adj_ess.id IS NOT NULL AND adj_ess.undoes_id IS NULL THEN adj_ess.new_value
        ELSE COALESCE(adj_ess.new_value, cl.essentiality)
    END AS effective_essentiality,
    COALESCE(adj_brand.new_value, cl.brand) AS effective_brand,
    cl.tx_kind AS classified_kind,
    cl.category AS classified_category,
    cl.essentiality AS classified_essentiality,
    cl.brand AS classified_brand,
    COALESCE(cl.deciding_layer, 'none') AS deciding_layer,
    cl.deciding_rule_id,
    cl.deciding_rule_name,
    COALESCE(cl.explanation, 'Nenhuma regra alcançou esta transação; enviada para revisão.') AS explanation,
    (
        (adj_cat.id IS NOT NULL AND (
            (adj_cat.undoes_id IS NULL AND adj_cat.new_value IS DISTINCT FROM cl.category)
            OR (adj_cat.undoes_id IS NOT NULL AND adj_cat.new_value IS NOT NULL AND adj_cat.new_value IS DISTINCT FROM cl.category)
        ))
        OR (adj_ess.id IS NOT NULL AND (
            (adj_ess.undoes_id IS NULL AND adj_ess.new_value IS DISTINCT FROM cl.essentiality)
            OR (adj_ess.undoes_id IS NOT NULL AND adj_ess.new_value IS NOT NULL AND adj_ess.new_value IS DISTINCT FROM cl.essentiality)
        ))
        OR (adj_brand.id IS NOT NULL AND adj_brand.new_value IS NOT NULL AND (adj_brand.undoes_id IS NULL OR adj_brand.new_value IS DISTINCT FROM cl.brand))
        OR (adj_kind.id IS NOT NULL AND adj_kind.new_value IS NOT NULL AND (adj_kind.undoes_id IS NULL OR adj_kind.new_value IS DISTINCT FROM cl.tx_kind))
        OR (adj_desc.id IS NOT NULL AND adj_desc.new_value IS NOT NULL AND (adj_desc.undoes_id IS NULL OR adj_desc.new_value IS DISTINCT FROM lv.original_description))
        OR (adj_pm.id IS NOT NULL AND adj_pm.new_value IS NOT NULL AND (adj_pm.undoes_id IS NULL OR adj_pm.new_value IS DISTINCT FROM lv.original_payment_method))
        OR (adj_atyp.id IS NOT NULL AND adj_atyp.new_value IS NOT NULL AND (adj_atyp.undoes_id IS NULL OR adj_atyp.new_value IS DISTINCT FROM CASE WHEN lv.is_atypical THEN 'true' ELSE 'false' END))
    ) AS has_manual_adjustments,
    lv.original_payment_method,
    COALESCE(adj_pm.new_value, lv.original_payment_method) AS effective_payment_method,
    CASE
        WHEN adj_atyp.new_value IS NOT NULL THEN lower(adj_atyp.new_value) IN ('true', '1', 't', 'yes')
        ELSE lv.is_atypical
    END AS effective_is_atypical
FROM banking.transaction t
JOIN latest_version lv ON lv.transaction_id = t.id AND lv.is_removed = false
JOIN banking.account a ON a.id = t.account_id
JOIN banking.connection c ON c.id = a.connection_id
LEFT JOIN banking.classification cl ON cl.transaction_id = t.id
LEFT JOIN LATERAL (
    SELECT a1.id, a1.new_value, a1.undoes_id
    FROM banking.adjustment a1
    WHERE a1.transaction_id = t.id AND a1.field_name = 'category'
    ORDER BY a1.created_at DESC, a1.id DESC
    LIMIT 1
) adj_cat ON true
LEFT JOIN LATERAL (
    SELECT a2.id, a2.new_value, a2.undoes_id
    FROM banking.adjustment a2
    WHERE a2.transaction_id = t.id AND a2.field_name = 'essentiality'
    ORDER BY a2.created_at DESC, a2.id DESC
    LIMIT 1
) adj_ess ON true
LEFT JOIN LATERAL (
    SELECT a3.id, a3.new_value, a3.undoes_id
    FROM banking.adjustment a3
    WHERE a3.transaction_id = t.id AND a3.field_name = 'brand'
    ORDER BY a3.created_at DESC, a3.id DESC
    LIMIT 1
) adj_brand ON true
LEFT JOIN LATERAL (
    SELECT a4.id, a4.new_value, a4.undoes_id
    FROM banking.adjustment a4
    WHERE a4.transaction_id = t.id AND a4.field_name = 'kind'
    ORDER BY a4.created_at DESC, a4.id DESC
    LIMIT 1
) adj_kind ON true
LEFT JOIN LATERAL (
    SELECT a5.id, a5.new_value, a5.undoes_id
    FROM banking.adjustment a5
    WHERE a5.transaction_id = t.id AND a5.field_name = 'description'
    ORDER BY a5.created_at DESC, a5.id DESC
    LIMIT 1
) adj_desc ON true
LEFT JOIN LATERAL (
    SELECT a6.id, a6.new_value, a6.undoes_id
    FROM banking.adjustment a6
    WHERE a6.transaction_id = t.id AND a6.field_name = 'payment_method'
    ORDER BY a6.created_at DESC, a6.id DESC
    LIMIT 1
) adj_pm ON true
LEFT JOIN LATERAL (
    SELECT a7.id, a7.new_value, a7.undoes_id
    FROM banking.adjustment a7
    WHERE a7.transaction_id = t.id AND a7.field_name = 'is_atypical'
    ORDER BY a7.created_at DESC, a7.id DESC
    LIMIT 1
) adj_atyp ON true;
