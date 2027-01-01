package com.roman10.pursefolk

/** What was shared and not yet taken by the app, which may still be starting. Only for the main thread. */
object SharedFiles {
    private val waiting = mutableListOf<Copies.Made>()

    /** Called when there is something to take. */
    var onAdded: (() -> Unit)? = null

    fun add(made: Copies.Made) {
        waiting.add(made)
        onAdded?.invoke()
    }

    fun take(): Copies.Made {
        val all = Copies.Made(waiting.flatMap { it.paths }, waiting.sumOf { it.failed })
        waiting.clear()
        return all
    }
}
