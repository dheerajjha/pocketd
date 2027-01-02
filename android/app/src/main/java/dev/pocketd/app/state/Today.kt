package dev.pocketd.app.state

import android.Manifest
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import dev.pocketd.app.AppGraph
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.data.HealthSource
import dev.pocketd.app.domain.brain.BrainStatus
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.Brief
import dev.pocketd.app.domain.day.BriefPrompt
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.DayEvent
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.Ranges
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.Snapshot
import dev.pocketd.app.domain.day.Usual
import dev.pocketd.app.domain.inference.GenerationOptions
import dev.pocketd.app.domain.inference.GenerationRequest
import dev.pocketd.app.domain.inference.RequestOrigin
import dev.pocketd.app.domain.inference.complete
import dev.pocketd.app.domain.server.WireJson
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.server.ServerState
import dev.pocketd.app.widget.Widgets
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.encodeToString
import java.io.File
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.WeekFields
import java.util.Locale

/** The day, read once for every screen that shows it, and the few sentences that sum it up. */
class Today(private val graph: AppGraph) {
    /** Somebody's day in plain text, so it stays out of backups and in the app's own storage. */
    private val file = File(graph.app.noBackupFilesDir, "today.json")
    private val briefFile = File(graph.app.noBackupFilesDir, "brief.json")

    private val _snapshot = MutableStateFlow(read<Snapshot>(file) ?: Snapshot())
    val snapshot: StateFlow<Snapshot> = _snapshot.asStateFlow()
    /** The last one a brain wrote. [briefText] decides whether it is still true. */
    private val _written = MutableStateFlow(read<Brief>(briefFile))
    val written: StateFlow<Brief?> = _written.asStateFlow()
    private val _isWriting = MutableStateFlow(false)
    val isWriting: StateFlow<Boolean> = _isWriting.asStateFlow()
    /** False until the first read of this run, so a tile can say it is reading rather than show yesterday. */
    private val _isRead = MutableStateFlow(false)
    val isRead: StateFlow<Boolean> = _isRead.asStateFlow()

    private inline fun <reified T> read(file: File): T? = runCatching { WireJson.decodeFromString<T>(file.readText()) }.getOrNull()

    val weekStart: DayOfWeek get() = WeekFields.of(graph.words.locale).firstDayOfWeek

    init {
        // Another app, or a sync, can change the calendar while the day is on screen.
        if (graph.calendar.isGranted) watchCalendar()
    }

    private var watching = false
    private var pending: Job? = null

    private fun watchCalendar() {
        if (watching) return
        watching = runCatching {
            graph.app.contentResolver.registerContentObserver(CalendarContract.CONTENT_URI, true, object : ContentObserver(Handler(Looper.getMainLooper())) { override fun onChange(self: Boolean) = soon() })
        }.isSuccess
    }

    /** One read for a burst of changes, which is how a sync arrives. */
    private fun soon() { pending?.cancel(); pending = graph.scope.launch { delay(700); refresh() } }

    fun reminderChanged() { graph.scope.launch { refresh() } }

    // What may be read

    fun access(source: Source, healthGranted: Set<String>): Access = when (source) {
        Source.CALENDAR -> if (!graph.prefs.calendarOn.value) Access.OFF else if (graph.calendar.isGranted) Access.CONNECTED else Access.REFUSED
        Source.REMINDERS -> if (graph.prefs.remindersUsed.value) Access.CONNECTED else Access.OFF
        Source.HEALTH -> when { graph.health.availability == HealthSource.Availability.NONE -> Access.UNAVAILABLE; !graph.prefs.healthOn.value -> Access.OFF; healthGranted.isEmpty() -> Access.REFUSED; else -> Access.CONNECTED }
    }

    suspend fun access(source: Source) = access(source, if (source == Source.HEALTH) graph.health.granted() else emptySet())

    /** The same for one question. Sleep and steps are granted apart, and "no sleep recorded" is a lie about sleep nobody let in. */
    suspend fun access(read: Read): Access = when (read) {
        is Read.Calendar -> access(Source.CALENDAR)
        is Read.Reminders -> Access.CONNECTED
        is Read.Health -> {
            val granted = graph.health.granted()
            access(Source.HEALTH, granted).let { if (it.isReadable && graph.health.permission(read.focus) !in granted) Access.REFUSED else it }
        }
    }

    /** After the system has asked. Switched on even when refused, so the screen can say what is off and where to change it. */
    fun answered(source: Source, granted: Boolean, from: String) {
        val permission = when (source) { Source.CALENDAR -> "calendar"; Source.HEALTH -> "health"; Source.REMINDERS -> return }
        graph.track.record(Event.permissionResult(permission, if (granted) "granted" else "denied"))
        graph.diagnostics.note(What.PERMISSION, "$permission " + if (granted) "allowed" else "refused")
        val setting = if (source == Source.CALENDAR) graph.prefs.calendarOn else graph.prefs.healthOn
        if (granted && !setting.value) graph.track.record(Event.abilityEnabled(permission, from))
        setting.value = true
        if (source == Source.CALENDAR && granted) watchCalendar()
        soon()
    }

    fun disconnect(source: Source) {
        when (source) { Source.CALENDAR -> graph.prefs.calendarOn.value = false; Source.HEALTH -> graph.prefs.healthOn.value = false; Source.REMINDERS -> return }
        graph.track.record(Event.abilityDisabled(source.wire))
        graph.scope.launch { refresh() }
    }

    fun mayReadCalendar() = graph.app.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    // Reading

    private val gate = Mutex()

    /** Reads everything, then has the brain put it in its own words if it can. [manual] is somebody pulling the page down. */
    suspend fun refresh(manual: Boolean = false) {
        val clock = graph.clock()
        val fresh = gate.withLock { take(clock).also { new -> _snapshot.value = new; _isRead.value = true; runCatching { file.writeText(WireJson.encodeToString(new)) } } }
        Widgets.update(graph.app)
        if (graph.isInForeground.value) write(fresh, manual)
    }

    /** The day as it is now, without touching what is on screen. A routine running in the background uses this too. */
    suspend fun take(clock: Clock): Snapshot {
        val granted = graph.health.granted()
        val calendar = access(Source.CALENDAR, granted)
        val reminders = access(Source.REMINDERS, granted)
        val health = access(Source.HEALTH, granted)
        val body = if (health.isReadable) body(clock, granted) else Body()
        return Snapshot(
            clock.now, calendar, reminders, health,
            events = if (calendar.isReadable) graph.calendar.events(clock.startOf(clock.today), clock.startOf(clock.today.plusDays(2))) else emptyList(),
            due = if (reminders.isReadable) graph.reminders.openNow().filter { it.due != null } else emptyList(),
            sleptMinutes = body.nights[clock.today], usualSleepMinutes = Usual.sleep(body.nights.filterKeys { it < clock.today }.values.toList()),
            steps = body.days[clock.today]?.sum(), usualSteps = Usual.steps(body.days.filterKeys { it < clock.today }.values.map { it.sum() }), usualStepsByNow = Usual.stepsByNow(body.days, clock.local),
        )
    }

    private class Body(val nights: Map<LocalDate, Int> = emptyMap(), val days: Map<LocalDate, IntArray> = emptyMap())

    /** Sleep and steps are separate permissions, so refusing one leaves the other. */
    private suspend fun body(clock: Clock, granted: Set<String>) = Body(
        if (graph.health.permission(HealthFocus.SLEEP) in granted) nights(clock) else emptyMap(),
        if (graph.health.permission(HealthFocus.STEPS) in granted) steps(clock) else emptyMap(),
    )

    private suspend fun nights(clock: Clock) = runCatching { graph.health.nights(clock.today, HISTORY_DAYS, clock.zone) }
        .getOrElse { if (it is CancellationException) throw it else emptyMap() }

    private suspend fun steps(clock: Clock) = runCatching { graph.health.steps(clock.today, HISTORY_DAYS, clock.zone) }
        .getOrElse { if (it is CancellationException) throw it else emptyMap() }

    suspend fun card(read: Read): AnswerCard {
        val clock = graph.clock()
        return when (read) {
            is Read.Calendar -> events(read.range, clock).let { AnswerCard.Events(read.range, it.take(AnswerCard.ROW_LIMIT), it.size) }
            is Read.Reminders -> reminders(read.filter, clock).let { AnswerCard.Reminders(read.filter, it.take(AnswerCard.ROW_LIMIT), it.size) }
            is Read.Health -> when (read.focus) {
                HealthFocus.SLEEP -> nights(clock).let { nights -> AnswerCard.Sleep(nights[clock.today], Usual.sleep(nights.filterKeys { it < clock.today }.values.toList()), week(clock) { nights[it]?.takeIf { n -> n > 0 } }) }
                HealthFocus.STEPS -> steps(clock).let { days -> AnswerCard.Steps(days[clock.today]?.sum(), Usual.steps(days.filterKeys { it < clock.today }.values.map { it.sum() }), week(clock) { days[it]?.sum() }) }
                else -> AnswerCard.Measurement(read.focus, graph.health.samples(read.focus, clock))
            }
        }
    }

    suspend fun events(range: dev.pocketd.app.domain.day.CalendarRange, clock: Clock): List<DayEvent> {
        val (from, to) = Ranges.of(range, clock, weekStart)
        return graph.calendar.events(clock.startOf(from), clock.startOf(to))
    }

    suspend fun reminders(filter: dev.pocketd.app.domain.day.ReminderFilter, clock: Clock): List<DayReminder> =
        graph.reminders.openNow().filter { Ranges.holds(filter, it, clock, weekStart) }.sortedWith(compareBy({ it.due ?: Long.MAX_VALUE }, { it.title }))

    private fun week(clock: Clock, value: (LocalDate) -> Int?) = (0L until 7L).map { clock.today.minusDays(it) }.map { AnswerCard.Day(it.toEpochDay(), value(it)) }

    // The brief

    /** The brain's wording while it still describes this day, and the phone's own the moment it doesn't. */
    fun briefText(snapshot: Snapshot, written: Brief?, clock: Clock): String =
        written?.takeIf { graph.words.locale.language == "en" && !it.isStale(clock) && says(it.snapshot) == says(snapshot) }?.text ?: graph.words.brief(snapshot, graph.prefs.name.value, clock)

    /** Everything but the figures that move all day. */
    private fun says(s: Snapshot) = s.copy(at = 0, steps = null, usualStepsByNow = null, usualSteps = null)

    private var writing: Job? = null

    private fun write(snapshot: Snapshot, manual: Boolean) {
        if (graph.words.locale.language != "en") return
        val clock = graph.clock()
        val current = _written.value
        val isCurrent = current != null && !current.isStale(clock) && says(current.snapshot) == says(snapshot)
        if (isCurrent && !manual || !snapshot.hasAnything || writing?.isActive == true) return
        // A laptop's question or somebody's own comes first. The phone has one brain, and the brief already has its words.
        if (graph.brains.status.value != BrainStatus.Ready || graph.chats.isWriting || graph.serving.state.value is ServerState.Running && graph.serving.server.activeRequests > 0) return
        writing = graph.scope.launch {
            _isWriting.value = true
            val began = System.nanoTime()
            try {
                val facts = graph.words.facts(clock)
                val model = graph.brains.loaded.value ?: return@launch
                val request = GenerationRequest(model.id, BriefPrompt.messages(snapshot, graph.prefs.name.value, clock, facts), GenerationOptions(temperature = 0.3, maxTokens = 160), RequestOrigin.Scheduled)
                val text = graph.brains.engine.complete(request).takeIf { it.didFinish }?.let { BriefPrompt.checked(it.text, snapshot, clock, facts) }
                graph.diagnostics.note(if (text == null) What.ANSWER_FAILED else What.ANSWERED, "brief", (System.nanoTime() - began) / 1_000_000)
                if (text != null) {
                    val brief = Brief(text, clock.now, model.id, snapshot)
                    _written.value = brief
                    runCatching { briefFile.writeText(WireJson.encodeToString(brief)) }
                    graph.track.record(Event.briefGenerated(manual, (System.nanoTime() - began) / 1_000_000))
                    Widgets.update(graph.app)
                }
            } catch (e: CancellationException) { throw e } catch (_: Exception) { graph.diagnostics.note(What.ANSWER_FAILED, "brief") } finally { _isWriting.value = false }
        }
    }

    /** A question goes in front of the brief, which can be written again after it. */
    suspend fun makeWay() { writing?.takeIf { it.isActive }?.let { it.cancel(); it.join() } }

    fun forgetBrief() { _written.value = null; briefFile.delete() }

    private companion object { const val HISTORY_DAYS = 15 }
}
