package com.arcana.app

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.service.autofill.Dataset
import android.view.WindowManager
import android.view.autofill.AutofillId
import android.view.autofill.AutofillManager
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import javax.crypto.Cipher

/**
 * Biometric-gated activity launched when the user selects an Arcana autofill dataset.
 *
 * Unlocks `AndroidKeyStore` RSA/AES secret storage only after user authentication,
 * populates the selected username / password / live TOTP fields, and returns the
 * unlocked `Dataset` via `AutofillManager.EXTRA_AUTHENTICATION_RESULT`.
 */
class ArcanaAutofillAuthActivity : FragmentActivity() {

    companion object {
        const val EXTRA_ENTRY_ID = "com.arcana.app.extra.ENTRY_ID"
        const val EXTRA_USERNAME_ID = "com.arcana.app.extra.USERNAME_ID"
        const val EXTRA_PASSWORD_ID = "com.arcana.app.extra.PASSWORD_ID"
        const val EXTRA_OTP_ID = "com.arcana.app.extra.OTP_ID"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)

        val entryId = intent.getStringExtra(EXTRA_ENTRY_ID)
        if (entryId.isNullOrEmpty()) {
            setResult(Activity.RESULT_CANCELED)
            finish()
            return
        }

        val executor = ContextCompat.getMainExecutor(this)
        val callback = object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                completeAutofill(entryId, result.cryptoObject?.cipher)
            }

            override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                setResult(Activity.RESULT_CANCELED)
                finish()
            }

            override fun onAuthenticationFailed() {
                // Allow retry within BiometricPrompt modal.
            }
        }

        val prompt = BiometricPrompt(this, executor, callback)
        val usesRsa = AutofillCryptoStore.usesBiometricRsaWrapping(this)

        if (usesRsa && AutofillCryptoStore.hasStrongBiometrics(this)) {
            val cipher = try {
                AutofillCryptoStore.createRsaDecryptCipher()
            } catch (_: Exception) {
                setResult(Activity.RESULT_CANCELED)
                finish()
                return
            }

            val info = BiometricPrompt.PromptInfo.Builder()
                .setTitle("Fill with Arcana")
                .setSubtitle("Authenticate to decrypt credentials")
                .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG)
                .setNegativeButtonText("Cancel")
                .build()
            prompt.authenticate(info, BiometricPrompt.CryptoObject(cipher))
        } else {
            val authenticators = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                BiometricManager.Authenticators.BIOMETRIC_WEAK or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            } else {
                BiometricManager.Authenticators.BIOMETRIC_WEAK
            }
            val builder = BiometricPrompt.PromptInfo.Builder()
                .setTitle("Fill with Arcana")
                .setSubtitle("Verify your identity to autofill")
                .setAllowedAuthenticators(authenticators)
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
                builder.setNegativeButtonText("Cancel")
            }
            prompt.authenticate(builder.build())
        }
    }

    private fun completeAutofill(entryId: String, cipher: Cipher?) {
        val secret = AutofillCryptoStore.decryptSecretEntry(this, entryId, cipher)
        if (secret == null) {
            setResult(Activity.RESULT_CANCELED)
            finish()
            return
        }

        val usernameId = parcelableExtra<AutofillId>(EXTRA_USERNAME_ID)
        val passwordId = parcelableExtra<AutofillId>(EXTRA_PASSWORD_ID)
        val otpId = parcelableExtra<AutofillId>(EXTRA_OTP_ID)

        val presentation = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply {
            setTextViewText(android.R.id.text1, secret.title)
        }

        @Suppress("DEPRECATION")
        val datasetBuilder = Dataset.Builder(presentation)
        usernameId?.let {
            datasetBuilder.setValue(it, AutofillValue.forText(secret.username))
        }
        passwordId?.let {
            datasetBuilder.setValue(it, AutofillValue.forText(secret.password))
        }
        otpId?.let { id ->
            val code = secret.totpSecret?.let { AutofillCryptoStore.computeTotpCode(it) }
            if (!code.isNullOrEmpty()) {
                datasetBuilder.setValue(id, AutofillValue.forText(code))
            }
        }

        val reply = Intent().apply {
            putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, datasetBuilder.build())
        }
        setResult(Activity.RESULT_OK, reply)
        finish()
    }

    @Suppress("DEPRECATION")
    private inline fun <reified T> parcelableExtra(key: String): T? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(key, T::class.java)
        } else {
            intent.getParcelableExtra(key)
        }
    }
}
