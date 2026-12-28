// Android 桥接设备密钥、应用更新与文件交换。文件选择返回值须交回发起请求的 Dart 调用。
package org.neuroscale.neuroscale

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterFragmentActivity() {
    private var limit = 524288
    private var pending: MethodChannel.Result? = null
    private var content: ByteArray? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "neuroscale/key").setMethodCallHandler { call, result ->
            Thread {
                try {
                    val bytes = DeviceKey.transform(call.method, call.arguments as ByteArray)
                    runOnUiThread { result.success(bytes) }
                } catch (_: Exception) {
                    runOnUiThread { result.error("DEVICE_KEY", "无法访问设备密钥", null) }
                }
            }.start()
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "neuroscale/update").setMethodCallHandler { call, result ->
            when (call.method) {
                "build" -> result.success(packageManager.getPackageInfo(packageName, 0).longVersionCode)
                "patch" -> {
                    val size = call.argument<Int>("size")!!
                    val dir = java.io.File(cacheDir, "updates")
                    Thread {
                        try {
                            Delta.apply(java.io.File(applicationInfo.sourceDir),
                                java.io.File(dir, "patch.nsd"), java.io.File(dir, "merged.tmp"), size)
                            runOnUiThread { result.success(true) }
                        } catch (_: Exception) {
                            runOnUiThread { result.error("patch", "Cannot apply patch", null) }
                        }
                    }.start()
                }
                "install" -> {
                    val code = call.argument<Number>("code")!!.toLong()
                    val version = call.argument<String>("version")!!
                    val apk = java.io.File(cacheDir, "updates/update.apk")
                    Thread {
                        try {
                            // 下载摘要与安装资格分开验证，交给系统前还要与本机应用核对。
                            val flags = android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES
                            val current = packageManager.getPackageInfo(packageName, flags)
                            val next = requireNotNull(packageManager.getPackageArchiveInfo(apk.absolutePath, flags))
                            require(next.packageName == packageName && next.versionName == version)
                            require(next.longVersionCode == code && code > current.longVersionCode)
                            val signer = requireNotNull(current.signingInfo).apkContentsSigners.single()
                            require(requireNotNull(next.signingInfo).apkContentsSigners.single() == signer)
                            runOnUiThread {
                                try {
                                    if (!packageManager.canRequestPackageInstalls()) {
                                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                            android.net.Uri.parse("package:$packageName")))
                                        result.success(false)
                                    } else {
                                        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.scales", apk)
                                        startActivity(Intent(Intent.ACTION_VIEW)
                                            .setDataAndType(uri, "application/vnd.android.package-archive")
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                                        result.success(true)
                                    }
                                } catch (_: Exception) {
                                    result.error("installer", "Installer unavailable", null)
                                }
                            }
                        } catch (_: Exception) {
                            result.error("invalid", "Package verification failed", null)
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(engine.dartExecutor.binaryMessenger, "neuroscale/files").setMethodCallHandler { call, result ->
            if (pending != null) {
                result.error("busy", "File picker busy", null)
                return@setMethodCallHandler
            }
            if(call.method=="share") {
                try {
                    val dir=java.io.File(cacheDir,"share").apply { mkdirs() }
                    val file=java.io.File(dir,java.io.File(call.argument<String>("name")!!).name)
                    file.writeBytes(call.argument<ByteArray>("bytes")!!)
                    val uri=androidx.core.content.FileProvider.getUriForFile(this,"$packageName.scales",file)
                    val send=Intent(Intent.ACTION_SEND).setType("application/json").putExtra(Intent.EXTRA_STREAM,uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    startActivity(Intent.createChooser(send,null))
                    result.success(true)
                } catch(_:Exception) { result.error("share","Cannot share",null) }
                return@setMethodCallHandler
            }
            if (call.method == "seal" || call.method == "unseal") {
                val password = call.argument<String>("password")!!.toCharArray()
                val input = call.argument<ByteArray>("bytes")!!
                Thread {
                    try {
                        val output = Vault.convert(call.method == "seal",password,input)
                        runOnUiThread { result.success(output) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("backup","Invalid backup",null) }
                    } finally { password.fill('\u0000') }
                }.start()
                return@setMethodCallHandler
            }
            limit = if(call.method=="openBackup") 33554432 else 524288
            val save = call.method == "save"
            if (!save && call.method != "open" && call.method != "openBackup") {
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
                            require(output.size() + size <= limit)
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
