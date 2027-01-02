package dev.pocketd.app

import android.content.Intent

/** Launch extras are for debug builds. A release build ignores every one of them. */
object DebugLaunch {
    fun apply(graph: AppGraph, intent: Intent): String? = null
}
