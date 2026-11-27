-- Phase 4: Zero-Knowledge Cloudflare D1 Schema (matches Architecture.md)

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,                    -- UUIDv4
  email TEXT NOT NULL UNIQUE,
  auth_verifier_hash TEXT NOT NULL,       -- PBKDF2-SHA256 hash of client AuthKey
  kdf_salt BLOB NOT NULL,                 -- 16-byte random salt
  kdf_params TEXT NOT NULL,               -- JSON: {"alg":"argon2id","m":65536,"t":3,"p":4}
  encrypted_vault_key BLOB NOT NULL,      -- VK wrapped with KEK
  recovery_encrypted_vault_key BLOB,      -- VK wrapped with Recovery Key
  key_version INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,                    -- Device UUID
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device_name TEXT NOT NULL,              -- e.g. "MacBook Pro" / "Pixel 9"
  platform TEXT NOT NULL,                 -- "macos" | "android"
  refresh_token_hash TEXT NOT NULL,
  last_seen_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS encrypted_items (
  id TEXT PRIMARY KEY,                    -- Item UUIDv4
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  item_kind TEXT NOT NULL,                -- "folder" | "vault_item" (coarse structural tag only)
  ciphertext BLOB NOT NULL,               -- XChaCha20-Poly1305(VK, JSON payload)
  nonce BLOB NOT NULL,                    -- 24-byte nonce
  version INTEGER NOT NULL DEFAULT 1,     -- Monotonic optimistic concurrency version
  deleted INTEGER NOT NULL DEFAULT 0,     -- Tombstone flag (0/1) for cross-device deletes
  updated_at INTEGER NOT NULL,            -- Server-authoritative epoch ms on commit
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_items_user_updated ON encrypted_items(user_id, updated_at);
