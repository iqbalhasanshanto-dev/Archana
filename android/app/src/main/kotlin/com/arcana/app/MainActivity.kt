package com.arcana.app

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private var securityPlugin: ArcanaSecurityPlugin? = null
    private var autofillPlugin: ArcanaAutofillPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        securityPlugin = ArcanaSecurityPlugin(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
        autofillPlugin = ArcanaAutofillPlugin(
            activity = this,
            messenger = flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun onDestroy() {
        securityPlugin?.dispose()
        securityPlugin = null
        autofillPlugin?.dispose()
        autofillPlugin = null
        super.onDestroy()
    }
}
