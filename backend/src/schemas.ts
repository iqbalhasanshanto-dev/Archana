import { z } from 'zod';

const base64Regex = /^[A-Za-z0-9+/]+={0,2}$/;
const base64String = z
  .string()
  .min(4)
  .max(1_048_576)
  .regex(base64Regex, 'Invalid base64 encoding');

export const EncryptedEnvelopeSchema = z.object({
  ciphertext: base64String,
  nonce: base64String,
});

export const KdfParamsSchema = z.object({
  alg: z.literal('argon2id'),
  m: z.number().int().min(1024).max(1_048_576),
  t: z.number().int().min(1).max(32),
  p: z.number().int().min(1).max(16),
  hashLength: z.number().int().min(16).max(64).optional(),
  saltLength: z.number().int().min(16).max(64).optional(),
});

export const RegisterRequestSchema = z.object({
  user_id: z.string().uuid().optional(),
  email: z.string().trim().email().max(254),
  auth_verifier: base64String,
  kdf_salt: base64String,
  kdf_params: KdfParamsSchema,
  encrypted_vault_key: EncryptedEnvelopeSchema,
  recovery_encrypted_vault_key: EncryptedEnvelopeSchema,
  device_name: z.string().trim().min(1).max(100),
  platform: z.enum(['macos', 'android']),
});

export const KdfParamsRequestSchema = z.object({
  email: z.string().trim().email().max(254),
});

export const SendOtpRequestSchema = z.object({
  email: z.string().trim().email().max(254),
});

export const VerifyOtpRequestSchema = z.object({
  email: z.string().trim().email().max(254),
  code: z.string().trim().regex(/^\d{6}$/, 'OTP code must be 6 digits'),
});

export const LoginRequestSchema = z.object({
  email: z.string().trim().email().max(254),
  auth_verifier: base64String,
  device_id: z.string().uuid().optional(),
  device_name: z.string().trim().min(1).max(100),
  platform: z.enum(['macos', 'android']),
});

export const RefreshRequestSchema = z.object({
  device_id: z.string().uuid(),
  refresh_token: z.string().min(16).max(512),
});

export const SyncPushItemSchema = z.object({
  id: z.string().min(1).max(128),
  item_kind: z.enum(['folder', 'vault_item']),
  ciphertext: base64String,
  nonce: base64String,
  base_version: z.number().int().min(0),
  deleted: z.boolean(),
});

export const SyncPushRequestSchema = z.object({
  items: z.array(SyncPushItemSchema).min(1).max(100),
});

export const KeyEnvelopeUpdateSchema = z.object({
  kdf_salt: base64String.optional(),
  kdf_params: KdfParamsSchema.optional(),
  auth_verifier: base64String.optional(),
  encrypted_vault_key: EncryptedEnvelopeSchema,
  recovery_encrypted_vault_key: EncryptedEnvelopeSchema.optional(),
  key_version: z.number().int().min(1),
});
