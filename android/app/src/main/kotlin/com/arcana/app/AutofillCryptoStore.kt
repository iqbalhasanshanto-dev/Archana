package com.arcana.app

import android.content.Context
import android.net.Uri
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.biometric.BiometricManager
import org.json.JSONArray
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.charset.StandardCharsets
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.SecureRandom
import java.security.spec.MGF1ParameterSpec
import java.util.Arrays
import java.util.Locale
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.OAEPParameterSpec
import javax.crypto.spec.PSource
import javax.crypto.spec.SecretKeySpec

data class AutofillMatchMetadata(
    val id: String,
    val title: String,
    val domains: List<String>,
    val androidPackages: List<String>,
    val username: String,
)

data class AutofillSecretPayload(
    val id: String,
    val title: String,
    val username: String,
    val password: String,
    val totpSecret: String?,
)

/**
 * Hardware-backed `AndroidKeyStore` encrypted autofill storage.
 *
 * Security model:
 * - Matching metadata & staged save requests are encrypted with AES-256-GCM in Keystore
 *   so background `onFillRequest` can identify matching domains without storing plaintext on disk.
 * - Full secret payloads (passwords & TOTP seeds) use envelope encryption: a random 256-bit AES
 *   key encrypts the secrets JSON, and an AndroidKeyStore RSA-OAEP private key (requiring
 *   biometric auth whenever strong biometrics are enrolled) wraps that ephemeral AES key.
 */
object AutofillCryptoStore {
    private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
    private const val KEY_ALIAS_META = "com.arcana.app.autofill.meta_aes"
    private const val KEY_ALIAS_SECRETS_RSA = "com.arcana.app.autofill.secrets_rsa"
    private const val KEY_ALIAS_SECRETS_FALLBACK_AES = "com.arcana.app.autofill.secrets_aes"
    private const val PREFS_NAME = "arcana_autofill_encrypted_store"

    private const val PREF_META_CT = "meta_ct"
    private const val PREF_META_IV = "meta_iv"
    private const val PREF_SECRETS_CT = "secrets_ct"
    private const val PREF_SECRETS_IV = "secrets_iv"
    private const val PREF_SECRETS_WRAPPED_KEY = "secrets_wrapped_key"
    private const val PREF_SECRETS_USES_RSA = "secrets_uses_rsa"
    private const val PREF_PENDING_SAVES_CT = "pending_saves_ct"
    private const val PREF_PENDING_SAVES_IV = "pending_saves_iv"

    private val oaepSpec = OAEPParameterSpec(
        "SHA-256",
        "MGF1",
        MGF1ParameterSpec.SHA1,
        PSource.PSpecified.DEFAULT,
    )

    fun hasStrongBiometrics(context: Context): Boolean {
        val manager = BiometricManager.from(context)
        return manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS
    }

    fun syncEntries(context: Context, entries: List<Map<String, Any?>>) {
        val metaArray = JSONArray()
        val secretsMap = JSONObject()

        for (entry in entries) {
            val id = entry["id"] as? String ?: continue
            val title = entry["title"] as? String ?: "Login"
            val username = entry["username"] as? String ?: ""
            val password = entry["password"] as? String ?: ""
            val totpSecret = entry["totpSecret"] as? String
            val domains = (entry["domains"] as? List<*>)?.mapNotNull { it as? String } ?: emptyList()
            val packages = (entry["androidPackages"] as? List<*>)?.mapNotNull { it as? String } ?: emptyList()

            metaArray.put(
                JSONObject().apply {
                    put("id", id)
                    put("title", title)
                    put("username", username)
                    put("domains", JSONArray(domains))
                    put("androidPackages", JSONArray(packages))
                },
            )
            secretsMap.put(
                id,
                JSONObject().apply {
                    put("id", id)
                    put("title", title)
                    put("username", username)
                    put("password", password)
                    if (!totpSecret.isNullOrBlank()) {
                        put("totpSecret", totpSecret)
                    }
                },
            )
        }

        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val metaBytes = metaArray.toString().toByteArray(StandardCharsets.UTF_8)
        val secretBytes = secretsMap.toString().toByteArray(StandardCharsets.UTF_8)

        try {
            val (metaCt, metaIv) = encryptWithKeystoreAes(KEY_ALIAS_META, metaBytes)
            prefs.edit()
                .putString(PREF_META_CT, Base64.encodeToString(metaCt, Base64.NO_WRAP))
                .putString(PREF_META_IV, Base64.encodeToString(metaIv, Base64.NO_WRAP))
                .apply()

            if (hasStrongBiometrics(context)) {
                val aesKeyBytes = ByteArray(32)
                SecureRandom().nextBytes(aesKeyBytes)
                try {
                    val dataCipher = Cipher.getInstance("AES/GCM/NoPadding")
                    dataCipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(aesKeyBytes, "AES"))
                    val secCt = dataCipher.doFinal(secretBytes)
                    val secIv = dataCipher.iv

                    val pubKey = getOrCreateRsaPublicKey()
                    val wrapCipher = Cipher.getInstance("RSA/ECB/OAEPWithSHA-256AndMGF1Padding")
                    wrapCipher.init(Cipher.ENCRYPT_MODE, pubKey, oaepSpec)
                    val wrappedAes = wrapCipher.doFinal(aesKeyBytes)

                    prefs.edit()
                        .putString(PREF_SECRETS_CT, Base64.encodeToString(secCt, Base64.NO_WRAP))
                        .putString(PREF_SECRETS_IV, Base64.encodeToString(secIv, Base64.NO_WRAP))
                        .putString(PREF_SECRETS_WRAPPED_KEY, Base64.encodeToString(wrappedAes, Base64.NO_WRAP))
                        .putBoolean(PREF_SECRETS_USES_RSA, true)
                        .apply()
                } finally {
                    Arrays.fill(aesKeyBytes, 0.toByte())
                }
            } else {
                val (secCt, secIv) = encryptWithKeystoreAes(KEY_ALIAS_SECRETS_FALLBACK_AES, secretBytes)
                prefs.edit()
                    .putString(PREF_SECRETS_CT, Base64.encodeToString(secCt, Base64.NO_WRAP))
                    .putString(PREF_SECRETS_IV, Base64.encodeToString(secIv, Base64.NO_WRAP))
                    .remove(PREF_SECRETS_WRAPPED_KEY)
                    .putBoolean(PREF_SECRETS_USES_RSA, false)
                    .apply()
            }
        } finally {
            Arrays.fill(metaBytes, 0.toByte())
            Arrays.fill(secretBytes, 0.toByte())
        }
    }

    fun clearAll(context: Context) {
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit().clear().apply()
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        for (alias in listOf(KEY_ALIAS_META, KEY_ALIAS_SECRETS_RSA, KEY_ALIAS_SECRETS_FALLBACK_AES)) {
            if (ks.containsAlias(alias)) {
                ks.deleteEntry(alias)
            }
        }
    }

    fun findMatches(
        context: Context,
        webDomain: String?,
        packageName: String?,
    ): List<AutofillMatchMetadata> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val ctB64 = prefs.getString(PREF_META_CT, null) ?: return emptyList()
        val ivB64 = prefs.getString(PREF_META_IV, null) ?: return emptyList()

        val plainBytes = decryptWithKeystoreAes(
            KEY_ALIAS_META,
            Base64.decode(ctB64, Base64.NO_WRAP),
            Base64.decode(ivB64, Base64.NO_WRAP),
        ) ?: return emptyList()

        return try {
            val array = JSONArray(String(plainBytes, StandardCharsets.UTF_8))
            val normalizedHost = normalizeHost(webDomain)
            val normalizedPkg = packageName?.trim()?.lowercase(Locale.US)
            val matches = mutableListOf<AutofillMatchMetadata>()

            for (i in 0 until array.length()) {
                val obj = array.getJSONObject(i)
                val domains = jsonStringList(obj.optJSONArray("domains"))
                val packages = jsonStringList(obj.optJSONArray("androidPackages"))
                val domainMatch = normalizedHost != null && domains.any { d ->
                    val target = d.lowercase(Locale.US)
                    normalizedHost == target || normalizedHost.endsWith(".$target")
                }
                val packageMatch = !normalizedPkg.isNullOrEmpty() && packages.any { p ->
                    p.lowercase(Locale.US) == normalizedPkg
                }

                if (domainMatch || packageMatch) {
                    matches.add(
                        AutofillMatchMetadata(
                            id = obj.getString("id"),
                            title = obj.optString("title", "Login"),
                            domains = domains,
                            androidPackages = packages,
                            username = obj.optString("username", ""),
                        ),
                    )
                }
            }
            matches
        } finally {
            Arrays.fill(plainBytes, 0.toByte())
        }
    }

    fun usesBiometricRsaWrapping(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(PREF_SECRETS_USES_RSA, false)
    }

    fun createRsaDecryptCipher(): Cipher {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        val entry = ks.getEntry(KEY_ALIAS_SECRETS_RSA, null) as KeyStore.PrivateKeyEntry
        return Cipher.getInstance("RSA/ECB/OAEPWithSHA-256AndMGF1Padding").apply {
            init(Cipher.DECRYPT_MODE, entry.privateKey, oaepSpec)
        }
    }

    fun decryptSecretEntry(
        context: Context,
        entryId: String,
        unlockedRsaCipher: Cipher?,
    ): AutofillSecretPayload? {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val ctB64 = prefs.getString(PREF_SECRETS_CT, null) ?: return null
        val ivB64 = prefs.getString(PREF_SECRETS_IV, null) ?: return null
        val ct = Base64.decode(ctB64, Base64.NO_WRAP)
        val iv = Base64.decode(ivB64, Base64.NO_WRAP)

        val plainBytes: ByteArray = if (unlockedRsaCipher != null) {
            val wrappedKeyB64 = prefs.getString(PREF_SECRETS_WRAPPED_KEY, null) ?: return null
            val wrappedKey = Base64.decode(wrappedKeyB64, Base64.NO_WRAP)
            val aesKeyBytes = unlockedRsaCipher.doFinal(wrappedKey)
            try {
                val dataCipher = Cipher.getInstance("AES/GCM/NoPadding")
                dataCipher.init(
                    Cipher.DECRYPT_MODE,
                    SecretKeySpec(aesKeyBytes, "AES"),
                    GCMParameterSpec(128, iv),
                )
                dataCipher.doFinal(ct)
            } finally {
                Arrays.fill(aesKeyBytes, 0.toByte())
            }
        } else {
            decryptWithKeystoreAes(KEY_ALIAS_SECRETS_FALLBACK_AES, ct, iv) ?: return null
        }

        return try {
            val root = JSONObject(String(plainBytes, StandardCharsets.UTF_8))
            val obj = root.optJSONObject(entryId) ?: return null
            AutofillSecretPayload(
                id = obj.getString("id"),
                title = obj.optString("title", "Login"),
                username = obj.optString("username", ""),
                password = obj.optString("password", ""),
                totpSecret = obj.optString("totpSecret").takeIf { it.isNotEmpty() },
            )
        } finally {
            Arrays.fill(plainBytes, 0.toByte())
        }
    }

    fun stagePendingSave(
        context: Context,
        title: String,
        username: String,
        password: String,
        url: String?,
        packageName: String?,
    ) {
        val existing = readPendingSaveArray(context)
        existing.put(
            JSONObject().apply {
                put("title", title)
                put("username", username)
                put("password", password)
                if (!url.isNullOrBlank()) put("url", url)
                if (!packageName.isNullOrBlank()) put("packageName", packageName)
            },
        )
        val plain = existing.toString().toByteArray(StandardCharsets.UTF_8)
        try {
            val (ct, iv) = encryptWithKeystoreAes(KEY_ALIAS_META, plain)
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
                .putString(PREF_PENDING_SAVES_CT, Base64.encodeToString(ct, Base64.NO_WRAP))
                .putString(PREF_PENDING_SAVES_IV, Base64.encodeToString(iv, Base64.NO_WRAP))
                .apply()
        } finally {
            Arrays.fill(plain, 0.toByte())
        }
    }

    fun consumePendingSaves(context: Context): List<Map<String, Any?>> {
        val existing = readPendingSaveArray(context)
        context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit()
            .remove(PREF_PENDING_SAVES_CT)
            .remove(PREF_PENDING_SAVES_IV)
            .apply()

        val result = mutableListOf<Map<String, Any?>>()
        for (i in 0 until existing.length()) {
            val obj = existing.getJSONObject(i)
            result.add(
                mapOf(
                    "title" to obj.optString("title", "Saved Login"),
                    "username" to obj.optString("username", ""),
                    "password" to obj.optString("password", ""),
                    "url" to obj.optString("url").takeIf { it.isNotEmpty() },
                    "packageName" to obj.optString("packageName").takeIf { it.isNotEmpty() },
                ),
            )
        }
        return result
    }

    /** Computes current 6- or 8-digit RFC 6238 TOTP code from Base32 or `otpauth://` URI. */
    fun computeTotpCode(secretOrUri: String): String? {
        val trimmed = secretOrUri.trim()
        if (trimmed.isEmpty()) return null

        var rawSecret = trimmed
        var digits = 6
        var period = 30L
        var alg = "HmacSHA1"

        if (trimmed.lowercase(Locale.US).startsWith("otpauth://")) {
            val uri = Uri.parse(trimmed)
            rawSecret = uri.getQueryParameter("secret") ?: return null
            digits = uri.getQueryParameter("digits")?.toIntOrNull() ?: 6
            period = uri.getQueryParameter("period")?.toLongOrNull() ?: 30L
            alg = when (uri.getQueryParameter("algorithm")?.uppercase(Locale.US)) {
                "SHA256" -> "HmacSHA256"
                "SHA512" -> "HmacSHA512"
                else -> "HmacSHA1"
            }
        }

        val keyBytes = decodeBase32(rawSecret) ?: return null
        return try {
            val counter = (System.currentTimeMillis() / 1000L) / period
            val counterBytes = ByteBuffer.allocate(8).putLong(counter).array()
            val mac = Mac.getInstance(alg)
            mac.init(SecretKeySpec(keyBytes, alg))
            val hash = mac.doFinal(counterBytes)
            val offset = hash.last().toInt() and 0x0F
            val binary = ((hash[offset].toInt() and 0x7F) shl 24) or
                ((hash[offset + 1].toInt() and 0xFF) shl 16) or
                ((hash[offset + 2].toInt() and 0xFF) shl 8) or
                (hash[offset + 3].toInt() and 0xFF)
            val mod = if (digits == 8) 100000000 else 1000000
            (binary % mod).toString().padLeftZero(digits)
        } finally {
            Arrays.fill(keyBytes, 0.toByte())
        }
    }

    private fun readPendingSaveArray(context: Context): JSONArray {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val ctB64 = prefs.getString(PREF_PENDING_SAVES_CT, null) ?: return JSONArray()
        val ivB64 = prefs.getString(PREF_PENDING_SAVES_IV, null) ?: return JSONArray()
        val plain = decryptWithKeystoreAes(
            KEY_ALIAS_META,
            Base64.decode(ctB64, Base64.NO_WRAP),
            Base64.decode(ivB64, Base64.NO_WRAP),
        ) ?: return JSONArray()
        return try {
            JSONArray(String(plain, StandardCharsets.UTF_8))
        } catch (_: Exception) {
            JSONArray()
        } finally {
            Arrays.fill(plain, 0.toByte())
        }
    }

    private fun encryptWithKeystoreAes(alias: String, plain: ByteArray): Pair<ByteArray, ByteArray> {
        val key = getOrCreateAesKey(alias)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key)
        return Pair(cipher.doFinal(plain), cipher.iv)
    }

    private fun decryptWithKeystoreAes(alias: String, ct: ByteArray, iv: ByteArray): ByteArray? {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        if (!ks.containsAlias(alias)) return null
        val key = ks.getKey(alias, null) as? SecretKey ?: return null
        return try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
            cipher.doFinal(ct)
        } catch (_: Exception) {
            null
        }
    }

    private fun getOrCreateAesKey(alias: String): SecretKey {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        if (ks.containsAlias(alias)) {
            (ks.getKey(alias, null) as? SecretKey)?.let { return it }
        }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE_PROVIDER)
        gen.init(
            KeyGenParameterSpec.Builder(
                alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    private fun getOrCreateRsaPublicKey(): java.security.PublicKey {
        val ks = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        if (ks.containsAlias(KEY_ALIAS_SECRETS_RSA)) {
            ks.getCertificate(KEY_ALIAS_SECRETS_RSA)?.publicKey?.let { return it }
        }
        val kpg = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, KEYSTORE_PROVIDER)
        kpg.initialize(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS_SECRETS_RSA,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_RSA_OAEP)
                .setKeySize(2048)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(true)
                .build(),
        )
        return kpg.generateKeyPair().public
    }

    private fun normalizeHost(raw: String?): String? {
        val trimmed = raw?.trim()?.lowercase(Locale.US) ?: return null
        if (trimmed.isEmpty()) return null
        return if (trimmed.startsWith("www.")) trimmed.substring(4) else trimmed
    }

    private fun jsonStringList(arr: JSONArray?): List<String> {
        if (arr == null) return emptyList()
        return (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { s -> s.isNotEmpty() } }
    }

    private fun decodeBase32(input: String): ByteArray? {
        val clean = input.uppercase(Locale.US).replace(Regex("[^A-Z2-7]"), "")
        if (clean.isEmpty()) return null
        val out = ByteArray((clean.length * 5) / 8)
        var buffer = 0
        var bitsLeft = 0
        var outIdx = 0
        for (ch in clean) {
            val val5 = when (ch) {
                in 'A'..'Z' -> ch.code - 'A'.code
                in '2'..'7' -> ch.code - '2'.code + 26
                else -> return null
            }
            buffer = (buffer shl 5) or val5
            bitsLeft += 5
            if (bitsLeft >= 8) {
                bitsLeft -= 8
                if (outIdx < out.size) {
                    out[outIdx++] = ((buffer shr bitsLeft) and 0xFF).toByte()
                }
            }
        }
        return out
    }

    private fun String.padLeftZero(length: Int): String =
        if (this.length >= length) this else "0".repeat(length - this.length) + this
}
