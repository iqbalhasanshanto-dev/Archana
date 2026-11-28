package com.arcana.app

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.autofill.AutofillManager
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter MethodChannel (`com.arcana/autofill`) handler for Android Autofill.
 */
class ArcanaAutofillPlugin(
    private val activity: FragmentActivity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val CHANNEL_NAME = "com.arcana/autofill"
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAutofillEnabledBySystem" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val afm = activity.getSystemService(AutofillManager::class.java)
                    result.success(afm?.hasEnabledAutofillServices() == true)
                } else {
                    result.success(false)
                }
            }

            "openSystemAutofillSettings" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val intent = Intent(Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE).apply {
                        data = Uri.parse("package:${activity.packageName}")
                    }
                    try {
                        activity.startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                } else {
                    result.success(false)
                }
            }

            "syncAutofillIndex" -> {
                @Suppress("UNCHECKED_CAST")
                val entries = call.argument<List<Map<String, Any?>>>("entries") ?: emptyList()
                AutofillCryptoStore.syncEntries(activity, entries)
                result.success(null)
            }

            "clearAutofillIndex" -> {
                AutofillCryptoStore.clearAll(activity)
                result.success(null)
            }

            "consumePendingSaves" -> {
                result.success(AutofillCryptoStore.consumePendingSaves(activity))
            }

            else -> result.notImplemented()
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }
}
