package org.neuroscale.neuroscale

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var content: ByteArray? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "neuroscale/files").setMethodCallHandler { call, result ->
            if (pending != null) {
                result.error("busy", "File picker busy", null)
                return@setMethodCallHandler
            }
            val save = call.method == "save"
            if (!save && call.method != "open") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val picker = Intent(if (save) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
            picker.type = if (save) call.argument<String>("mime") ?: "application/json" else "*/*"
            if (save) picker.putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
            pending = result
            content = if (save) call.argument<ByteArray>("bytes") else null
            try {
                startActivityForResult(picker, 8112)
            } catch (_: Exception) {
                pending = null
                content = null
                result.error("picker","Cannot open picker",null)
            }
        }
    }

    @Deprecated("Flutter activity result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 8112) {
            super.onActivityResult(requestCode,resultCode,data)
            return
        }
        val result = pending ?: return
        val uri = data?.data
        val bytes = content
        content = null
        if (resultCode != Activity.RESULT_OK || uri == null) {
            pending = null
            result.success(null)
            return
        }
        Thread {
            try {
                require(uri.scheme == "content")
                val value: Any = if (bytes != null) {
                    requireNotNull(contentResolver.openOutputStream(uri,"wt")).use { it.write(bytes) }
                    true
                } else {
                    requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                        val buffer = ByteArray(8192)
                        val output = ByteArrayOutputStream()
                        while (true) {
                            val size = input.read(buffer)
                            if (size < 0) break
                            require(output.size() + size <= 524288)
                            output.write(buffer,0,size)
                        }
                        output.toByteArray()
                    }
                }
                runOnUiThread { pending = null; result.success(value) }
            } catch (_: Exception) {
                runOnUiThread { pending = null; result.error("io","File unavailable or too large",null) }
            }
        }.start()
    }
}
