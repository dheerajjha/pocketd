package dev.pocketd.app.ui

import androidx.activity.compose.LocalActivity
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import dev.pocketd.app.AppGraph
import dev.pocketd.app.domain.track.Event
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

/** Every page, by the name a link, a notification and a debug launch use for it. */
object Route {
    const val INTRO = "intro"; const val TODAY = "today"; const val DAY = "day"; const val REMINDERS = "reminders"; const val SLEEP = "sleep"; const val ACTIVITY = "activity"
    const val ASK = "ask"; const val HISTORY = "history"; const val ROUTINES = "routines"; const val YOU = "you"; const val BRAIN = "you/brain"; const val MORE_BRAINS = "you/brains"; const val SEARCH = "you/search"
    const val TECHNICAL = "you/technical"; const val DEVICES = "you/devices"; const val REQUESTS = "you/requests"; const val SERVER = "you/server"; const val INSTRUCTIONS = "you/instructions"
    const val PRIVACY = "you/privacy"; const val PRIVACY_DETAILS = "you/details"; const val DIAGNOSTICS = "you/diagnostics"; const val ABOUT = "you/about"
    fun routine(id: String) = "routine/$id"
    fun edit(id: String) = "edit/$id"
    const val NEW = "new"
    const val DESK = "desk"

    private val fixed = setOf(TODAY, DAY, REMINDERS, SLEEP, ACTIVITY, ASK, HISTORY, ROUTINES, YOU, BRAIN, MORE_BRAINS, SEARCH, TECHNICAL, DEVICES, REQUESTS, SERVER, INSTRUCTIONS, PRIVACY, PRIVACY_DETAILS, DIAGNOSTICS, ABOUT)
    fun isKnown(route: String) = route in fixed || route.matches(Regex("routine/[a-zA-Z0-9_-]{1,100}"))

    /** What usage data calls a page. A page it has no name for isn't reported. */
    fun screen(route: String?): Event.Screen? = when (route) {
        INTRO -> Event.Screen.ONBOARDING; TODAY -> Event.Screen.TODAY; DAY -> Event.Screen.DAY; REMINDERS -> Event.Screen.REMINDERS; SLEEP -> Event.Screen.SLEEP; ACTIVITY -> Event.Screen.ACTIVITY; ASK -> Event.Screen.ASK
        ROUTINES -> Event.Screen.ROUTINES; YOU -> Event.Screen.YOU; BRAIN -> Event.Screen.BRAIN; MORE_BRAINS -> Event.Screen.ADD_BRAIN; TECHNICAL -> Event.Screen.BRAIN_ADVANCED; DEVICES -> Event.Screen.DEVICES; DESK -> Event.Screen.DESK_MODE; SERVER -> Event.Screen.SETTINGS
        INSTRUCTIONS -> Event.Screen.INSTRUCTIONS; PRIVACY -> Event.Screen.PRIVACY; PRIVACY_DETAILS -> Event.Screen.PRIVACY_DETAILS; DIAGNOSTICS -> Event.Screen.DIAGNOSTICS; "routine/{id}" -> Event.Screen.ROUTINE_RESULT; else -> null
    }
}

val LocalGraph = staticCompositionLocalOf<AppGraph> { error("no graph") }
val LocalNav = staticCompositionLocalOf<Nav> { error("no navigation") }
val LocalToast = staticCompositionLocalOf<Toast> { error("no snackbars") }

class Nav(private val controller: NavHostController) {
    fun go(route: String) = controller.navigate(route) { launchSingleTop = true }
    fun back() { if (!controller.popBackStack()) go(Route.TODAY) }
    fun home() = controller.navigate(Route.TODAY) { popUpTo(0) { inclusive = true }; launchSingleTop = true }
    /** Somebody arriving from outside goes back to Today, as if they had walked there. */
    fun arrive(route: String) {
        home()
        if (route.startsWith("you/")) go(Route.YOU)
        if (route.startsWith("routine/")) go(Route.ROUTINES)
        if (route == Route.HISTORY) go(Route.ASK)
        if (route != Route.TODAY) go(route)
    }
}

/** What just happened, for a moment, with a way back where there is one. */
class Toast(private val host: SnackbarHostState, private val scope: CoroutineScope) {
    private var job: Job? = null
    fun show(text: String, action: String? = null, onAction: () -> Unit = {}) {
        job?.cancel()
        job = scope.launch { if (host.showSnackbar(text, action, duration = if (action == null) SnackbarDuration.Short else SnackbarDuration.Long) == SnackbarResult.ActionPerformed) onAction() }
    }
}

@Composable
fun App(graph: AppGraph, requested: MutableStateFlow<String?>, shared: MutableStateFlow<Pair<String, String>?>) {
    val controller = rememberNavController()
    val nav = remember(controller) { Nav(controller) }
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val toast = remember { Toast(snackbar, scope) }
    val resources = androidx.compose.ui.platform.LocalResources.current
    LaunchedEffect(graph, resources) { graph.chats.problems.collect { toast.show(resources.getString(it)) } }
    val introDone by graph.prefs.introDone.flow.collectAsStateWithLifecycle()
    val start = remember { if (graph.prefs.introDone.value) Route.TODAY else Route.INTRO }
    val direction = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1

    graph.track.isDark = Pd.colors.isDark
    graph.track.fontScale = LocalDensity.current.fontScale

    CompositionLocalProvider(LocalGraph provides graph, LocalNav provides nav, LocalToast provides toast, LocalSnackbar provides snackbar) {
        ConnectHost {
            ProHost(LocalActivity.current) {
                NavHost(
                    controller, start, Modifier.fillMaxSize().background(Pd.colors.canvas),
                    enterTransition = { slideInHorizontally(spring(.89f, 460f)) { direction * it / 5 } + fadeIn(spring(stiffness = 520f)) }, exitTransition = { fadeOut(spring(stiffness = 700f)) },
                    popEnterTransition = { fadeIn(spring(stiffness = 540f)) }, popExitTransition = { slideOutHorizontally(spring(.95f, 500f)) { direction * it / 6 } + fadeOut(spring(stiffness = 650f)) },
                ) {
                    composable(Route.INTRO, enterTransition = { EnterTransition.None }, exitTransition = { ExitTransition.None }) { IntroScreen { requested.value != null } }
                    composable(Route.TODAY) { TodayScreen() }
                    composable(Route.DAY) { DayPage() }
                    composable(Route.REMINDERS) { RemindersPage() }
                    composable(Route.SLEEP) { SleepPage() }
                    composable(Route.ACTIVITY) { ActivityPage() }
                    composable(Route.ASK) { AskScreen() }
                    composable(Route.HISTORY) { HistoryPage() }
                    composable(Route.ROUTINES) { RoutinesPage() }
                    composable("routine/{id}") { RoutineResultPage(it.arguments?.getString("id").orEmpty()) }
                    composable("edit/{id}") { RoutineEditor(it.arguments?.getString("id").orEmpty()) }
                    composable(Route.YOU) { YouPage() }
                    composable(Route.BRAIN) { BrainPage() }
                    composable(Route.MORE_BRAINS) { MoreBrainsPage() }
                    composable(Route.SEARCH) { SearchPage() }
                    composable(Route.TECHNICAL) { TechnicalPage() }
                    composable(Route.DEVICES) { DevicesPage() }
                    composable(Route.DESK) { DeskPage() }
                    composable(Route.REQUESTS) { RequestsPage() }
                    composable(Route.SERVER) { ServerSettingsPage() }
                    composable(Route.INSTRUCTIONS) { InstructionsPage() }
                    composable(Route.PRIVACY) { PrivacyPage() }
                    composable(Route.PRIVACY_DETAILS) { PrivacyDetailsPage() }
                    composable(Route.DIAGNOSTICS) { DiagnosticsPage() }
                    composable(Route.ABOUT) { AboutPage() }
                }
            }
        }
    }

    val entry by controller.currentBackStackEntryAsState()
    LaunchedEffect(entry?.destination?.route) { Route.screen(entry?.destination?.route)?.let { graph.track.record(Event.screenViewed(it)) } }

    // A link waits for the first run to be over, and is then obeyed once.
    val wanted by requested.collectAsStateWithLifecycle()
    val supplied by shared.collectAsStateWithLifecycle()
    LaunchedEffect(wanted, supplied, introDone, entry != null) {
        val route = wanted ?: return@LaunchedEffect
        if (!introDone || entry == null) return@LaunchedEffect
        if (route == Route.ASK) {
            val share = supplied
            if (share != null) graph.chats.phase.first { it == dev.pocketd.app.state.Chats.Phase.Idle }
            val target = if (share == null) dev.pocketd.app.domain.chat.Entry.Main else dev.pocketd.app.domain.chat.Entry.Shortcut(share.first)
            if (!graph.chats.open(target, share?.second)) { requested.value = null; return@LaunchedEffect }
            shared.value = null
        }
        requested.value = null
        nav.arrive(route)
    }
}
