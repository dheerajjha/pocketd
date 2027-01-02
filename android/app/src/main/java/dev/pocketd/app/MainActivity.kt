package dev.pocketd.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.ui.App
import dev.pocketd.app.ui.PocketdTheme
import dev.pocketd.app.ui.Route
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    /** Where something outside the app asked to go: a notification, a widget, a shortcut or a link. */
    private val requested = MutableStateFlow<String?>(null)
    private val shared = MutableStateFlow<Pair<String, String>?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        // A rotation brings the same intent back, and it has already been obeyed.
        if (savedInstanceState == null) requested.value = DebugLaunch.apply(graph, intent) ?: route(intent)
        else {
            requested.value = savedInstanceState.getString("destination")
            savedInstanceState.getString("shareId")?.let { id -> shared.value = id to savedInstanceState.getString("shareText").orEmpty() }
        }
        setContent { PocketdTheme { App(graph, requested, shared) } }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putString("destination", requested.value)
        shared.value?.let { (id, text) -> outState.putString("shareId", id); outState.putString("shareText", text) }
        super.onSaveInstanceState(outState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        shared.value = null
        requested.value = route(intent)
    }

    override fun onPause() {
        graph.chats.checkpoint()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        // Any permission can have been changed in Settings while Pocketd was out of sight.
        graph.serving.refreshPermission()
        graph.routines.refreshLanguage()
        graph.scope.launch { graph.today.refresh() }
    }

    private fun route(intent: Intent): String? = when (intent.action) {
        // Text from outside is never a submitted turn. Give each share its own editable draft.
        Intent.ACTION_SEND -> intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.takeIf { it.isNotBlank() && intent.type == "text/plain" }?.let {
            shared.value = java.util.UUID.randomUUID().toString() to it.take(dev.pocketd.app.state.Chats.MAX_QUESTION)
            Route.ASK
        }
        Intent.ACTION_VIEW -> intent.data?.takeIf { it.scheme == "pocketd" }?.let { link -> (listOfNotNull(link.host) + link.pathSegments).joinToString("/").takeIf(Route::isKnown) }?.also { graph.track.record(Event.featureUsed(if (it.startsWith("routine/")) "routine_notification" else "deep_link", "link")) }
        "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE", Intent.ACTION_VIEW_PERMISSION_USAGE -> Route.PRIVACY
        else -> null
    }
}
