package com.roman10.pursefolk

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.core.content.IntentCompat

/**
 * What another app shares comes here, and shows nothing. Shared with [MainActivity] itself, a second one
 * would run within the other app, with the same ledger open twice.
 */
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Copies.deleteOld(this)
        val uris = urisOf(intent)
        if (uris.isEmpty()) return finish()
        // The other app lets this one read the files for as long as this is open.
        Copies.make(applicationContext, uris) { made ->
            runOnUiThread {
                SharedFiles.add(made)
                packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
                finish()
            }
        }
    }

    private fun urisOf(intent: Intent): List<Uri> {
        val stream = Intent.EXTRA_STREAM
        return when (intent.action) {
            Intent.ACTION_SEND ->
                listOfNotNull(IntentCompat.getParcelableExtra(intent, stream, Uri::class.java))
            Intent.ACTION_SEND_MULTIPLE ->
                IntentCompat.getParcelableArrayListExtra(intent, stream, Uri::class.java).orEmpty()
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            else -> emptyList()
        }
    }
}
