package com.arcana.app

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.security.MessageDigest
import java.util.Arrays
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Native Android handler for `com.arcana/security`:
 * - BiometricPrompt + AndroidKeyStore AES-256-GCM VaultKey wrapping
 * - ClipDescription.EXTRA_IS_SENSITIVE clipboard copy + SHA-256 guarded TTL wipe
 * - WindowManager.LayoutParams.FLAG_SECURE screen-capture protection
 */
class ArcanaSecurityPlugin(
    private val activity: FragmentActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL_NAME = "com.arcana/security"
        private const val KEYSTORE_PROVIDER = "AndroidKeyStore"
        private const val KEY_ALIAS = "com.arcana.app.biometric_vault_key"
        private const val PREFS_NAME = "arcana_biometric_vault"
        private const val PREF_CIPHERTEXT = "wrapped_vault_key_ct"
        private const val PREF_IV = "wrapped_vault_key_iv"
        private const val EXTRA_IS_SENSITIVE_COMPAT = "android.content.extra.IS_SENSITIVE"
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingClearRunnable: Runnable? = null
    private var lastCopiedDigest: ByteArray? = null
    private var biometricPromptActive = false

    init {
        channel.setMethodCallHandler(this)
        applyScreenProtection(true)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isBiometricAvailable" -> {
                result.success(canAuthenticateStrong())
            }

            "getBiometricType" -> {
                result.success(if (canAuthenticateStrong()) "biometrics" else "none")
            }

            "storeBiometricVaultKey" -> {
                val vaultKey = call.argument<ByteArray>("vaultKey")
                val reason = call.argument<String>("localizedReason")
                    ?: "Enable biometric unlock for Arcana"
                if (vaultKey == null || vaultKey.size != 32) {
                    vaultKey?.let { Arrays.fill(it, 0.toByte()) }
                    result.error("INVALID_KEY_SIZE", "VaultKey must be 32 bytes.", null)
                    return
                }
                val copy = vaultKey.copyOf()
                Arrays.fill(vaultKey, 0.toByte())
                encryptAndStoreVaultKey(copy, reason, result)
            }

            "retrieveBiometricVaultKey" -> {
                val reason = call.argument<String>("localizedReason")
                    ?: "Unlock your Arcana vault"
                decryptAndRetrieveVaultKey(reason, result)
            }

            "deleteBiometricVaultKey" -> {
                deleteStoredKeyAndBlob()
                result.success(null)
            }

            "copySensitive" -> {
                val secret = call.argument<String>("secret")
                val ttlSeconds = call.argument<Int>("ttlSeconds") ?: 30
                if (secret == null) {
                    result.error("INVALID_ARGS", "Expected secret string.", null)
                    return
                }
                copySensitiveToClipboard(secret, ttlSeconds)
                result.success(null)
            }

            "clearClipboardIfMatch" -> {
                clearClipboardIfUnchanged()
                result.success(null)
            }

            "setScreenCaptureProtected" -> {
                val protected = call.argument<Boolean>("protected") ?: true
                applyScreenProtection(protected)
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }

    private fun canAuthenticateStrong(): Boolean {
        val manager = BiometricManager.from(activity)
        return manager.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_STRONG) ==
            BiometricManager.BIOMETRIC_SUCCESS
    }

    private fun getOrCreateKeyStoreKey(forceRecreate: Boolean = false): SecretKey {
        val keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
        if (!forceRecreate && keyStore.containsAlias(KEY_ALIAS)) {
            val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
            if (existing != null) return existing
        }
        if (keyStore.containsAlias(KEY_ALIAS)) {
            keyStore.deleteEntry(KEY_ALIAS)
        }

        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            KEYSTORE_PROVIDER,
        )
        val builder = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
            .setInvalidatedByBiometricEnrollment(true)

        generator.init(builder.build())
        return generator.generateKey()
    }

    private fun encryptAndStoreVaultKey(
        vaultKeyCopy: ByteArray,
        localizedReason: String,
        result: MethodChannel.Result,
    ) {
        if (!canAuthenticateStrong()) {
            Arrays.fill(vaultKeyCopy, 0.toByte())
            result.error("BIOMETRIC_UNAVAILABLE", "Biometric authentication is unavailable.", null)
            return
        }
        if (biometricPromptActive) {
            Arrays.fill(vaultKeyCopy, 0.toByte())
            result.error("BUSY", "Biometric prompt already active.", null)
            return
        }

        val cipher: Cipher
        try {
            val key = getOrCreateKeyStoreKey(forceRecreate = true)
            cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key)
        } catch (e: Exception) {
            Arrays.fill(vaultKeyCopy, 0.toByte())
            result.error("KEYSTORE_ERROR", e.message ?: "Unable to initialize Keystore cipher.", null)
            return
        }

        biometricPromptActive = true
        val executor = ContextCompat.getMainExecutor(activity)
        val prompt = BiometricPrompt(
            activity,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    biometricPromptActive = false
                    try {
                        val authedCipher = authResult.cryptoObject?.cipher
                            ?: throw IllegalStateException("Missing authenticated cipher.")
                        val ciphertext = authedCipher.doFinal(vaultKeyCopy)
                        val iv = authedCipher.iv

                        val prefs = activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                        prefs.edit()
                            .putString(PREF_CIPHERTEXT, Base64.encodeToString(ciphertext, Base64.NO_WRAP))
                            .putString(PREF_IV, Base64.encodeToString(iv, Base64.NO_WRAP))
                            .apply()

                        Arrays.fill(ciphertext, 0.toByte())
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("KEYSTORE_ENCRYPT_ERROR", e.message ?: "Unable to wrap VaultKey.", null)
                    } finally {
                        Arrays.fill(vaultKeyCopy, 0.toByte())
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    biometricPromptActive = false
                    Arrays.fill(vaultKeyCopy, 0.toByte())
                    val code = if (
                        errorCode == BiometricPrompt.ERROR_USER_CANCELED ||
                        errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON ||
                        errorCode == BiometricPrompt.ERROR_CANCELED
                    ) {
                        "USER_CANCELLED"
                    } else {
                        "BIOMETRIC_ERROR"
                    }
                    result.error(code, errString.toString(), errorCode)
                }

                override fun onAuthenticationFailed() {
                    // BiometricPrompt handles retry UI until success or terminal error.
                }
            },
        )

        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Enable biometric unlock")
            .setSubtitle(localizedReason)
            .setNegativeButtonText("Cancel")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()

        prompt.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
    }

    private fun decryptAndRetrieveVaultKey(
        localizedReason: String,
        result: MethodChannel.Result,
    ) {
        if (!canAuthenticateStrong()) {
            result.error("BIOMETRIC_UNAVAILABLE", "Biometric authentication is unavailable.", null)
            return
        }
        if (biometricPromptActive) {
            result.error("BUSY", "Biometric prompt already active.", null)
            return
        }

        val prefs = activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val ctBase64 = prefs.getString(PREF_CIPHERTEXT, null)
        val ivBase64 = prefs.getString(PREF_IV, null)
        if (ctBase64.isNullOrEmpty() || ivBase64.isNullOrEmpty()) {
            result.error("KEY_NOT_FOUND", "No biometric-wrapped vault key stored.", null)
            return
        }

        val ciphertext: ByteArray
        val iv: ByteArray
        val cipher: Cipher
        try {
            ciphertext = Base64.decode(ctBase64, Base64.NO_WRAP)
            iv = Base64.decode(ivBase64, Base64.NO_WRAP)
            val keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            val key = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
                ?: run {
                    deleteStoredKeyAndBlob()
                    result.error("KEY_NOT_FOUND", "AndroidKeyStore key not found.", null)
                    return
                }
            cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, iv))
        } catch (e: KeyPermanentlyInvalidatedException) {
            deleteStoredKeyAndBlob()
            result.error(
                "BIOMETRIC_INVALIDATED",
                "Biometric enrollment changed. Unlock with your Master Password to re-enable.",
                null,
            )
            return
        } catch (e: Exception) {
            result.error("KEYSTORE_ERROR", e.message ?: "Unable to prepare biometric unlock.", null)
            return
        }

        biometricPromptActive = true
        val executor = ContextCompat.getMainExecutor(activity)
        val prompt = BiometricPrompt(
            activity,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authResult: BiometricPrompt.AuthenticationResult) {
                    biometricPromptActive = false
                    var plaintext: ByteArray? = null
                    try {
                        val authedCipher = authResult.cryptoObject?.cipher
                            ?: throw IllegalStateException("Missing authenticated cipher.")
                        plaintext = authedCipher.doFinal(ciphertext)
                        result.success(plaintext.copyOf())
                    } catch (e: Exception) {
                        result.error("KEYSTORE_DECRYPT_ERROR", e.message ?: "Unable to unwrap VaultKey.", null)
                    } finally {
                        plaintext?.let { Arrays.fill(it, 0.toByte()) }
                        Arrays.fill(ciphertext, 0.toByte())
                    }
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    biometricPromptActive = false
                    Arrays.fill(ciphertext, 0.toByte())
                    val code = if (
                        errorCode == BiometricPrompt.ERROR_USER_CANCELED ||
                        errorCode == BiometricPrompt.ERROR_NEGATIVE_BUTTON ||
                        errorCode == BiometricPrompt.ERROR_CANCELED
                    ) {
                        "USER_CANCELLED"
                    } else {
                        "BIOMETRIC_ERROR"
                    }
                    result.error(code, errString.toString(), errorCode)
                }

                override fun onAuthenticationFailed() {
                    // BiometricPrompt continues prompting until success or terminal error.
                }
            },
        )

        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Unlock Arcana")
            .setSubtitle(localizedReason)
            .setNegativeButtonText("Use master password")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
            .build()

        prompt.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
    }

    private fun deleteStoredKeyAndBlob() {
        try {
            val keyStore = KeyStore.getInstance(KEYSTORE_PROVIDER).apply { load(null) }
            if (keyStore.containsAlias(KEY_ALIAS)) {
                keyStore.deleteEntry(KEY_ALIAS)
            }
        } catch (_: Exception) {
            // Best-effort keystore cleanup.
        }
        activity.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .clear()
            .apply()
    }

    private fun copySensitiveToClipboard(secret: String, ttlSeconds: Int) {
        cancelPendingClipboardClear()
        wipeLastDigest()

        val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        val clip = ClipData.newPlainText("Arcana Secret", secret)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            val extraKey = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                ClipDescription.EXTRA_IS_SENSITIVE
            } else {
                EXTRA_IS_SENSITIVE_COMPAT
            }
            clip.description.extras = PersistableBundle().apply {
                putBoolean(extraKey, true)
            }
        }
        clipboard.setPrimaryClip(clip)

        lastCopiedDigest = sha256(secret)
        if (ttlSeconds <= 0) return

        val runnable = Runnable {
            clearClipboardIfUnchanged()
        }
        pendingClearRunnable = runnable
        mainHandler.postDelayed(runnable, ttlSeconds * 1000L)
    }

    private fun clearClipboardIfUnchanged() {
        cancelPendingClipboardClear()
        val expected = lastCopiedDigest ?: return
        try {
            val clipboard = activity.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            val currentText = clipboard.primaryClip?.takeIf { it.itemCount > 0 }
                ?.getItemAt(0)
                ?.coerceToText(activity)
                ?.toString()
            if (!currentText.isNullOrEmpty()) {
                val currentDigest = sha256(currentText)
                val matches = MessageDigest.isEqual(currentDigest, expected)
                Arrays.fill(currentDigest, 0.toByte())
                if (matches) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        clipboard.clearPrimaryClip()
                    } else {
                        clipboard.setPrimaryClip(ClipData.newPlainText("", ""))
                    }
                }
            }
        } finally {
            wipeLastDigest()
        }
    }

    private fun applyScreenProtection(protected: Boolean) {
        mainHandler.post {
            if (protected) {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    private fun sha256(value: String): ByteArray {
        val bytes = value.toByteArray(StandardCharsets.UTF_8)
        return try {
            MessageDigest.getInstance("SHA-256").digest(bytes)
        } finally {
            Arrays.fill(bytes, 0.toByte())
        }
    }

    private fun cancelPendingClipboardClear() {
        pendingClearRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingClearRunnable = null
    }

    private fun wipeLastDigest() {
        lastCopiedDigest?.let { Arrays.fill(it, 0.toByte()) }
        lastCopiedDigest = null
    }

    fun dispose() {
        cancelPendingClipboardClear()
        wipeLastDigest()
        channel.setMethodCallHandler(null)
    }
}
