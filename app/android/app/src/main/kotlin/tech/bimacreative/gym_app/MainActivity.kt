package tech.bimacreative.gym_app

import android.content.Intent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gym/bagikan").setMethodCallHandler { call, result ->
            if (call.method != "teks") return@setMethodCallHandler result.notImplemented()
            val kirim = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.arguments as String)
            startActivity(Intent.createChooser(kirim, null))
            result.success(null)
        }
        // Layar foto badan tidak bisa di-screenshot dan tidak tampak di daftar aplikasi terakhir.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gym/layar").setMethodCallHandler { call, result ->
            if (call.method != "rahasia") return@setMethodCallHandler result.notImplemented()
            val flag = WindowManager.LayoutParams.FLAG_SECURE
            if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
            result.success(null)
        }
    }
}
