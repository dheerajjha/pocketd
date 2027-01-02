package dev.pocketd.app.state

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationManagerCompat
import dev.pocketd.app.AppGraph
import dev.pocketd.app.R
import dev.pocketd.app.data.ConversationRow
import dev.pocketd.app.data.Diagnostics.What
import dev.pocketd.app.domain.brain.dayAccess
import dev.pocketd.app.domain.chat.AnswerReport
import dev.pocketd.app.domain.chat.AnswerTracker
import dev.pocketd.app.domain.chat.AskNotice
import dev.pocketd.app.domain.chat.ChatPrompt
import dev.pocketd.app.domain.chat.ClaimScreen
import dev.pocketd.app.domain.chat.Conversation
import dev.pocketd.app.domain.chat.EndReason
import dev.pocketd.app.domain.chat.Entry
import dev.pocketd.app.domain.chat.ReplyFailure
import dev.pocketd.app.domain.chat.Source
import dev.pocketd.app.domain.chat.Suggestion
import dev.pocketd.app.domain.language.AskLanguage
import dev.pocketd.app.domain.language.CommandReading
import dev.pocketd.app.domain.language.command
import dev.pocketd.app.domain.chat.Turn
import dev.pocketd.app.domain.day.Access
import dev.pocketd.app.domain.day.AnswerCard
import dev.pocketd.app.domain.day.DayFacts
import dev.pocketd.app.domain.day.DayReminder
import dev.pocketd.app.domain.day.QuestionPlan
import dev.pocketd.app.domain.day.Questions
import dev.pocketd.app.domain.day.Read
import dev.pocketd.app.domain.day.ReminderFilter
import dev.pocketd.app.domain.day.WriteCommand
import dev.pocketd.app.domain.inference.FinishReason
import dev.pocketd.app.domain.inference.GenerationEvent
import dev.pocketd.app.domain.inference.GenerationRequest
import dev.pocketd.app.domain.inference.InferenceException
import dev.pocketd.app.domain.inference.RequestOrigin
import dev.pocketd.app.domain.track.Event
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.util.UUID

/** The conversation: who gets to answer a question, and everything that can happen to the answer. */
class Chats(private val graph: AppGraph) {
    sealed interface Phase {
        data object Idle : Phase
        /** The brain is on the phone and not in memory yet. */
        data object Preparing : Phase
        data class Checking(val source: Source) : Phase
        data object Thinking : Phase
        data object Writing : Phase
    }

    /** What somebody was reaching for when they opened the conversation, taken once by the screen. */
    enum class Arrival { KEYBOARD, VOICE }
    val arrival = MutableStateFlow<Arrival?>(null)
    val problems = MutableSharedFlow<Int>(extraBufferCapacity = 1)
    private val persistence = Mutex()
    private val switching = Mutex()

    private val dao by lazy { graph.chatDb.dao() }
    private val photos = File(graph.app.noBackupFilesDir, "photos").apply { mkdirs() }

    private val _current = MutableStateFlow(Conversation())
    val current: StateFlow<Conversation> = _current.asStateFlow()
    private val _phase = MutableStateFlow<Phase>(Phase.Idle)
    val phase: StateFlow<Phase> = _phase.asStateFlow()
    val isWriting get() = job != null
    /** Null until it has been read, which only happens while a page is showing it. Reading every conversation back is too much work for each pause in somebody's typing. */
    val history: StateFlow<List<Conversation>?> = flow { emitAll(dao.all()) }.map { rows -> rows.map { it.conversation() } }.flowOn(Dispatchers.Default).stateIn(graph.scope, SharingStarted.WhileSubscribed(5_000), null)

    private data class Trouble(val failure: ReplyFailure? = null, val offer: Source? = null, val cannotRead: Source? = null, val waiting: Boolean = false, val cannotRing: Boolean = false)
    private val trouble = MutableStateFlow(Trouble())
    var requestedHealth: dev.pocketd.app.domain.day.HealthFocus? = null
        private set
    val notice: StateFlow<AskNotice?> = combine(graph.brains.status, trouble, graph.prefs.dismissedNotices.flow) { brain, t, dismissed ->
        AskNotice.decide(brain, t.failure, t.offer, t.cannotRead, t.waiting, dismissed, t.cannotRing)
    }.stateIn(graph.scope, SharingStarted.Eagerly, null)

    private var job: Job? = null
    /** The answer being written. One that has been let go of may not touch a conversation: by the time the brain hears of it, another can be on screen. */
    private var reply: Reply? = null
    /** Something is being saved to the calendar or the list. It takes a moment, and is seen through to its receipt. */
    private var isChanging = false
    private val restored: Job

    init {
        restored = graph.scope.launch {
            val saved = graph.device.conversation.value?.let { dao.one(it)?.conversation() } ?: return@launch
            if (_current.value.isEmpty) show(saved)
        }
    }

    /** The one way anything is answered. Whatever ends it, the screen stops saying it is busy. */
    private fun begin(work: suspend () -> Unit) {
        _phase.value = Phase.Thinking
        val mine = graph.scope.launch(start = CoroutineStart.LAZY) {
            try { work() } catch (e: CancellationException) { throw e }
            catch (_: Exception) { if (job === currentCoroutineContext()[Job]) failed(ReplyFailure.OTHER) }
            finally { if (job === currentCoroutineContext()[Job]) settle() }
        }
        job = mine
        mine.start()
    }

    private fun settle() { job = null; reply = null; isChanging = false; _phase.value = Phase.Idle }

    /** Takes effect at once. What was written stays, and the brain finds out in its own time, which can be seconds while it is still reading. */
    private fun letGo(reason: EndReason) {
        val running = job ?: return
        val unfinished = reply
        settle()
        running.cancel()
        if (unfinished == null) _current.update { it.copy(turns = it.turns + Turn(false, "", at = System.currentTimeMillis(), stopped = true)) }
        else { unfinished.finish(); unfinished.show(stopped = true); ended(unfinished.tracker.stopped(reason), unfinished.startedAt) }
    }

    /** Puts the conversation on screen away as it stands, so another can take its place. */
    private suspend fun leave(): Boolean {
        if (isChanging) job?.join()
        letGo(EndReason.CONVERSATION_CLOSED)
        return saveEditor()
    }

    // Which conversation

    private fun show(conversation: Conversation) {
        arrival.value = null
        _current.value = conversation
        _draftSet.value++
        // The app was closed on an unfinished answer. Say so, and offer to ask again, rather than show a question left hanging.
        trouble.value = Trouble(failure = ReplyFailure.OTHER.takeIf { conversation.turns.lastOrNull()?.fromUser == true })
    }

    /**
     * Opens the conversation a door leads to. [question] is asked there at once, or left in the box when it is only the
     * start of one. False while an answer is being written: that belongs to the conversation on screen, and a tap
     * somewhere else doesn't end it.
     */
    suspend fun open(entry: Entry, question: String? = null, suggestion: Suggestion? = null, voice: Boolean = false): Boolean = switching.withLock {
        restored.join()
        val here = _current.value
        val main = graph.device.conversation.value
        if (isWriting) {
            if (question == null && !voice && entry.leadsTo(here, main)) return true
            problems.tryEmit(R.string.reply_busy)
            return false
        }
        val saved = when (entry) {
            Entry.Main -> if (main != null) dao.one(main) else dao.latest(null, here.id)
            is Entry.Page -> dao.latest(entry.topic, here.id)
            is Entry.Shortcut -> dao.one(entry.id)
        }
        if (isWriting || _current.value !== here) return false
        val next = entry.destination(here, listOfNotNull(saved?.conversation()), main, needsEmptyDraft = question != null, now = System.currentTimeMillis())
        if (next.id != here.id) {
            if (!saveEditor() || isWriting || _current.value !== here) return false
            show(next)
        }
        if (entry == Entry.Main) graph.device.conversation.value = next.id
        if (question != null && !next.hasDraft) {
            if (suggestion?.sends == true) send(question, emptyList(), suggestion)
            else { draft(question); flush() }
        }
        return true
    }

    suspend fun openSaved(id: String): Boolean = switching.withLock {
        restored.join()
        if (id != _current.value.id) {
            val next = dao.one(id)?.conversation() ?: return false
            if (!leave()) return false
            show(next)
        }
        graph.device.conversation.value = id
        true
    }

    fun newChat() {
        graph.scope.launch {
            switching.withLock {
                restored.join()
                if (!leave()) return@launch
                show(Conversation())
                graph.device.conversation.value = _current.value.id
            }
        }
    }

    fun rename(id: String, title: String) {
        if (_current.value.id == id) _current.update { it.copy(title = title.trim()) }
        graph.scope.launch { persistence.withLock { dao.rename(id, title.trim()) } }
    }

    fun delete(id: String) {
        graph.scope.launch {
            if (_current.value.id == id) { if (!leave()) return@launch; show(Conversation()) }
            val gone = dao.one(id)?.conversation()
            dao.delete(id)
            if (graph.device.conversation.value == id) graph.device.conversation.value = null
            gone?.let { (it.turns.flatMap { turn -> turn.images } + it.draftImages).forEach { name -> File(photos, name).delete() } }
        }
    }

    suspend fun deleteAll(): Boolean = switching.withLock {
        restored.join()
        if (!leave()) return false
        persistence.withLock { dao.deleteAll() }
        show(Conversation())
        graph.device.conversation.value = null
        photos.listFiles().orEmpty().forEach { it.delete() }
        true
    }

    // The box

    private var saving: Job? = null

    /** Goes up when the draft changes anywhere but under somebody's fingers. The box owns what is being typed, and one that copied it back from here would lose letters to a fast typist. */
    private val _draftSet = MutableStateFlow(0)
    val draftSet: StateFlow<Int> = _draftSet.asStateFlow()

    fun typed(text: String, id: String = _current.value.id, revision: Int = _draftSet.value) {
        if (text == _current.value.draft || id != _current.value.id || revision != _draftSet.value) return
        _current.update { it.copy(draft = text.take(MAX_QUESTION), updatedAt = System.currentTimeMillis()) }
        if (_current.value.topic == null) graph.device.conversation.value = id
        saving?.cancel()
        saving = graph.scope.launch { delay(180); flush() }
    }

    fun draft(text: String) { typed(text); _draftSet.value++ }

    fun suggest(id: String, question: String, offer: Suggestion) {
        val current = _current.value
        if (isWriting || current.id != id) { problems.tryEmit(R.string.reply_busy); return }
        if (current.hasDraft) { problems.tryEmit(R.string.keep_draft); return }
        if (offer.sends) send(question, emptyList(), offer)
        else { draft(question); arrival.value = Arrival.KEYBOARD }
    }

    /** Shrunk before it is kept: a brain looks at a picture this size however big the original was. */
    suspend fun attach(uri: Uri) {
        val here = _current.value.id
        val name = withContext(Dispatchers.IO) {
            runCatching {
                val bitmap = decode(uri)
                val scale = minOf(1f, PHOTO_EDGE / maxOf(bitmap.width, bitmap.height).toFloat())
                val small = if (scale < 1f) Bitmap.createScaledBitmap(bitmap, (bitmap.width * scale).toInt().coerceAtLeast(1), (bitmap.height * scale).toInt().coerceAtLeast(1), true) else bitmap
                "${UUID.randomUUID()}.jpg".also { File(photos, it).outputStream().use { out -> check(small.compress(Bitmap.CompressFormat.JPEG, 85, out)) } }
            }.getOrNull()
        } ?: run { problems.tryEmit(R.string.photo_failed); return }
        // Picking one takes a moment, and the conversation it was meant for can have gone by then.
        if (_current.value.let { it.id != here || it.draftImages.size >= MAX_PHOTOS }) { File(photos, name).delete(); return }
        _current.update { it.copy(draftImages = it.draftImages + name) }
        if (_current.value.topic == null) graph.device.conversation.value = here
        flush()
    }

    private fun decode(uri: Uri): Bitmap = if (Build.VERSION.SDK_INT >= 28) ImageDecoder.decodeBitmap(ImageDecoder.createSource(graph.app.contentResolver, uri)) { decoder, info, _ ->
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        val longest = maxOf(info.size.width, info.size.height)
        if (longest > PHOTO_EDGE * 2) decoder.setTargetSampleSize(longest / PHOTO_EDGE)
    } else graph.app.contentResolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it)!! }

    fun detach(name: String) {
        if (name !in _current.value.draftImages) return
        _current.update { it.copy(draftImages = it.draftImages - name) }
        graph.scope.launch { if (flush()) File(photos, name).delete() }
    }
    fun photo(name: String) = File(photos, name)

    private suspend fun flush(now: Conversation = _current.value): Boolean = persistence.withLock {
        try {
            if (now.isEmpty) dao.delete(now.id)
            else dao.save(withContext(Dispatchers.Default) { ConversationRow.of(now) })
            true
        } catch (e: CancellationException) { throw e }
        catch (_: Exception) { problems.tryEmit(R.string.draft_unsaved); false }
    }

    suspend fun saveEditor(): Boolean {
        restored.join()
        saving?.cancel()
        val outgoing = _current.value
        return flush(outgoing) && outgoing === _current.value
    }

    fun checkpoint() {
        if (saving?.isActive == true) graph.scope.launch { saveEditor() }
    }

    private suspend fun change(edit: Conversation.() -> Conversation) {
        _current.update { it.edit().copy(updatedAt = System.currentTimeMillis()) }
        flush()
    }

    private suspend fun say(turn: Turn) = change { copy(turns = turns + turn) }

    // Asking

    fun send(text: String = _current.value.draft, images: List<String> = _current.value.draftImages, suggestion: Suggestion? = null) {
        val words = text.trim().take(MAX_QUESTION)
        if (isWriting || words.isEmpty() && images.isEmpty()) return
        trouble.value = Trouble()
        saving?.cancel()
        val before = _current.value
        val at = System.currentTimeMillis()
        val submitted = before.copy(turns = before.turns + Turn(true, words, images, at = at, suggestion = suggestion?.name, language = graph.words.locale.toLanguageTag()), draft = "", draftImages = emptyList(), updatedAt = at)
        begin {
            if (!flush(submitted)) { if (before === _current.value && before.draft.isBlank()) draft(text); return@begin }
            if (before !== _current.value) { flush(); return@begin }
            _current.value = submitted
            _draftSet.value++
            if (_current.value.topic == null) graph.device.conversation.value = _current.value.id
            answer()
        }
    }

    /** Asks the last question again: after a failure, after something was connected, or once a brain is here. */
    fun retry() {
        val turns = _current.value.turns
        val last = turns.indexOfLast { it.fromUser }
        if (isWriting || last < 0) return
        trouble.value = Trouble()
        begin { if (last != turns.lastIndex) change { copy(turns = turns.take(last + 1)) }; answer() }
    }

    /** A question that was waiting for a brain is answered the moment there is one. */
    fun brainMayBeReady() { if (trouble.value.waiting && graph.brains.chosen() != null) retry() }

    fun stop() { if (!isChanging) { letGo(EndReason.STOP_BUTTON); graph.scope.launch { flush() } } }
    suspend fun stopForBrainChange() { if (isWriting && !isChanging) { letGo(EndReason.BRAIN_CHANGED); flush() } }

    fun dismiss(notice: AskNotice) {
        if (notice == AskNotice.ChatOnly) graph.prefs.dismissedNotices.value += AskNotice.CHAT_ONLY_KEY
        trouble.update { Trouble(waiting = it.waiting && notice !is AskNotice.Failed) }
    }

    private suspend fun answer() {
        val asked = _current.value.turns.lastOrNull()?.takeIf { it.fromUser } ?: return
        if (asked.images.isEmpty()) {
            val language = asked.language?.let { AskLanguage.forLocale(java.util.Locale.forLanguageTag(it)) } ?: graph.words.language
            val offered = asked.suggestion?.let { id -> Suggestion.entries.firstOrNull { it.name == id } }
            val clock = graph.clock()
            val command = if (offered != null) null else when (val read = language?.command(asked.text)) {
                is CommandReading.Understood -> read.change.resolve(clock.local, graph.today.weekStart)
                is CommandReading.Unclear -> WriteCommand.Unclear(read.kind, WriteCommand.Why.UNREADABLE_TIME)
                else -> WriteCommand.parse(asked.text, clock.local, graph.today.weekStart)
            }
            if (command != null) { isChanging = true; return carryOut(command) }
            when (val plan = Questions.plan(offered?.prompt ?: language?.routed(asked.text) ?: asked.text)) {
                is QuestionPlan.Direct -> return direct(plan.read)
                is QuestionPlan.Grounded -> return grounded(asked, plan.reads)
                QuestionPlan.Chat -> Unit
            }
        }
        reply(emptyList())
    }

    /** What the phone answers without a brain is reported under a name of its own, so neither blurs the other's figures. */
    private suspend fun sayHere(tracker: AnswerTracker, text: String, cards: List<AnswerCard> = emptyList(), worked: Boolean = true) {
        val now = System.currentTimeMillis()
        say(Turn(false, text, cards = cards, at = now))
        tracker.words(text)
        graph.track.record(Event.chatMessageSent(PHONE))
        graph.track.answered(if (worked) tracker.succeeded() else tracker.failed(EndReason.OTHER), now)
    }

    private fun ended(report: AnswerReport, startedAt: Long) {
        graph.diagnostics.note(if (report.outcome == "succeeded") What.ANSWERED else What.ANSWER_FAILED, "${report.modelId} ${report.reason}", report.totalMillis)
        graph.track.answered(report, startedAt)
    }

    private fun failed(failure: ReplyFailure) { trouble.value = Trouble(failure = failure); graph.track.record(Event.errorShown("chat", failure.code)) }

    private suspend fun direct(read: Read) {
        _phase.value = Phase.Checking(read.source)
        val tracker = AnswerTracker(PHONE)
        when (graph.today.access(read)) {
            Access.CONNECTED -> {
                val card = graph.today.card(read)
                tracker.read(read.source)
                graph.diagnostics.note(What.READ, read.source.wire)
                sayHere(tracker, graph.words.answer(card, graph.clock()), listOf(card))
            }
            Access.UNAVAILABLE -> sayHere(tracker, graph.app.getString(R.string.no_health_answer))
            else -> offer(read.source, (read as? Read.Health)?.focus)
        }
    }

    private fun offer(source: Source, focus: dev.pocketd.app.domain.day.HealthFocus? = null) {
        requestedHealth = focus
        trouble.value = Trouble(offer = source)
        graph.track.record(Event.offerShown(source.wire))
    }

    private suspend fun grounded(asked: Turn, reads: List<Read>) {
        val brain = graph.brains.chosen()
        if (brain != null && !brain.dayAccess.readsYourDay) { trouble.value = Trouble(cannotRead = reads.first().source); return }
        val readable = reads.filter { graph.today.access(it).isReadable }
        if (readable.isEmpty()) return offer(reads.first().source, (reads.first() as? Read.Health)?.focus)
        _phase.value = Phase.Checking(readable.first().source)
        val cards = readable.map { graph.diagnostics.note(What.READ, it.source.wire); graph.today.card(it) }
        val facts = DayFacts.question(asked.text, cards, graph.clock(), graph.words.factWriter(graph.clock()))
        change { copy(turns = turns.dropLast(1) + asked.copy(sentAs = facts)) }
        reply(cards)
    }

    /** One answer on its way from a brain, and the conversation as it was when it was asked for. */
    private inner class Reply(private val model: String, private val history: List<Turn>, private val cards: List<AnswerCard>) {
        val startedAt = System.currentTimeMillis()
        val tracker = AnswerTracker(model)
        private val screen = ClaimScreen(graph.app.getString(R.string.nothing_changed), graph.words.language, cards.isNotEmpty())
        private val words = StringBuilder()
        private var keptAt = startedAt
        val isBlank get() = words.isBlank()

        /** Takes the next words, and says whether there was anything in them to show. */
        fun add(text: String): Boolean {
            val said = screen.feed(text)
            if (said.isEmpty() || isBlank && said.isBlank()) return false
            tracker.words(said); words.append(said)
            return true
        }

        fun finish() { words.append(screen.finish()) }
        fun show(stopped: Boolean = false) = _current.update { it.copy(turns = history + turn(stopped), modelId = model) }
        fun takeBack() = _current.update { it.copy(turns = history) }
        private fun turn(stopped: Boolean) = Turn(false, words.toString().trim(), cards = cards, at = startedAt, stopped = stopped)

        /** Every few seconds, as if it had just been stopped, so an app that is killed comes back with what was on screen. */
        suspend fun keep() {
            val now = System.currentTimeMillis()
            if (now - keptAt < KEEP_EVERY_MILLIS) return
            keptAt = now
            flush(_current.value.copy(turns = history + turn(stopped = true)))
        }
    }

    private suspend fun reply(cards: List<AnswerCard>) {
        if (graph.brains.chosen() == null) { trouble.value = Trouble(waiting = true); return }
        if (graph.brains.loaded.value?.id != graph.brains.chosen()?.id) _phase.value = Phase.Preparing
        // The question waits, and is asked again by itself once a brain has started.
        val model = graph.brains.ready() ?: run { trouble.value = Trouble(waiting = true); return }
        graph.today.makeWay()
        _phase.value = Phase.Thinking
        val history = _current.value.turns
        if (history.last().images.isNotEmpty() && !model.vision) return say(Turn(false, graph.app.getString(R.string.brain_cannot_see), at = System.currentTimeMillis()))

        val mine = Reply(model.id, history, cards)
        cards.forEach { mine.tracker.read(when (it) { is AnswerCard.Events -> Source.CALENDAR; is AnswerCard.Reminders, is AnswerCard.Change -> Source.REMINDERS; else -> Source.HEALTH }) }
        reply = mine
        graph.track.record(Event.chatMessageSent(model.id))
        try {
            val system = ChatPrompt.system(graph.prefs.instructions.value, graph.words.fullDate(graph.clock().now, graph.clock()), graph.words.replyLanguage)
            val messages = withContext(Dispatchers.IO) { ChatPrompt.messages(system, history, { it.text }) { names -> if (model.vision) names.mapNotNull { runCatching { photo(it).readBytes() }.getOrNull() } else emptyList() } }
            var reason: FinishReason? = null
            graph.brains.engine.generate(GenerationRequest(model.id, messages, origin = RequestOrigin.OnDeviceChat)).collect { event ->
                when (event) {
                    is GenerationEvent.Token -> if (mine.add(event.text)) { _phase.value = Phase.Writing; mine.show(); mine.keep() }
                    is GenerationEvent.Finished -> reason = event.reason
                    else -> Unit
                }
            }
            mine.finish()
            if (mine.isBlank) { mine.takeBack(); failed(ReplyFailure.NO_WORDS); ended(mine.tracker.failed(EndReason.NO_WORDS), mine.startedAt) }
            else { mine.show(); ended(mine.tracker.succeeded(hitLimit = reason == FinishReason.LENGTH), mine.startedAt) }
        } catch (e: CancellationException) {
            // Somebody's stop has been dealt with already. Anything else is the phone taking the brain away from under it.
            if (reply !== mine) throw e
            mine.finish(); mine.show(stopped = true)
            ended(if (mine.isBlank) mine.tracker.failed(EndReason.INTERRUPTED) else mine.tracker.stopped(EndReason.INTERRUPTED), mine.startedAt)
            currentCoroutineContext().ensureActive()
        } catch (e: Exception) {
            val failure = when (e) {
                is InferenceException.ContextExhausted -> ReplyFailure.TOO_LONG
                is InferenceException.OutOfMemory -> ReplyFailure.OUT_OF_MEMORY
                is InferenceException.NoModelLoaded, is InferenceException.ModelMismatch, is InferenceException.ModelNotFound -> ReplyFailure.BRAIN_GONE
                else -> ReplyFailure.OTHER
            }
            mine.finish()
            if (mine.isBlank) mine.takeBack() else mine.show(stopped = true)
            failed(failure)
            ended(mine.tracker.failed(failure.reason), mine.startedAt)
        }
        flush()
    }

    // Changing something, from the words somebody typed and nothing else

    private suspend fun carryOut(command: WriteCommand) {
        val clock = graph.clock()
        val tracker = AnswerTracker(PHONE)
        fun string(id: Int, vararg args: Any) = graph.app.getString(id, *args)
        suspend fun tell(text: String, card: AnswerCard? = null, worked: Boolean = true) = sayHere(tracker, text, listOfNotNull(card), worked)
        suspend fun receipt(card: AnswerCard.Change) { graph.diagnostics.note(What.CHANGED, card.kind.name.lowercase()); tell(graph.words.change(card, clock), card) }
        when (command) {
            is WriteCommand.AddReminder -> {
                tracker.read(Source.REMINDERS)
                val resolved = command.dueForSave(clock.local)
                val due = resolved?.let(clock::millis)
                if (graph.reminders.matching(command.title).any { it.due?.div(60_000L) == due?.div(60_000L) && it.dueHasTime == command.hasTime && it.repeat == command.repeat }) return tell(string(R.string.reminder_exists, command.title))
                val made = graph.reminders.add(command.title, due, command.hasTime, command.repeat) ?: return tell(string(R.string.reminder_not_saved), worked = false)
                receipt(AnswerCard.Change(AnswerCard.Kind.REMINDER_ADDED, made.id, made.title, made.due, made.dueHasTime, repeat = made.repeat, madeAt = clock.now, moved = command.at != resolved))
                if (due != null && !NotificationManagerCompat.from(graph.app).areNotificationsEnabled()) trouble.value = Trouble(cannotRing = true)
            }
            is WriteCommand.AddEvent -> {
                if (!graph.today.access(Source.CALENDAR).isReadable) return offer(Source.CALENDAR)
                tracker.read(Source.CALENDAR)
                val start = clock.millis(command.start)
                if (graph.calendar.events(start, start + 1).any { it.title.equals(command.title, ignoreCase = true) && it.start == start }) return tell(string(R.string.event_exists, command.title))
                val id = graph.calendar.add(command.title, start, command.minutes, command.repeat) ?: return tell(string(if (graph.calendar.hasCalendar()) R.string.event_not_saved else R.string.no_calendar_here), worked = false)
                receipt(AnswerCard.Change(AnswerCard.Kind.EVENT_ADDED, id.toString(), command.title, start, hasTime = true, command.minutes, command.repeat, madeAt = clock.now))
                graph.today.refresh()
            }
            is WriteCommand.TickOff -> {
                tracker.read(Source.REMINDERS)
                val found = graph.reminders.matching(command.title)
                val only = found.singleOrNull()?.let { graph.reminders.tick(it.id) }
                when {
                    only != null -> receipt(AnswerCard.Change(AnswerCard.Kind.TICKED_OFF, only.id, only.title, only.due, only.dueHasTime, repeat = only.repeat, madeAt = clock.now))
                    found.size < 2 -> tell(string(R.string.no_such_reminder, command.title))
                    else -> tell(string(R.string.several_reminders, command.title), AnswerCard.Reminders(ReminderFilter.ALL_OPEN, found.take(AnswerCard.ROW_LIMIT), found.size))
                }
            }
            is WriteCommand.Unclear -> {
                graph.diagnostics.note(What.REFUSED, command.kind.name.lowercase())
                tell(string(when (command.kind) { WriteCommand.Kind.EVENT -> if (command.why == WriteCommand.Why.NO_TIME) R.string.event_needs_time else R.string.event_unclear; WriteCommand.Kind.TICK -> R.string.tick_unclear; else -> R.string.reminder_unclear }))
            }
        }
    }

    /** Takes back a change this conversation made. False when it has already gone. */
    suspend fun undo(turnAt: Int, card: AnswerCard.Change): Boolean {
        if (!card.canUndo(System.currentTimeMillis()) || _current.value.turns.getOrNull(turnAt)?.cards?.contains(card) != true) return false
        val thread = _current.value.id
        val done = when (card.kind) {
            AnswerCard.Kind.REMINDER_ADDED -> graph.reminders.delete(card.id) != null
            AnswerCard.Kind.EVENT_ADDED -> graph.calendar.remove(card.id.toLong())
            AnswerCard.Kind.TICKED_OFF -> graph.reminders.untick(card.id)
        }
        val undone = card.copy(undone = true)
        if (done && thread == _current.value.id) change { copy(turns = turns.mapIndexed { i, turn -> if (i == turnAt) turn.copy(text = graph.words.change(undone, graph.clock()), cards = turn.cards.map { if (it == card) undone else it }) else turn }) }
        if (card.kind == AnswerCard.Kind.EVENT_ADDED) graph.today.refresh()
        return done
    }

    fun rate(turnAt: Int, good: Boolean) {
        graph.track.record(Event.answerFeedback(good))
        graph.scope.launch { change { copy(turns = turns.mapIndexed { i, turn -> if (i == turnAt) turn.copy(liked = good) else turn }) } }
    }

    /** Everything a turn shows, as text somebody can paste. */
    fun copyText(turn: Turn): String = (listOf(turn.text) + turn.cards.mapNotNull { card ->
        when (card) {
            is AnswerCard.Events -> card.events.joinToString("\n") { listOfNotNull(graph.words.eventTime(it, graph.clock()), it.title, it.location).joinToString(" · ") }
            is AnswerCard.Reminders -> card.reminders.joinToString("\n") { r: DayReminder -> listOfNotNull(r.title, graph.words.dueText(r, graph.clock())).joinToString(" · ") }
            is AnswerCard.Measurement -> card.samples.joinToString("\n") { listOfNotNull(graph.words.day(it.at, graph.clock()), it.title, graph.words.measurement(card.focus, it.value)).joinToString(" · ") }
            else -> null
        }
    }).filter { it.isNotBlank() }.joinToString("\n\n")

    companion object {
        const val MAX_PHOTOS = 4
        /** Several times what any brain here can read at once. Past it a paste is a file, and a row that size can't be read back. */
        const val MAX_QUESTION = 100_000
        private const val PHOTO_EDGE = 896
        private const val PHONE = "phone"
        private const val KEEP_EVERY_MILLIS = 3_000L
    }
}
