-- Migration 0002: Email OTP challenges for account setup verification

CREATE TABLE IF NOT EXISTS otp_challenges (
  email TEXT PRIMARY KEY,
  code_hash TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  sent_at INTEGER NOT NULL
);
