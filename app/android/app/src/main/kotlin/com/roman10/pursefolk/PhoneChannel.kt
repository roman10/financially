package com.roman10.pursefolk

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** What `phone_device.dart` asks of the phone, and hears from it. */
class PhoneChannel(
    private val context: Context,
    messenger: BinaryMessenger,
    private val chooseFiles: (types: List<String>, MethodChannel.Result) -> Unit,
    private val chooseBackup: (MethodChannel.Result) -> Unit,
    private val saveFile: (path: String, MethodChannel.Result) -> Unit,
) {
    init {
        val channel = MethodChannel(messenger, "pursefolk/phone")
        channel.setMethodCallHandler(::answer)
        SharedFiles.onAdded = { channel.invokeMethod("shared", null) }
    }

    private fun answer(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "folders" -> result.success(
                mapOf(
                    "support" to context.filesDir.path,
                    "unsaved" to context.noBackupFilesDir.path,
                ),
            )
            "deviceName" -> result.success(
                Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
                    ?: Build.MODEL,
            )
            "openSettings" -> {
                val app = Uri.fromParts("package", context.packageName, null)
                context.startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                result.success(null)
            }
            "chooseFiles" -> chooseFiles(call.arguments<List<String>>().orEmpty(), result)
            "chooseBackup" -> chooseBackup(result)
            "saveFile" -> saveFile(call.arguments<String>()!!, result)
            "takeShared" -> result.success(SharedFiles.take().asMap())
            else -> result.notImplemented()
        }
    }
}
