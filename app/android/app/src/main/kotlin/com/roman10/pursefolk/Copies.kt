package com.roman10.pursefolk

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.SyncFailedException
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Copies of files that other apps gave this one, which nothing encrypts. The app deletes them as soon as
 * it has read them, but not if it was closed before that.
 */
object Copies {
    /** What was copied, and how many files couldn't be. */
    class Made(val paths: List<String>, val failed: Int) {
        /** As `PhoneDevice` reads it. */
        fun asMap(): Map<String, Any> = mapOf("paths" to paths, "failed" to failed)
    }

    private const val MOST_BYTES = 64L * 1024 * 1024

    /** Of a backup, which has all bank files in it. `backup.dart` makes none that is larger. */
    const val MOST_BACKUP_BYTES = 4L * 1024 * 1024 * 1024
    private val worker = Executors.newSingleThreadExecutor()
    private var isClean = false

    /** Once for each start of the app, because what is copied after that is still wanted. */
    @Synchronized
    fun deleteOld(context: Context) {
        if (isClean) return
        isClean = true
        folder(context).deleteRecursively()
    }

    /** Calls [onDone] on another thread. The right to read [uris] has to last until then. */
    fun make(
        context: Context,
        uris: List<Uri>,
        mostBytes: Long = MOST_BYTES,
        onDone: (Made) -> Unit,
    ) = worker.execute {
        val paths = uris.mapNotNull { uri -> copy(context, uri, mostBytes) }
        onDone(Made(paths, uris.size - paths.size))
    }

    /**
     * Writes the file at [path] into the document [uri], and calls [onDone] on another thread with whether
     * it is all there. If not, the document is deleted, because half a backup would look like one.
     */
    fun save(context: Context, path: String, uri: Uri, onDone: (Boolean) -> Unit) = worker.execute {
        var hasBegun = false
        val isSaved = try {
            context.contentResolver.openFileDescriptor(uri, "wt").use { to ->
                if (to == null) throw IOException("Nothing to write to")
                hasBegun = true
                val into = FileOutputStream(to.fileDescriptor)
                File(path).inputStream().use { it.copyTo(into) }
                try {
                    to.fileDescriptor.sync()
                } catch (_: SyncFailedException) {
                    // An app that sends it on over the network can give a pipe, which has no disk.
                }
            }
            true
        } catch (_: Exception) {
            // The other app decides what goes wrong here, so it can be anything.
            if (hasBegun) delete(context, uri) else deleteIfEmpty(context, uri)
            false
        }
        onDone(isSaved)
    }

    /** For a new document that nothing was written to. The person may have chosen one that was there. */
    fun deleteIfEmpty(context: Context, uri: Uri) {
        try {
            val columns = arrayOf(OpenableColumns.SIZE)
            val isEmpty = context.contentResolver.query(uri, columns, null, null, null)?.use {
                it.moveToFirst() && !it.isNull(0) && it.getLong(0) == 0L
            }
            if (isEmpty == true) delete(context, uri)
        } catch (_: Exception) {
            // As below.
        }
    }

    private fun delete(context: Context, uri: Uri) {
        try {
            DocumentsContract.deleteDocument(context.contentResolver, uri)
        } catch (_: Exception) {
            // Not every app lets others delete.
        }
    }

    private fun folder(context: Context) = File(context.cacheDir, "bank-files")

    /** Null if it can't be read. Each is in a folder of its own, because two can have the same name. */
    private fun copy(context: Context, uri: Uri, mostBytes: Long): String? {
        // Any other kind could name a file of this app itself, such as the ledger.
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        if (uri.authority.orEmpty().startsWith(context.packageName)) return null
        val folder = File(folder(context), UUID.randomUUID().toString())
        return try {
            val file = File(folder, nameOf(context, uri))
            if (!folder.mkdirs()) throw IOException("No folder for a copy")
            context.contentResolver.openInputStream(uri).use { from ->
                if (from == null) throw IOException("Nothing to read")
                file.outputStream().use { to ->
                    val buffer = ByteArray(64 * 1024)
                    var size = 0L
                    while (true) {
                        val count = from.read(buffer)
                        if (count < 0) break
                        size += count
                        if (size > mostBytes) throw IOException("Too large")
                        to.write(buffer, 0, count)
                    }
                }
            }
            file.path
        } catch (_: Exception) {
            // The other app decides what goes wrong here, so it can be anything.
            folder.deleteRecursively()
            null
        }
    }

    private fun nameOf(context: Context, uri: Uri): String {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        val said = context.contentResolver.query(uri, columns, null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0)) it.getString(0) else null
        }
        // It mustn't lead out of the folder.
        val name = said?.substringAfterLast('/')?.takeLast(120)
        return if (name.isNullOrBlank() || name == "." || name == "..") "file" else name
    }
}
