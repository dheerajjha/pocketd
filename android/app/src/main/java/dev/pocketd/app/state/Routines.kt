package dev.pocketd.app.state

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.ForegroundInfo
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import dev.pocketd.app.AppGraph
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.data.RoutineRow
import dev.pocketd.app.data.RunRow
import dev.pocketd.app.domain.chat.ClaimScreen
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.CalendarRange
import dev.pocketd.app.domain.day.DayFacts
import dev.pocketd.app.domain.day.QuestionPlan
import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.brain.dayAccess
import dev.pocketd.app.domain.chat.ChatPrompt
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.inference.ChatMessage
import dev.pocketd.app.domain.inference.GenerationOptions
import dev.pocketd.app.domain.inference.FinishReason
import dev.pocketd.app.domain.inference.GenerationRequest
import dev.pocketd.app.domain.inference.RequestOrigin
import dev.pocketd.app.domain.inference.complete
import dev.pocketd.app.domain.routine.Recurrence
import dev.pocketd.app.domain.routine.Routine
import dev.pocketd.app.domain.routine.RoutineRun
import dev.pocketd.app.domain.routine.RoutineRun.Outcome
import dev.pocketd.app.domain.routine.RoutineTemplate
import dev.pocketd.app.domain.routine.Work
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.graph
import dev.pocketd.app.notify.AlarmReceiver
import dev.pocketd.app.notify.Notifications
import dev.pocketd.app.widget.Widgets
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.LocalTime

/** Things Pocketd does at a time somebody chose, whether or not it is open. */
class Routines(private val graph: AppGraph) {
    private val dao by lazy { graph.dayDb.dao() }
    private val alarms = graph.app.getSystemService(AlarmManager::class.java)
    private val running = Mutex()

    /** Null until they have been read once. */
    private val locale = MutableStateFlow(graph.words.locale)
    fun refreshLanguage() { locale.value = graph.words.locale }
    val all: StateFlow<List<Routine>?> = flow { emitAll(dao.routines()) }.combine(locale) { rows, _ -> rows.map { graph.words.display(it.routine()) } }.stateIn(graph.scope, SharingStarted.Eagerly, null)
    val runs: StateFlow<List<RoutineRun>> = flow { emitAll(dao.runs()) }.map { rows -> rows.map { it.run() } }.stateIn(graph.scope, SharingStarted.Eagerly, emptyList())
    private val _writing = MutableStateFlow<Set<String>>(emptySet())
    /** Routines being written right now, by id. */
    val writing: StateFlow<Set<String>> = _writing.asStateFlow()

    /** The newest result nobody has seen, which is what Today shows. */
    val unread: StateFlow<Pair<Routine, RoutineRun>?> = combine(all, runs, graph.device.seenRuns.flow) { all, runs, seen ->
        runs.firstOrNull { it.id > seen && it.outcome != Outcome.NOTHING }?.let { run -> all?.firstOrNull { it.id == run.routineId }?.let { it to run } }
    }.stateIn(graph.scope, SharingStarted.Eagerly, null)

    fun markSeen() { runs.value.maxOfOrNull { it.id }?.let { if (it > graph.device.seenRuns.value) graph.device.seenRuns.value = it } }

    fun existing(template: RoutineTemplate) = all.value?.firstOrNull { it.template == template }

    suspend fun add(template: RoutineTemplate, time: LocalTime = template.time, repeats: Recurrence = template.repeats): Routine = running.withLock {
        dao.routinesNow().firstOrNull { it.template == template.name }?.let { return graph.words.display(it.routine()) }
        val routine = Routine.of(template, graph.words.templateTitle(template), System.currentTimeMillis(), time, repeats)
        dao.save(RoutineRow.of(routine.copy(title = "")))
        graph.track.record(Event.routineCreated(template.wire))
        changed()
        return routine
    }

    /** A new time starts counting from now, or moving 9:00 to 8:00 at half past eight would go off at once. */
    suspend fun save(routine: Routine) = running.withLock {
        val before = dao.routine(routine.id)?.routine()
        val moved = before != null && (before.repeats != routine.repeats || before.time != routine.time || before.work != routine.work || !before.enabled && routine.enabled)
        // Given different work it stops being that template, so the sheet can offer the real one again.
        val template = routine.template?.takeIf { it.work == routine.work }
        val named = routine.copy(template = template, title = if (template != null && routine.title == graph.words.templateTitle(template)) "" else routine.title)
        val settled = maxOf(named.settledThrough, before?.settledThrough ?: 0, if (moved) System.currentTimeMillis() else 0)
        dao.save(RoutineRow.of(named.copy(settledThrough = settled)))
        if (!routine.enabled || moved) WorkManager.getInstance(graph.app).cancelUniqueWork("routine:${routine.id}")
        if (before == null) graph.track.record(Event.routineCreated(routine.template?.wire ?: "custom"))
        changed()
    }

    suspend fun setEnabled(routine: Routine, enabled: Boolean) = save(routine.copy(enabled = enabled))

    suspend fun delete(id: String) = running.withLock {
        dao.removeRoutine(id)
        WorkManager.getInstance(graph.app).cancelUniqueWork("routine:$id")
        _writing.update { it - id }
        Notifications.cancelRoutine(graph.app, id)
        changed()
    }

    private suspend fun changed() { schedule(); Widgets.update(graph.app) }

    // Going off

    /** One alarm for whichever is next. A few minutes either way don't matter to a brief, so Android may choose the minute and save the battery. */
    suspend fun schedule() {
        val clock = graph.clock()
        val next = dao.routinesNow().map { it.routine() }.filter { it.enabled }.mapNotNull { it.next(clock.now, clock.zone) }.minOrNull()
        val intent = PendingIntent.getBroadcast(graph.app, 2, Intent(graph.app, AlarmReceiver::class.java).setAction(AlarmReceiver.ROUTINES), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        if (next == null) alarms.cancel(intent) else alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, intent)
    }

    /** Does whatever is owed: at the alarm, after a restart, and whenever Pocketd is opened. */
    suspend fun catchUp() {
        running.withLock {
            val clock = graph.clock()
            for (routine in dao.routinesNow().map { graph.words.display(it.routine()) }) {
                val due = routine.missed(clock.now, clock.zone) ?: continue
                if (routine.work is Work.Question) QuestionWorker.start(graph.app, routine.id, due) else finish(routine, look(routine, due))
            }
        }
        schedule()
    }

    private suspend fun look(routine: Routine, due: Long): RoutineRun {
        val clock = graph.clock()
        fun run(outcome: Outcome, text: String = "") = RoutineRun(routineId = routine.id, firedAt = due, ranAt = clock.now, outcome = outcome, text = text)
        return when (val work = routine.work) {
            Work.Brief -> graph.words.briefNotification(graph.today.take(clock), clock)?.let { run(Outcome.DONE, it) } ?: run(Outcome.CANNOT_READ)
            is Work.Reminders -> graph.today.reminders(work.filter, clock).let { found -> if (found.isEmpty()) run(Outcome.NOTHING) else run(Outcome.DONE, graph.words.reminderList(work.filter, found, clock)) }
            is Work.Events -> if (!graph.today.access(Source.CALENDAR).isReadable) run(Outcome.CANNOT_READ) else graph.today.events(work.range, clock).let { found -> if (found.isEmpty()) run(Outcome.NOTHING) else run(Outcome.DONE, graph.words.eventList(work.range, found, clock)) }
            is Work.Question -> error("a question is written by its worker")
        }
    }

    /** Asks the brain, with whatever the question needs from the phone looked up first. It can read the day and never change it. */
    suspend fun write(id: String, due: Long) {
        val routine = dao.routine(id)?.routine()?.let(graph.words::display) ?: return
        if (!routine.enabled || routine.settledThrough >= due || routine.work !is Work.Question) return
        val clock = graph.clock()
        fun run(outcome: Outcome, text: String = "") = RoutineRun(routineId = id, firedAt = due, ranAt = clock.now, outcome = outcome, text = text)
        _writing.update { it + id }
        try {
            val model = graph.brains.ready() ?: return finish(routine, run(Outcome.NO_BRAIN))
            val prompt = routine.work.prompt
            val language = graph.words.language
            val plan = Questions.plan(language?.routed(prompt) ?: prompt)
            val reads = if (routine.template == RoutineTemplate.WEEKLY_REVIEW) listOf(Read.Calendar(CalendarRange.NEXT_WEEK), Read.Reminders(ReminderFilter.OVERDUE)) else (plan as? QuestionPlan.Grounded)?.reads ?: (plan as? QuestionPlan.Direct)?.let { listOf(it.read) }.orEmpty()
            val readable = reads.filter { graph.today.access(it).isReadable }
            if (reads.isNotEmpty() && (readable.isEmpty() || !model.dayAccess.readsYourDay)) return finish(routine, run(Outcome.CANNOT_READ))
            val cards: List<AnswerCard> = readable.map { graph.today.card(it) }
            val asked = if (cards.isEmpty()) prompt else DayFacts.question(prompt, cards, clock, graph.words.factWriter(clock))
            val system = ChatPrompt.system(graph.prefs.instructions.value, graph.words.fullDate(clock.now, clock), graph.words.replyLanguage)
            val written = graph.brains.engine.complete(GenerationRequest(model.id, listOf(ChatMessage.system(system), ChatMessage.user(asked)), GenerationOptions(maxTokens = 400), RequestOrigin.Scheduled))
            currentCoroutineContext().ensureActive()
            if (!written.didFinish || written.reason == FinishReason.CANCELLED) return
            val text = written.text.trim()
            finish(routine, if (text.isNotEmpty() && !ClaimScreen.claimsChange(text) && language?.claimsChange(text, cards.isNotEmpty()) != true) run(Outcome.DONE, text) else run(Outcome.FAILED))
        } catch (e: CancellationException) { throw e } catch (_: Exception) { finish(routine, run(Outcome.FAILED)) } finally { _writing.update { it - id } }
    }

    private suspend fun finish(routine: Routine, run: RoutineRun) {
        currentCoroutineContext().ensureActive()
        if (!dao.settle(routine, run)) return
        graph.diagnostics.note(What.ROUTINE, "${routine.work.wire} ${run.outcome.name.lowercase()}")
        graph.track.record(Event.taskRan(routine.work.wire, if (graph.isInForeground.value) "foreground" else "background_refresh"))
        val evenWhenEmpty = when (val work = routine.work) { is Work.Events -> work.evenWhenEmpty; is Work.Reminders -> work.evenWhenEmpty; else -> true }
        if (run.outcome != Outcome.NOTHING || evenWhenEmpty) {
            val title = if (routine.work == Work.Brief && run.outcome == Outcome.DONE) graph.words.briefReady(routine) else routine.title
            Notifications.routine(graph.app, routine, title, graph.words.run(run, routine).text)
        }
        // A silent check still changes which routine comes next on the launcher.
        Widgets.update(graph.app)
        // Only a brain that is already up may write while nobody is here. The phone's own words are ready either way.
        if (routine.work == Work.Brief) graph.today.refresh()
    }
}

/** Writing an answer takes a brain and a minute or so, which is longer than an alarm is given. */
class QuestionWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        applicationContext.graph.routines.write(inputData.getString(ID) ?: return Result.failure(), inputData.getLong(DUE, 0))
        applicationContext.graph.brains.releaseSoon()
        return Result.success()
    }

    override suspend fun getForegroundInfo() = ForegroundInfo(Notifications.WRITING_ID, Notifications.writing(applicationContext))

    companion object {
        private const val ID = "id"
        private const val DUE = "due"
        fun start(context: Context, id: String, due: Long) {
            val work = OneTimeWorkRequestBuilder<QuestionWorker>().setInputData(workDataOf(ID to id, DUE to due)).setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST).build()
            WorkManager.getInstance(context).enqueueUniqueWork("routine:$id", ExistingWorkPolicy.KEEP, work)
        }
    }
}
