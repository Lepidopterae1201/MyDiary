package dev.lepidopterae.my_diary

import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity : exigée par local_auth.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Verrou actif : rien dans les applis récentes ni les captures.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mydiary/fenetre")
            .setMethodCallHandler { call, result ->
                if (call.method != "secure") return@setMethodCallHandler result.notImplemented()
                val flag = WindowManager.LayoutParams.FLAG_SECURE
                if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            }
    }
}
