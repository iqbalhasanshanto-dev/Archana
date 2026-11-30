export interface Env {
  DB: D1Database;
  JWT_SECRET: string;
  RESEND_API_KEY?: string;
  OTP_FROM_EMAIL?: string;
}

export interface OtpChallengeRow {
  email: string;
  code_hash: string;
  expires_at: number;
  attempts: number;
  sent_at: number;
}

export interface UserRow {
  id: string;
  email: string;
  auth_verifier_hash: string;
  kdf_salt: ArrayBuffer | Uint8Array | number[];
  kdf_params: string;
  encrypted_vault_key: ArrayBuffer | Uint8Array | number[];
  recovery_encrypted_vault_key: ArrayBuffer | Uint8Array | number[] | null;
  key_version: number;
  created_at: number;
  updated_at: number;
}

export interface DeviceRow {
  id: string;
  user_id: string;
  device_name: string;
  platform: string;
  refresh_token_hash: string;
  last_seen_at: number;
  created_at: number;
}

export interface EncryptedItemRow {
  id: string;
  user_id: string;
  item_kind: 'folder' | 'vault_item';
  ciphertext: ArrayBuffer | Uint8Array | number[];
  nonce: ArrayBuffer | Uint8Array | number[];
  version: number;
  deleted: number;
  updated_at: number;
  created_at: number;
}

export interface WireEncryptedItem {
  id: string;
  item_kind: 'folder' | 'vault_item';
  ciphertext: string;
  nonce: string;
  version: number;
  deleted: boolean;
  updated_at: number;
  created_at: number;
}

export interface JwtClaims {
  sub: string;
  did: string;
  iat: number;
  exp: number;
}
