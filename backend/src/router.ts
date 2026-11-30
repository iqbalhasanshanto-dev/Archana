import {
  base64ToBytes,
  bytesToBase64,
  bytesToUtf8,
  generateOpaqueToken,
  hashAuthVerifier,
  sha256Base64,
  signAccessJwt,
  timingSafeEqual,
  toUint8Array,
  utf8ToBytes,
  verifyAccessJwt,
  verifyAuthVerifier,
} from './crypto.js';
import {
  KdfParamsRequestSchema,
  KeyEnvelopeUpdateSchema,
  LoginRequestSchema,
  RefreshRequestSchema,
  RegisterRequestSchema,
  SendOtpRequestSchema,
  SyncPushRequestSchema,
  VerifyOtpRequestSchema,
} from './schemas.js';
import type {
  DeviceRow,
  EncryptedItemRow,
  Env,
  OtpChallengeRow,
  UserRow,
  WireEncryptedItem,
} from './types.js';

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
    },
  });
}

function errorResponse(code: string, message: string, status: number): Response {
  return jsonResponse({ error: { code, message } }, status);
}

async function parseJson<T>(
  request: Request,
  schema: { safeParse: (v: unknown) => { success: true; data: T } | { success: false; error: { issues: Array<{ message: string; path: Array<string | number> }> } } },
): Promise<{ ok: true; data: T } | { ok: false; response: Response }> {
  let raw: unknown;
  try {
    raw = await request.json();
  } catch {
    return { ok: false, response: errorResponse('INVALID_JSON', 'Malformed JSON body.', 400) };
  }
  const parsed = schema.safeParse(raw);
  if (!parsed.success) {
    const first = parsed.error.issues[0];
    const detail = first ? `${first.path.join('.')}: ${first.message}` : 'Validation error';
    return { ok: false, response: errorResponse('VALIDATION_ERROR', detail, 400) };
  }
  return { ok: true, data: parsed.data };
}

function formatWireItem(row: EncryptedItemRow): WireEncryptedItem {
  return {
    id: row.id,
    item_kind: row.item_kind,
    ciphertext: bytesToBase64(toUint8Array(row.ciphertext)),
    nonce: bytesToBase64(toUint8Array(row.nonce)),
    version: row.version,
    deleted: row.deleted !== 0,
    updated_at: row.updated_at,
    created_at: row.created_at,
  };
}

function decodeEnvelopeBlob(blob: ArrayBuffer | Uint8Array | number[]): unknown {
  return JSON.parse(bytesToUtf8(toUint8Array(blob)));
}

async function authenticateRequest(
  request: Request,
  env: Env,
): Promise<{ ok: true; userId: string; deviceId: string } | { ok: false; response: Response }> {
  const authHeader = request.headers.get('Authorization');
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    return {
      ok: false,
      response: errorResponse('UNAUTHORIZED', 'Missing bearer token.', 401),
    };
  }
  const token = authHeader.slice('Bearer '.length).trim();
  const claims = await verifyAccessJwt(token, env.JWT_SECRET);
  if (!claims) {
    return {
      ok: false,
      response: errorResponse('INVALID_TOKEN', 'Access token is invalid or expired.', 401),
    };
  }

  // Ensure the device has not been revoked.
  const device = await env.DB.prepare(
    'SELECT id FROM devices WHERE id = ? AND user_id = ?',
  )
    .bind(claims.did, claims.sub)
    .first<{ id: string }>();

  if (!device) {
    return {
      ok: false,
      response: errorResponse('DEVICE_REVOKED', 'Device session has been revoked.', 401),
    };
  }

  return { ok: true, userId: claims.sub, deviceId: claims.did };
}

export async function handleRequest(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const path = url.pathname;
  const method = request.method.toUpperCase();

  if (method === 'GET' && path === '/v1/health') {
    return jsonResponse({ ok: true, service: 'arcana-sync' });
  }

  if (method === 'POST' && path === '/v1/auth/send-otp') {
    const parsed = await parseJson(request, SendOtpRequestSchema);
    if (!parsed.ok) return parsed.response;
    const email = parsed.data.email.toLowerCase();

    if (!env.RESEND_API_KEY || env.RESEND_API_KEY.trim().length === 0) {
      return errorResponse(
        'OTP_EMAIL_NOT_CONFIGURED',
        'Email delivery is not configured on this server. Skip email verification for a local/personal vault.',
        503,
      );
    }

    const now = Date.now();
    const existing = await env.DB.prepare(
      'SELECT email, sent_at FROM otp_challenges WHERE email = ?',
    )
      .bind(email)
      .first<Pick<OtpChallengeRow, 'email' | 'sent_at'>>();
    if (existing && now - existing.sent_at < 25_000) {
      const waitSec = Math.ceil((25_000 - (now - existing.sent_at)) / 1000);
      return errorResponse(
        'RATE_LIMITED',
        `Please wait ${waitSec}s before requesting another code.`,
        429,
      );
    }

    const randomVal = crypto.getRandomValues(new Uint32Array(1))[0] ?? 0;
    const code = String(100_000 + (randomVal % 900_000));
    const codeHash = await sha256Base64(`${email}:${code}`);
    const expiresAt = now + 10 * 60 * 1000;

    await env.DB.prepare(
      `INSERT INTO otp_challenges (email, code_hash, expires_at, attempts, sent_at)
       VALUES (?, ?, ?, 0, ?)
       ON CONFLICT(email) DO UPDATE SET
         code_hash = excluded.code_hash,
         expires_at = excluded.expires_at,
         attempts = 0,
         sent_at = excluded.sent_at`,
    )
      .bind(email, codeHash, expiresAt, now)
      .run();

    const from = env.OTP_FROM_EMAIL?.trim() || 'Arcana <onboarding@resend.dev>';
    try {
      const resendRes = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${env.RESEND_API_KEY.trim()}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          from,
          to: [email],
          subject: 'Your Arcana verification code',
          text: `Your 6-digit Arcana verification code is ${code}. It expires in 10 minutes.`,
        }),
      });
      if (!resendRes.ok) {
        return errorResponse(
          'EMAIL_DELIVERY_FAILED',
          'Unable to send verification email right now.',
          502,
        );
      }
    } catch {
      return errorResponse(
        'EMAIL_DELIVERY_FAILED',
        'Unable to reach email delivery provider.',
        502,
      );
    }

    return jsonResponse({
      sent: true,
      delivery: 'email',
      expires_in_seconds: 600,
    });
  }

  if (method === 'POST' && path === '/v1/auth/verify-otp') {
    const parsed = await parseJson(request, VerifyOtpRequestSchema);
    if (!parsed.ok) return parsed.response;
    const email = parsed.data.email.toLowerCase();
    const code = parsed.data.code.trim();
    const now = Date.now();

    const row = await env.DB.prepare(
      'SELECT email, code_hash, expires_at, attempts, sent_at FROM otp_challenges WHERE email = ?',
    )
      .bind(email)
      .first<OtpChallengeRow>();

    if (!row) {
      return errorResponse('OTP_NOT_FOUND', 'Request a verification code first.', 400);
    }
    if (now > row.expires_at) {
      await env.DB.prepare('DELETE FROM otp_challenges WHERE email = ?').bind(email).run();
      return errorResponse('OTP_EXPIRED', 'Verification code has expired. Request a new one.', 400);
    }
    if (row.attempts >= 5) {
      await env.DB.prepare('DELETE FROM otp_challenges WHERE email = ?').bind(email).run();
      return errorResponse('TOO_MANY_ATTEMPTS', 'Too many incorrect attempts. Request a new code.', 429);
    }

    const presentedHash = await sha256Base64(`${email}:${code}`);
    const match = timingSafeEqual(
      base64ToBytes(row.code_hash),
      base64ToBytes(presentedHash),
    );
    if (!match) {
      await env.DB.prepare('UPDATE otp_challenges SET attempts = attempts + 1 WHERE email = ?')
        .bind(email)
        .run();
      return errorResponse('INVALID_OTP', 'Incorrect verification code.', 400);
    }

    await env.DB.prepare('DELETE FROM otp_challenges WHERE email = ?').bind(email).run();
    return jsonResponse({ verified: true, email });
  }

  if (method === 'POST' && path === '/v1/auth/register') {
    const parsed = await parseJson(request, RegisterRequestSchema);
    if (!parsed.ok) return parsed.response;
    const body = parsed.data;
    const email = body.email.toLowerCase();
    const userId = body.user_id ?? crypto.randomUUID();

    const existing = await env.DB.prepare('SELECT id FROM users WHERE email = ? OR id = ?')
      .bind(email, userId)
      .first<{ id: string }>();
    if (existing) {
      return errorResponse('EMAIL_EXISTS', 'An account with this email or user ID already exists.', 409);
    }

    const deviceId = crypto.randomUUID();
    const now = Date.now();
    const authVerifierHash = await hashAuthVerifier(body.auth_verifier);
    const refreshToken = generateOpaqueToken(32);
    const refreshTokenHash = await sha256Base64(refreshToken);

    const kdfSaltBytes = base64ToBytes(body.kdf_salt);
    const encVkBytes = utf8ToBytes(JSON.stringify(body.encrypted_vault_key));
    const recVkBytes = utf8ToBytes(JSON.stringify(body.recovery_encrypted_vault_key));

    await env.DB.batch([
      env.DB.prepare(
        'INSERT INTO users (id, email, auth_verifier_hash, kdf_salt, kdf_params, encrypted_vault_key, recovery_encrypted_vault_key, key_version, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?)',
      ).bind(
        userId,
        email,
        authVerifierHash,
        kdfSaltBytes,
        JSON.stringify(body.kdf_params),
        encVkBytes,
        recVkBytes,
        now,
        now,
      ),
      env.DB.prepare(
        'INSERT INTO devices (id, user_id, device_name, platform, refresh_token_hash, last_seen_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
      ).bind(
        deviceId,
        userId,
        body.device_name,
        body.platform,
        refreshTokenHash,
        now,
        now,
      ),
    ]);

    const accessToken = await signAccessJwt(userId, deviceId, env.JWT_SECRET, now);
    return jsonResponse(
      {
        user_id: userId,
        device_id: deviceId,
        access_token: accessToken,
        refresh_token: refreshToken,
        key_version: 1,
        devices_count: 1,
      },
      201,
    );
  }

  if (method === 'POST' && path === '/v1/auth/kdf-params') {
    const parsed = await parseJson(request, KdfParamsRequestSchema);
    if (!parsed.ok) return parsed.response;
    const email = parsed.data.email.toLowerCase();

    const user = await env.DB.prepare(
      'SELECT id, kdf_salt, kdf_params, key_version FROM users WHERE email = ?',
    )
      .bind(email)
      .first<Pick<UserRow, 'id' | 'kdf_salt' | 'kdf_params' | 'key_version'>>();

    if (!user) {
      return errorResponse('USER_NOT_FOUND', 'No synced vault exists for that email.', 404);
    }

    return jsonResponse({
      user_id: user.id,
      kdf_salt: bytesToBase64(toUint8Array(user.kdf_salt)),
      kdf_params: JSON.parse(user.kdf_params),
      key_version: user.key_version,
    });
  }

  if (method === 'POST' && path === '/v1/auth/login') {
    const parsed = await parseJson(request, LoginRequestSchema);
    if (!parsed.ok) return parsed.response;
    const body = parsed.data;
    const email = body.email.toLowerCase();

    const user = await env.DB.prepare('SELECT * FROM users WHERE email = ?')
      .bind(email)
      .first<UserRow>();

    if (!user) {
      return errorResponse('INVALID_CREDENTIALS', 'Invalid email or master password.', 401);
    }

    const ok = await verifyAuthVerifier(body.auth_verifier, user.auth_verifier_hash);
    if (!ok) {
      return errorResponse('INVALID_CREDENTIALS', 'Invalid email or master password.', 401);
    }

    const now = Date.now();
    const refreshToken = generateOpaqueToken(32);
    const refreshTokenHash = await sha256Base64(refreshToken);

    let deviceId = body.device_id;
    let isNewDevice = false;

    if (deviceId) {
      const existingDevice = await env.DB.prepare(
        'SELECT id FROM devices WHERE id = ? AND user_id = ?',
      )
        .bind(deviceId, user.id)
        .first<{ id: string }>();

      if (existingDevice) {
        await env.DB.prepare(
          'UPDATE devices SET device_name = ?, platform = ?, refresh_token_hash = ?, last_seen_at = ? WHERE id = ? AND user_id = ?',
        )
          .bind(body.device_name, body.platform, refreshTokenHash, now, deviceId, user.id)
          .run();
      } else {
        isNewDevice = true;
        await env.DB.prepare(
          'INSERT INTO devices (id, user_id, device_name, platform, refresh_token_hash, last_seen_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
        )
          .bind(deviceId, user.id, body.device_name, body.platform, refreshTokenHash, now, now)
          .run();
      }
    } else {
      deviceId = crypto.randomUUID();
      isNewDevice = true;
      await env.DB.prepare(
        'INSERT INTO devices (id, user_id, device_name, platform, refresh_token_hash, last_seen_at, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
      )
        .bind(deviceId, user.id, body.device_name, body.platform, refreshTokenHash, now, now)
        .run();
    }

    const countRow = await env.DB.prepare(
      'SELECT COUNT(*) AS cnt FROM devices WHERE user_id = ?',
    )
      .bind(user.id)
      .first<{ cnt: number }>();

    const accessToken = await signAccessJwt(user.id, deviceId, env.JWT_SECRET, now);
    return jsonResponse({
      user_id: user.id,
      device_id: deviceId,
      is_new_device: isNewDevice,
      devices_count: countRow?.cnt ?? 1,
      access_token: accessToken,
      refresh_token: refreshToken,
      kdf_salt: bytesToBase64(toUint8Array(user.kdf_salt)),
      kdf_params: JSON.parse(user.kdf_params),
      encrypted_vault_key: decodeEnvelopeBlob(user.encrypted_vault_key),
      recovery_encrypted_vault_key: user.recovery_encrypted_vault_key
        ? decodeEnvelopeBlob(user.recovery_encrypted_vault_key)
        : null,
      key_version: user.key_version,
    });
  }

  if (method === 'POST' && path === '/v1/auth/refresh') {
    const parsed = await parseJson(request, RefreshRequestSchema);
    if (!parsed.ok) return parsed.response;
    const { device_id: deviceId, refresh_token: token } = parsed.data;

    const device = await env.DB.prepare('SELECT * FROM devices WHERE id = ?')
      .bind(deviceId)
      .first<DeviceRow>();
    if (!device) {
      return errorResponse('INVALID_REFRESH', 'Session is invalid or revoked.', 401);
    }

    const presentedHash = await sha256Base64(token);
    const expectedBytes = base64ToBytes(device.refresh_token_hash);
    const presentedBytes = base64ToBytes(presentedHash);
    if (!timingSafeEqual(expectedBytes, presentedBytes)) {
      return errorResponse('INVALID_REFRESH', 'Refresh token mismatch.', 401);
    }

    const now = Date.now();
    const nextRefreshToken = generateOpaqueToken(32);
    const nextRefreshHash = await sha256Base64(nextRefreshToken);
    await env.DB.prepare(
      'UPDATE devices SET refresh_token_hash = ?, last_seen_at = ? WHERE id = ?',
    )
      .bind(nextRefreshHash, now, device.id)
      .run();

    const accessToken = await signAccessJwt(device.user_id, device.id, env.JWT_SECRET, now);
    return jsonResponse({
      access_token: accessToken,
      refresh_token: nextRefreshToken,
    });
  }

  // Authenticated endpoints below
  const auth = await authenticateRequest(request, env);
  if (!auth.ok) return auth.response;

  if (method === 'GET' && path === '/v1/devices') {
    const rows = await env.DB.prepare(
      'SELECT id, device_name, platform, last_seen_at, created_at FROM devices WHERE user_id = ? ORDER BY last_seen_at DESC',
    )
      .bind(auth.userId)
      .all<Pick<DeviceRow, 'id' | 'device_name' | 'platform' | 'last_seen_at' | 'created_at'>>();

    return jsonResponse({
      devices: rows.results.map((d) => ({
        id: d.id,
        device_name: d.device_name,
        platform: d.platform,
        last_seen_at: d.last_seen_at,
        created_at: d.created_at,
        is_current: d.id === auth.deviceId,
      })),
    });
  }

  if (method === 'DELETE' && path.startsWith('/v1/devices/')) {
    const targetId = path.slice('/v1/devices/'.length);
    if (!targetId) {
      return errorResponse('INVALID_ID', 'Device ID is required.', 400);
    }
    const res = await env.DB.prepare(
      'DELETE FROM devices WHERE id = ? AND user_id = ?',
    )
      .bind(targetId, auth.userId)
      .run();
    if ((res.meta?.changes ?? 0) === 0) {
      return errorResponse('NOT_FOUND', 'Device not found.', 404);
    }
    return jsonResponse({ deleted: true, id: targetId });
  }

  if (method === 'GET' && path === '/v1/sync') {
    const sinceRaw = url.searchParams.get('since') ?? '0';
    const limitRaw = url.searchParams.get('limit') ?? '100';
    const since = Number.parseInt(sinceRaw, 10);
    const limitParsed = Number.parseInt(limitRaw, 10);
    if (!Number.isFinite(since) || since < 0) {
      return errorResponse('INVALID_CURSOR', 'since must be a non-negative integer.', 400);
    }
    const limit = Number.isFinite(limitParsed)
      ? Math.min(Math.max(limitParsed, 1), 200)
      : 100;

    const queryResult = await env.DB.prepare(
      'SELECT id, user_id, item_kind, ciphertext, nonce, version, deleted, updated_at, created_at FROM encrypted_items WHERE user_id = ? AND updated_at > ? ORDER BY updated_at ASC, id ASC LIMIT ?',
    )
      .bind(auth.userId, since, limit + 1)
      .all<EncryptedItemRow>();

    const hasMore = queryResult.results.length > limit;
    const pageRows = hasMore
      ? queryResult.results.slice(0, limit)
      : queryResult.results;
    const items = pageRows.map(formatWireItem);
    const lastUpdated =
      items.length > 0 ? items[items.length - 1]!.updated_at : since;

    return jsonResponse({
      items,
      has_more: hasMore,
      server_time: hasMore ? lastUpdated : Math.max(since, lastUpdated),
    });
  }

  if (method === 'POST' && path === '/v1/sync/push') {
    const parsed = await parseJson(request, SyncPushRequestSchema);
    if (!parsed.ok) return parsed.response;

    const applied: Array<{ id: string; version: number; updated_at: number }> = [];
    const conflicts: Array<{ id: string; server_item: WireEncryptedItem }> = [];
    const maxRow = await env.DB.prepare(
      'SELECT COALESCE(MAX(updated_at), 0) AS max_ts FROM encrypted_items WHERE user_id = ?',
    )
      .bind(auth.userId)
      .first<{ max_ts: number }>();
    let commitTime = Math.max(Date.now(), (maxRow?.max_ts ?? 0) + 1);

    for (const incoming of parsed.data.items) {
      const now = commitTime;
      commitTime += 1;
      const ciphertextBytes = base64ToBytes(incoming.ciphertext);
      const nonceBytes = base64ToBytes(incoming.nonce);
      const deletedFlag = incoming.deleted ? 1 : 0;

      const existing = await env.DB.prepare(
        'SELECT id, user_id, item_kind, ciphertext, nonce, version, deleted, updated_at, created_at FROM encrypted_items WHERE id = ?',
      )
        .bind(incoming.id)
        .first<EncryptedItemRow>();

      if (existing && existing.user_id !== auth.userId) {
        return errorResponse('FORBIDDEN', 'Item belongs to another user.', 403);
      }

      if (incoming.base_version === 0) {
        if (!existing) {
          await env.DB.prepare(
            'INSERT INTO encrypted_items (id, user_id, item_kind, ciphertext, nonce, version, deleted, updated_at, created_at) VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?)',
          )
            .bind(
              incoming.id,
              auth.userId,
              incoming.item_kind,
              ciphertextBytes,
              nonceBytes,
              deletedFlag,
              now,
              now,
            )
            .run();
          applied.push({ id: incoming.id, version: 1, updated_at: now });
        } else {
          conflicts.push({ id: incoming.id, server_item: formatWireItem(existing) });
        }
        continue;
      }

      if (!existing) {
        return errorResponse(
          'ITEM_NOT_FOUND',
          `Cannot update missing item ${incoming.id} with base_version > 0.`,
          404,
        );
      }

      const updateRes = await env.DB.prepare(
        'UPDATE encrypted_items SET item_kind = ?, ciphertext = ?, nonce = ?, version = version + 1, deleted = ?, updated_at = ? WHERE id = ? AND user_id = ? AND version = ?',
      )
        .bind(
          incoming.item_kind,
          ciphertextBytes,
          nonceBytes,
          deletedFlag,
          now,
          incoming.id,
          auth.userId,
          incoming.base_version,
        )
        .run();

      if ((updateRes.meta?.changes ?? 0) === 1) {
        applied.push({
          id: incoming.id,
          version: incoming.base_version + 1,
          updated_at: now,
        });
      } else {
        const latest = await env.DB.prepare(
          'SELECT id, user_id, item_kind, ciphertext, nonce, version, deleted, updated_at, created_at FROM encrypted_items WHERE id = ? AND user_id = ?',
        )
          .bind(incoming.id, auth.userId)
          .first<EncryptedItemRow>();
        if (latest) {
          conflicts.push({ id: incoming.id, server_item: formatWireItem(latest) });
        }
      }
    }

    return jsonResponse(
      {
        applied,
        conflicts,
        server_time: commitTime,
      },
      conflicts.length > 0 ? 409 : 200,
    );
  }

  if (method === 'PUT' && path === '/v1/vault/key-envelope') {
    const parsed = await parseJson(request, KeyEnvelopeUpdateSchema);
    if (!parsed.ok) return parsed.response;
    const body = parsed.data;
    const now = Date.now();

    const sets: string[] = ['encrypted_vault_key = ?', 'key_version = ?', 'updated_at = ?'];
    const args: unknown[] = [
      utf8ToBytes(JSON.stringify(body.encrypted_vault_key)),
      body.key_version,
      now,
    ];

    if (body.recovery_encrypted_vault_key) {
      sets.push('recovery_encrypted_vault_key = ?');
      args.push(utf8ToBytes(JSON.stringify(body.recovery_encrypted_vault_key)));
    }
    if (body.kdf_salt) {
      sets.push('kdf_salt = ?');
      args.push(base64ToBytes(body.kdf_salt));
    }
    if (body.kdf_params) {
      sets.push('kdf_params = ?');
      args.push(JSON.stringify(body.kdf_params));
    }
    if (body.auth_verifier) {
      sets.push('auth_verifier_hash = ?');
      args.push(await hashAuthVerifier(body.auth_verifier));
    }
    args.push(auth.userId);

    await env.DB.prepare(
      `UPDATE users SET ${sets.join(', ')} WHERE id = ?`,
    )
      .bind(...args)
      .run();

    return jsonResponse({
      key_version: body.key_version,
      updated_at: now,
    });
  }

  return errorResponse('NOT_FOUND', `Route not found: ${method} ${path}`, 404);
}
