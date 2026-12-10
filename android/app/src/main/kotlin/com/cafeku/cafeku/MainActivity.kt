package com.cafeku.cafeku

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val AVATAR_CHANNEL = "coffi/avatar_picker"
        private const val PICK_IMAGE_REQUEST = 9401
    }

    private var pendingPickerResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AVATAR_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "pickImageBytes") {
                    if (pendingPickerResult != null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    pendingPickerResult = result
                    val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                    startActivityForResult(
                        Intent.createChooser(intent, "Pilih Foto Profil"),
                        PICK_IMAGE_REQUEST
                    )
                } else {
                    result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == PICK_IMAGE_REQUEST) {
            val callback = pendingPickerResult
            pendingPickerResult = null
            if (callback == null) return
            if (resultCode == Activity.RESULT_OK && data?.data != null) {
                try {
                    val bytes = contentResolver.openInputStream(data.data!!)?.use { it.readBytes() }
                    callback.success(bytes)
                } catch (e: Exception) {
                    callback.error("READ_ERROR", e.message, null)
                }
            } else {
                callback.success(null)
            }
        }
    }
}
