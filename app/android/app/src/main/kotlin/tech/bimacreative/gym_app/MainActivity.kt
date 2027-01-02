package tech.bimacreative.gym_app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val kesehatan by lazy { Kesehatan(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        fromHealthConnect(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        fromHealthConnect(intent)
    }

    /** Health Connect membuka aplikasi untuk menampilkan cara data kesehatan dipakai. */
    private fun fromHealthConnect(i: Intent?) {
        if (i?.action == Kesehatan.RATIONALE || i?.action == Intent.ACTION_VIEW_PERMISSION_USAGE) kesehatan.privacy = true
    }

    @Deprecated("Layar izin Health Connect memakai startActivityForResult karena FlutterActivity bukan ComponentActivity.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (!kesehatan.onResult(requestCode, resultCode, data)) super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        kesehatan.close()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gym/kesehatan").setMethodCallHandler(kesehatan::handle)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gym/bagikan").setMethodCallHandler { call, result ->
            if (call.method != "teks") return@setMethodCallHandler result.notImplemented()
            val kirim = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.arguments as String)
            startActivity(Intent.createChooser(kirim, null))
            result.success(null)
        }
        // Hanya alamat https, misalnya wa.me untuk menghubungi member.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "gym/tautan").setMethodCallHandler { call, result ->
            if (call.method != "buka") return@setMethodCallHandler result.notImplemented()
            val alamat = Uri.parse(call.arguments as String)
            if (alamat.scheme != "https") return@setMethodCallHandler result.success(false)
            try {
                startActivity(Intent(Intent.ACTION_VIEW, alamat))
                result.success(true)
            } catch (e: ActivityNotFoundException) {
                result.success(false)
            }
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
