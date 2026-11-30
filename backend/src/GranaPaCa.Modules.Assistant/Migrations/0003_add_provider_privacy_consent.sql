-- Require explicit server-side privacy/pseudonymization consent before enabling external AI providers.
ALTER TABLE assistant.provider_config
    ADD COLUMN IF NOT EXISTS privacy_consent_accepted boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS consent_accepted_at timestamptz;
