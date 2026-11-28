package com.arcana.app

import android.app.PendingIntent
import android.app.assist.AssistStructure
import android.content.Intent
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillRequest
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.text.InputType
import android.view.View
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.widget.RemoteViews

/**
 * Android OS [AutofillService] for Arcana.
 *
 * Never unlocks secrets directly inside background `onFillRequest`; instead attaches
 * a `PendingIntent` to [ArcanaAutofillAuthActivity] requiring biometric/device authentication
 * before decrypting password / TOTP payloads from `AndroidKeyStore`.
 */
class ArcanaAutofillService : AutofillService() {

    private data class ParsedFields(
        var usernameId: AutofillId? = null,
        var passwordId: AutofillId? = null,
        var otpId: AutofillId? = null,
        var webDomain: String? = null,
        var packageName: String? = null,
        var usernameValue: String? = null,
        var passwordValue: String? = null,
    )

    override fun onFillRequest(
        request: FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback,
    ) {
        val structure = request.fillContexts.lastOrNull()?.structure
        if (structure == null) {
            callback.onSuccess(null)
            return
        }

        val parsed = ParsedFields(packageName = structure.activityComponent?.packageName)
        traverseStructure(structure, parsed)

        if (parsed.usernameId == null && parsed.passwordId == null && parsed.otpId == null) {
            callback.onSuccess(null)
            return
        }

        val matches = AutofillCryptoStore.findMatches(
            context = this,
            webDomain = parsed.webDomain,
            packageName = parsed.packageName,
        )

        val responseBuilder = FillResponse.Builder()

        matches.forEachIndexed { idx, entry ->
            val presentation = RemoteViews(packageName, android.R.layout.simple_list_item_1).apply {
                val label = if (entry.username.isNotEmpty()) {
                    "${entry.title} · ${entry.username}"
                } else {
                    entry.title
                }
                setTextViewText(android.R.id.text1, label)
            }

            val authIntent = Intent(this, ArcanaAutofillAuthActivity::class.java).apply {
                putExtra(ArcanaAutofillAuthActivity.EXTRA_ENTRY_ID, entry.id)
                parsed.usernameId?.let { putExtra(ArcanaAutofillAuthActivity.EXTRA_USERNAME_ID, it) }
                parsed.passwordId?.let { putExtra(ArcanaAutofillAuthActivity.EXTRA_PASSWORD_ID, it) }
                parsed.otpId?.let { putExtra(ArcanaAutofillAuthActivity.EXTRA_OTP_ID, it) }
            }

            val pendingIntent = PendingIntent.getActivity(
                this,
                1000 + idx,
                authIntent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

            @Suppress("DEPRECATION")
            val datasetBuilder = Dataset.Builder(presentation)
            parsed.usernameId?.let { datasetBuilder.setValue(it, null) }
            parsed.passwordId?.let { datasetBuilder.setValue(it, null) }
            parsed.otpId?.let { datasetBuilder.setValue(it, null) }
            datasetBuilder.setAuthentication(pendingIntent.intentSender)
            responseBuilder.addDataset(datasetBuilder.build())
        }

        val saveIds = listOfNotNull(parsed.usernameId, parsed.passwordId).toTypedArray()
        if (saveIds.isNotEmpty()) {
            responseBuilder.setSaveInfo(
                SaveInfo.Builder(
                    SaveInfo.SAVE_DATA_TYPE_PASSWORD or SaveInfo.SAVE_DATA_TYPE_USERNAME,
                    saveIds,
                ).build(),
            )
        }

        callback.onSuccess(responseBuilder.build())
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        val structure = request.fillContexts.lastOrNull()?.structure
        if (structure == null) {
            callback.onSuccess()
            return
        }

        val parsed = ParsedFields(packageName = structure.activityComponent?.packageName)
        traverseStructure(structure, parsed)

        val username = parsed.usernameValue.orEmpty()
        val password = parsed.passwordValue.orEmpty()
        if (username.isEmpty() && password.isEmpty()) {
            callback.onSuccess()
            return
        }

        val domain = parsed.webDomain
        val title = domain ?: parsed.packageName ?: "Saved Login"
        AutofillCryptoStore.stagePendingSave(
            context = this,
            title = title,
            username = username,
            password = password,
            url = domain?.let { "https://$it" },
            packageName = parsed.packageName,
        )
        callback.onSuccess()
    }

    private fun traverseStructure(structure: AssistStructure, out: ParsedFields) {
        for (i in 0 until structure.windowNodeCount) {
            traverseNode(structure.getWindowNodeAt(i).rootViewNode, out)
        }
    }

    private fun traverseNode(node: AssistStructure.ViewNode?, out: ParsedFields) {
        if (node == null) return

        node.webDomain?.takeIf { it.isNotBlank() }?.let {
            if (out.webDomain == null) out.webDomain = it
        }
        node.idPackage?.takeIf { it.isNotBlank() && it != "android" }?.let {
            if (out.packageName == null) out.packageName = it
        }

        val autofillId = node.autofillId
        if (autofillId != null && node.autofillType == View.AUTOFILL_TYPE_TEXT) {
            val hints = node.autofillHints?.map { it.lowercase() } ?: emptyList()
            val textHint = listOfNotNull(node.hint, node.idEntry).joinToString(" ").lowercase()
            val htmlType = node.htmlInfo?.attributes
                ?.firstOrNull { it.first.equals("type", ignoreCase = true) }
                ?.second
                ?.lowercase()
            val inputType = node.inputType
            val textValue = node.autofillValue?.takeIf { it.isText }?.textValue?.toString()

            val isPassword = hints.any { it.contains("password") } ||
                htmlType == "password" ||
                isPasswordInputType(inputType) ||
                textHint.contains("password")

            val isOtp = hints.any { it.contains("otp") || it.contains("2fa") } ||
                textHint.contains("otp") ||
                textHint.contains("verification") ||
                textHint.contains("two-factor")

            val isUsername = hints.any { it.contains("username") || it.contains("email") } ||
                htmlType == "email" ||
                isEmailInputType(inputType) ||
                textHint.contains("email") ||
                textHint.contains("user")

            when {
                isPassword -> {
                    if (out.passwordId == null) out.passwordId = autofillId
                    if (!textValue.isNullOrEmpty()) out.passwordValue = textValue
                }
                isOtp -> {
                    if (out.otpId == null) out.otpId = autofillId
                }
                isUsername -> {
                    if (out.usernameId == null) out.usernameId = autofillId
                    if (!textValue.isNullOrEmpty()) out.usernameValue = textValue
                }
            }
        }

        for (i in 0 until node.childCount) {
            traverseNode(node.getChildAt(i), out)
        }
    }

    private fun isPasswordInputType(inputType: Int): Boolean {
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        return variation == InputType.TYPE_TEXT_VARIATION_PASSWORD ||
            variation == InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD ||
            variation == InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD ||
            variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
    }

    private fun isEmailInputType(inputType: Int): Boolean {
        val variation = inputType and InputType.TYPE_MASK_VARIATION
        return variation == InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS ||
            variation == InputType.TYPE_TEXT_VARIATION_WEB_EMAIL_ADDRESS
    }
}
