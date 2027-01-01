package com.roman10.pursefolk

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.annotation.ChecksSdkIntAtLeast
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** A `FragmentActivity`, because `local_auth` asks who it is with one. */
class MainActivity : FlutterFragmentActivity() {
    /** Who waits for the files that the person chooses. */
    private var choosing: MethodChannel.Result? = null

    /** The same for a backup, and for where a file goes. */
    private var choosingBackup: MethodChannel.Result? = null
    private var saving: Pair<String, MethodChannel.Result>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        Copies.deleteOld(this)
        super.onCreate(savedInstanceState)
        // The list of open apps shows an empty page instead. A screenshot that the person makes still works.
        if (hasRecentsSwitch) setRecentsScreenshotEnabled(false)
    }

    // Older phones only have a flag that forbids screenshots too, so it is there just while the app is left.
    override fun onPause() {
        if (!hasRecentsSwitch) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (!hasRecentsSwitch) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    @get:ChecksSdkIntAtLeast(api = Build.VERSION_CODES.TIRAMISU)
    private val hasRecentsSwitch get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PhoneChannel(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
            ::chooseFiles,
            ::chooseBackup,
            ::saveFile,
        )
    }

    private fun chooseFiles(types: List<String>, result: MethodChannel.Result) {
        choosing?.success(Copies.Made(emptyList(), 0).asMap())
        choosing = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
        @Suppress("DEPRECATION")
        startActivityForResult(intent, CHOOSE_FILES)
    }

    /** Any kind of file, because each app says something else about one that it doesn't know. */
    private fun chooseBackup(result: MethodChannel.Result) {
        choosingBackup?.success(Copies.Made(emptyList(), 0).asMap())
        choosingBackup = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
        @Suppress("DEPRECATION")
        startActivityForResult(intent, CHOOSE_BACKUP)
    }

    private fun saveFile(path: String, result: MethodChannel.Result) {
        saving?.second?.success(false)
        saving = path to result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("application/octet-stream")
            .putExtra(Intent.EXTRA_TITLE, File(path).name)
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, SAVE_FILE)
        } catch (e: ActivityNotFoundException) {
            saving = null
            result.error("saveFile", e.message, null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) = when (requestCode) {
        CHOOSE_FILES -> onFiles(resultCode, data)
        CHOOSE_BACKUP -> onBackup(data?.data.takeIf { resultCode == RESULT_OK })
        SAVE_FILE -> onPlace(data?.data.takeIf { resultCode == RESULT_OK })
        else -> {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    private fun onBackup(chosen: Uri?) {
        // Nobody waits any more if Android closed the app behind the page. It asks from the start then.
        val result = choosingBackup ?: return
        choosingBackup = null
        Copies.make(applicationContext, listOfNotNull(chosen), Copies.MOST_BACKUP_BYTES) { made ->
            runOnUiThread { result.success(made.asMap()) }
        }
    }

    private fun onPlace(chosen: Uri?) {
        val (path, result) = saving ?: run {
            // The same here, and what was to be saved is gone.
            chosen?.let { Copies.deleteIfEmpty(applicationContext, it) }
            return
        }
        saving = null
        if (chosen == null) return result.success(false)
        Copies.save(applicationContext, path, chosen) { isSaved ->
            runOnUiThread {
                if (isSaved) result.success(true) else result.error("saveFile", "Not all of it was written", null)
            }
        }
    }

    private fun onFiles(resultCode: Int, data: Intent?) {
        val result = choosing
        choosing = null
        val several = data?.clipData?.let { clip -> List(clip.itemCount) { clip.getItemAt(it).uri } }
        val chosen: List<Uri> = if (resultCode == RESULT_OK) several ?: listOfNotNull(data?.data) else emptyList()
        if (chosen.isEmpty() && result == null) return
        Copies.make(applicationContext, chosen) { made ->
            runOnUiThread {
                // Nobody waits any more if Android closed the app behind the page for choosing files.
                if (result == null) SharedFiles.add(made) else result.success(made.asMap())
            }
        }
    }

    private companion object {
        const val CHOOSE_FILES = 7301
        const val CHOOSE_BACKUP = 7302
        const val SAVE_FILE = 7303
    }
}
