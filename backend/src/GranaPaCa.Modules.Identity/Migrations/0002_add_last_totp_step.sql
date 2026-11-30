-- Persist last accepted TOTP time-step per owner to prevent 90-second replay (RFC 6238 §5.2).
ALTER TABLE identity.owner
    ADD COLUMN IF NOT EXISTS last_totp_step bigint;
