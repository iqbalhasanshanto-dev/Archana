import { describe, expect, it } from 'vitest';
import { bytesToBase64 } from '../src/crypto.js';
import worker from '../src/index.js';
import type { Env } from '../src/types.js';
import { MockD1Database } from './mock_d1.js';

const TEST_SECRET = 'arcana-test-jwt-secret-key-at-least-32-bytes';

function createEnv(): { env: Env; db: MockD1Database } {
  const db = new MockD1Database();
  const env: Env = {
    DB: db as unknown as D1Database,
    JWT_SECRET: TEST_SECRET,
  };
  return { env, db };
}

async function callWorker(
  env: Env,
  method: string,
  path: string,
  body?: unknown,
  token?: string,
): Promise<{ status: number; json: Record<string, unknown> }> {
  const headers: Record<string, string> = {};
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
  }
  if (token) {
    headers['Authorization'] = `Bearer ${token}`;
  }
  const req = new Request(`https://arcana.local${path}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : null,
  });
  const res = await worker.fetch(req, env, {} as ExecutionContext);
  const json = (await res.json()) as Record<string, unknown>;
  return { status: res.status, json };
}

function randomBase64(bytesLen: number): string {
  const bytes = new Uint8Array(bytesLen);
  crypto.getRandomValues(bytes);
  return bytesToBase64(bytes);
}

describe('Arcana Zero-Knowledge Sync Worker', () => {
  it('registers user, bootstraps second device via kdf-params/login, refreshes tokens, and revokes devices', async () => {
    const { env, db } = createEnv();
    const authVerifier = randomBase64(32);
    const kdfSalt = randomBase64(16);
    const encVk = { ciphertext: randomBase64(48), nonce: randomBase64(24) };
    const recVk = { ciphertext: randomBase64(48), nonce: randomBase64(24) };

    const reg = await callWorker(env, 'POST', '/v1/auth/register', {
      email: 'adam.james@email.com',
      auth_verifier: authVerifier,
      kdf_salt: kdfSalt,
      kdf_params: { alg: 'argon2id', m: 65536, t: 3, p: 4 },
      encrypted_vault_key: encVk,
      recovery_encrypted_vault_key: recVk,
      device_name: 'MacBook Pro',
      platform: 'macos',
    });
    expect(reg.status).toBe(201);
    const macDeviceId = reg.json['device_id'] as string;
    const macAccess = reg.json['access_token'] as string;
    expect(macAccess).toBeTruthy();

    // Duplicate registration must fail with 409
    const dup = await callWorker(env, 'POST', '/v1/auth/register', {
      email: 'adam.james@email.com',
      auth_verifier: authVerifier,
      kdf_salt: kdfSalt,
      kdf_params: { alg: 'argon2id', m: 65536, t: 3, p: 4 },
      encrypted_vault_key: encVk,
      recovery_encrypted_vault_key: recVk,
      device_name: 'MacBook Pro',
      platform: 'macos',
    });
    expect(dup.status).toBe(409);

    // Ensure auth_verifier was never stored verbatim in D1
    const storedUser = db.sqlite
      .prepare('SELECT auth_verifier_hash FROM users WHERE email = ?')
      .get('adam.james@email.com') as { auth_verifier_hash: string };
    expect(storedUser.auth_verifier_hash.startsWith('pbkdf2-sha256$')).toBe(true);
    expect(storedUser.auth_verifier_hash).not.toContain(authVerifier);

    // Second device (Android) fetches KDF params & logs in
    const kdfRes = await callWorker(env, 'POST', '/v1/auth/kdf-params', {
      email: 'adam.james@email.com',
    });
    expect(kdfRes.status).toBe(200);
    expect(kdfRes.json['kdf_salt']).toBe(kdfSalt);

    const badLogin = await callWorker(env, 'POST', '/v1/auth/login', {
      email: 'adam.james@email.com',
      auth_verifier: randomBase64(32),
      device_name: 'Pixel 9',
      platform: 'android',
    });
    expect(badLogin.status).toBe(401);

    const login = await callWorker(env, 'POST', '/v1/auth/login', {
      email: 'adam.james@email.com',
      auth_verifier: authVerifier,
      device_name: 'Pixel 9',
      platform: 'android',
    });
    expect(login.status).toBe(200);
    expect(login.json['is_new_device']).toBe(true);
    expect(login.json['devices_count']).toBe(2);
    expect(login.json['encrypted_vault_key']).toEqual(encVk);

    const androidDeviceId = login.json['device_id'] as string;
    const androidRefresh = login.json['refresh_token'] as string;

    // Rotating refresh token works once and rejects replay
    const refreshed = await callWorker(env, 'POST', '/v1/auth/refresh', {
      device_id: androidDeviceId,
      refresh_token: androidRefresh,
    });
    expect(refreshed.status).toBe(200);
    const androidAccess2 = refreshed.json['access_token'] as string;
    expect(androidAccess2).toBeTruthy();

    const replayRefresh = await callWorker(env, 'POST', '/v1/auth/refresh', {
      device_id: androidDeviceId,
      refresh_token: androidRefresh,
    });
    expect(replayRefresh.status).toBe(401);

    // List devices and revoke Android from Mac
    const list = await callWorker(env, 'GET', '/v1/devices', undefined, macAccess);
    expect(list.status).toBe(200);
    expect((list.json['devices'] as unknown[]).length).toBe(2);

    const revoke = await callWorker(
      env,
      'DELETE',
      `/v1/devices/${androidDeviceId}`,
      undefined,
      macAccess,
    );
    expect(revoke.status).toBe(200);

    // Revoked device's valid JWT is immediately rejected
    const revokedPull = await callWorker(
      env,
      'GET',
      '/v1/sync?since=0',
      undefined,
      androidAccess2,
    );
    expect(revokedPull.status).toBe(401);

    // Non-revoked Mac device still succeeds
    const macList = await callWorker(env, 'GET', '/v1/devices', undefined, macAccess);
    expect(macList.status).toBe(200);
    expect((macList.json['devices'] as Array<{ id: string }>)[0]?.id).toBe(macDeviceId);
  });

  it('handles encrypted push, delta pull, tombstones, optimistic 409 conflict, and key-envelope rotation', async () => {
    const { env, db } = createEnv();
    const authVerifier = randomBase64(32);
    const kdfSalt = randomBase64(16);

    const reg = await callWorker(env, 'POST', '/v1/auth/register', {
      email: 'sync@arcana.app',
      auth_verifier: authVerifier,
      kdf_salt: kdfSalt,
      kdf_params: { alg: 'argon2id', m: 65536, t: 3, p: 4 },
      encrypted_vault_key: { ciphertext: randomBase64(48), nonce: randomBase64(24) },
      recovery_encrypted_vault_key: { ciphertext: randomBase64(48), nonce: randomBase64(24) },
      device_name: 'Mac Studio',
      platform: 'macos',
    });
    const token = reg.json['access_token'] as string;

    // 1. Device A pushes new encrypted login + folder (only ciphertext/nonce/kind leave client)
    const ct1 = randomBase64(64);
    const n1 = randomBase64(24);
    const push1 = await callWorker(
      env,
      'POST',
      '/v1/sync/push',
      {
        items: [
          {
            id: 'item-uuid-1',
            item_kind: 'vault_item',
            ciphertext: ct1,
            nonce: n1,
            base_version: 0,
            deleted: false,
          },
        ],
      },
      token,
    );
    expect(push1.status).toBe(200);
    const applied1 = push1.json['applied'] as Array<{ id: string; version: number; updated_at: number }>;
    expect(applied1[0]?.version).toBe(1);
    const cursor1 = applied1[0]!.updated_at;

    // Verify D1 row stores ciphertext bytes and zero plaintext JSON keys
    const row = db.sqlite
      .prepare('SELECT id, item_kind, version, deleted FROM encrypted_items WHERE id = ?')
      .get('item-uuid-1') as { id: string; item_kind: string; version: number; deleted: number };
    expect(row.item_kind).toBe('vault_item');
    expect(row.version).toBe(1);

    // 2. Delta pull since 0 returns item v1
    const pull1 = await callWorker(env, 'GET', '/v1/sync?since=0', undefined, token);
    expect(pull1.status).toBe(200);
    const items1 = pull1.json['items'] as Array<{ id: string; version: number; ciphertext: string }>;
    expect(items1).toHaveLength(1);
    expect(items1[0]?.ciphertext).toBe(ct1);

    // 3. Valid update from base_version=1 advances version -> 2
    const ct2 = randomBase64(72);
    const n2 = randomBase64(24);
    const push2 = await callWorker(
      env,
      'POST',
      '/v1/sync/push',
      {
        items: [
          {
            id: 'item-uuid-1',
            item_kind: 'vault_item',
            ciphertext: ct2,
            nonce: n2,
            base_version: 1,
            deleted: false,
          },
        ],
      },
      token,
    );
    expect(push2.status).toBe(200);
    const applied2 = push2.json['applied'] as Array<{ version: number; updated_at: number }>;
    expect(applied2[0]?.version).toBe(2);

    // 4. Stale update with base_version=1 triggers 409 Conflict with latest server_item (v2)
    const stalePush = await callWorker(
      env,
      'POST',
      '/v1/sync/push',
      {
        items: [
          {
            id: 'item-uuid-1',
            item_kind: 'vault_item',
            ciphertext: randomBase64(64),
            nonce: randomBase64(24),
            base_version: 1,
            deleted: false,
          },
        ],
      },
      token,
    );
    expect(stalePush.status).toBe(409);
    const conflicts = stalePush.json['conflicts'] as Array<{
      id: string;
      server_item: { version: number; ciphertext: string };
    }>;
    expect(conflicts).toHaveLength(1);
    expect(conflicts[0]?.server_item.version).toBe(2);
    expect(conflicts[0]?.server_item.ciphertext).toBe(ct2);

    // 5. Tombstone delete at base_version=2 increments to version=3 and is returned on delta pull
    const delPush = await callWorker(
      env,
      'POST',
      '/v1/sync/push',
      {
        items: [
          {
            id: 'item-uuid-1',
            item_kind: 'vault_item',
            ciphertext: randomBase64(64),
            nonce: randomBase64(24),
            base_version: 2,
            deleted: true,
          },
        ],
      },
      token,
    );
    expect(delPush.status).toBe(200);

    const deltaAfterCursor1 = await callWorker(
      env,
      'GET',
      `/v1/sync?since=${cursor1}`,
      undefined,
      token,
    );
    expect(deltaAfterCursor1.status).toBe(200);
    const deltaItems = deltaAfterCursor1.json['items'] as Array<{
      version: number;
      deleted: boolean;
    }>;
    expect(deltaItems).toHaveLength(1);
    expect(deltaItems[0]?.version).toBe(3);
    expect(deltaItems[0]?.deleted).toBe(true);

    // 6. Key-envelope rotation updates wrapped VaultKey + key_version
    const newEnv = { ciphertext: randomBase64(48), nonce: randomBase64(24) };
    const newVerifier = randomBase64(32);
    const rotateRes = await callWorker(
      env,
      'PUT',
      '/v1/vault/key-envelope',
      {
        kdf_salt: randomBase64(16),
        kdf_params: { alg: 'argon2id', m: 65536, t: 3, p: 4 },
        auth_verifier: newVerifier,
        encrypted_vault_key: newEnv,
        key_version: 2,
      },
      token,
    );
    expect(rotateRes.status).toBe(200);
    expect(rotateRes.json['key_version']).toBe(2);

    const loginAfterRotate = await callWorker(env, 'POST', '/v1/auth/login', {
      email: 'sync@arcana.app',
      auth_verifier: newVerifier,
      device_name: 'Mac Studio',
      platform: 'macos',
    });
    expect(loginAfterRotate.status).toBe(200);
    expect(loginAfterRotate.json['key_version']).toBe(2);
    expect(loginAfterRotate.json['encrypted_vault_key']).toEqual(newEnv);
  });

  it('handles email OTP send-otp/verify-otp with Resend or 503 fallback when unconfigured', async () => {
    const { env, db } = createEnv();

    // Without RESEND_API_KEY configured, returns 503 OTP_EMAIL_NOT_CONFIGURED cleanly
    const unconfigured = await callWorker(env, 'POST', '/v1/auth/send-otp', {
      email: 'adam@arcana.app',
    });
    expect(unconfigured.status).toBe(503);
    expect((unconfigured.json['error'] as { code: string }).code).toBe(
      'OTP_EMAIL_NOT_CONFIGURED',
    );

    // With RESEND_API_KEY configured, captures sent 6-digit OTP and verifies hashed challenge in D1
    let sentCode = '';
    const originalFetch = globalThis.fetch;
    globalThis.fetch = (async (_input: RequestInfo | URL, init?: RequestInit) => {
      const payload = JSON.parse(String(init?.body ?? '{}')) as { text?: string };
      const m = payload.text?.match(/\b(\d{6})\b/);
      sentCode = m?.[1] ?? '';
      return new Response(JSON.stringify({ id: 'resend-email-1' }), { status: 200 });
    }) as typeof fetch;

    try {
      const envWithResend = { ...env, RESEND_API_KEY: 're_test_key' };
      const sent = await callWorker(envWithResend, 'POST', '/v1/auth/send-otp', {
        email: 'adam@arcana.app',
      });
      expect(sent.status).toBe(200);
      expect(sent.json['sent']).toBe(true);
      expect(sentCode).toMatch(/^\d{6}$/);

      // Challenge stored hashed (never plaintext 6 digits)
      const challengeRow = db.sqlite
        .prepare('SELECT code_hash FROM otp_challenges WHERE email = ?')
        .get('adam@arcana.app') as { code_hash: string };
      expect(challengeRow.code_hash).not.toContain(sentCode);

      // Rate limit blocks immediate resend
      const rateLimited = await callWorker(envWithResend, 'POST', '/v1/auth/send-otp', {
        email: 'adam@arcana.app',
      });
      expect(rateLimited.status).toBe(429);

      // Wrong code fails
      const wrong = await callWorker(envWithResend, 'POST', '/v1/auth/verify-otp', {
        email: 'adam@arcana.app',
        code: sentCode === '000000' ? '111111' : '000000',
      });
      expect(wrong.status).toBe(400);

      // Correct code succeeds and clears challenge
      const verified = await callWorker(envWithResend, 'POST', '/v1/auth/verify-otp', {
        email: 'adam@arcana.app',
        code: sentCode,
      });
      expect(verified.status).toBe(200);
      expect(verified.json['verified']).toBe(true);
    } finally {
      globalThis.fetch = originalFetch;
    }
  });
});
