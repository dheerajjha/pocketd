package dev.pocketd.app.ui

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.LifecycleEventEffect
import java.util.Locale

/** The phone's own voice, for the brief. */
class ReadAloud(context: Context) {
    var isReady by mutableStateOf(false)
        private set
    var isSpeaking by mutableStateOf(false)
        private set
    private val engine: TextToSpeech

    init {
        var made: TextToSpeech? = null
        made = TextToSpeech(context.applicationContext) { status ->
            // A phone can have no voice for its language. The button is then left out rather than silent.
            val locale = context.resources.configuration.locales[0]
            val tts = made ?: return@TextToSpeech
            if (status == TextToSpeech.SUCCESS) {
                val voice = tts.voices.orEmpty().filter { !it.isNetworkConnectionRequired && it.locale.language == locale.language && TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty() }
                    .maxByOrNull { (if (it.locale.country == locale.country) 1000 else 0) + it.quality }
                isReady = voice != null && tts.setVoice(voice) == TextToSpeech.SUCCESS
            }
        }
        engine = made
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) { isSpeaking = true }
            override fun onDone(id: String?) { isSpeaking = false }
            @Deprecated("Deprecated in Java") override fun onError(id: String?) { isSpeaking = false }
            override fun onStop(id: String?, interrupted: Boolean) { isSpeaking = false }
        })
    }

    fun speak(text: String) { if (isReady && engine.voice?.isNetworkConnectionRequired == false && engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "brief") == TextToSpeech.SUCCESS) isSpeaking = true }
    fun stop() { engine.stop(); isSpeaking = false }
    fun close() = engine.shutdown()
}

@Composable
fun rememberReadAloud(): ReadAloud {
    val context = LocalContext.current
    val reader = remember { ReadAloud(context) }
    DisposableEffect(reader) { onDispose { reader.close() } }
    LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_STOP) { reader.stop() }
    return reader
}

/**
 * Speech to text on this phone and nowhere else. Android can also send speech to a server, and doesn't say which it is
 * doing, so where the on-device recogniser is missing there is no microphone button at all.
 */
class Dictation(private val context: Context) {
    val isAvailable = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(context)

    enum class Phase { IDLE, LISTENING, FINISHING }
    enum class Problem { NOTHING_HEARD, LANGUAGE, OTHER }

    var phase by mutableStateOf(Phase.IDLE)
        private set
    var level by mutableFloatStateOf(0f)
        private set

    private var recognizer: SpeechRecognizer? = null

    /** [onWords] gets each guess and then, once, the final words. Only those may be sent. */
    fun start(onWords: (String, isFinal: Boolean) -> Unit, onProblem: (Problem) -> Unit) {
        if (!isAvailable || phase != Phase.IDLE || Build.VERSION.SDK_INT < 31) return
        val request = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM).putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, context.resources.configuration.locales[0].toLanguageTag())
        val made = runCatching { SpeechRecognizer.createOnDeviceSpeechRecognizer(context) }.getOrElse { onProblem(Problem.OTHER); return }
        recognizer = made
        made.setRecognitionListener(object : RecognitionListener {
            private fun words(results: Bundle?) = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty().trim()
            override fun onReadyForSpeech(params: Bundle?) = Unit
            override fun onBeginningOfSpeech() = Unit
            override fun onRmsChanged(decibels: Float) { if (recognizer === made) level = (decibels / 10f).coerceIn(0f, 1f) }
            override fun onBufferReceived(buffer: ByteArray?) = Unit
            override fun onEndOfSpeech() { if (recognizer === made && phase == Phase.LISTENING) phase = Phase.FINISHING }
            override fun onPartialResults(results: Bundle?) { if (recognizer === made) words(results).let { if (it.isNotEmpty()) onWords(it, false) } }
            override fun onResults(results: Bundle?) { if (recognizer !== made) return; val said = words(results); close(); if (said.isEmpty()) onProblem(Problem.NOTHING_HEARD) else onWords(said, true) }
            override fun onEvent(type: Int, params: Bundle?) = Unit
            override fun onError(error: Int) {
                if (recognizer !== made) return
                val problem = when (error) { SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> Problem.NOTHING_HEARD; SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE, SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED -> Problem.LANGUAGE; else -> Problem.OTHER }
                if (problem == Problem.LANGUAGE && Build.VERSION.SDK_INT >= 33) runCatching { made.triggerModelDownload(request) }
                close(); onProblem(problem)
            }
        })
        phase = Phase.LISTENING
        runCatching { made.startListening(request) }.onFailure { close(); onProblem(Problem.OTHER) }
    }

    fun finish() { if (phase == Phase.LISTENING) { phase = Phase.FINISHING; recognizer?.stopListening() } }
    fun close() { val old = recognizer; recognizer = null; old?.destroy(); phase = Phase.IDLE; level = 0f }
}

@Composable
fun rememberDictation(): Dictation {
    val context = LocalContext.current
    val dictation = remember { Dictation(context) }
    DisposableEffect(dictation) { onDispose { dictation.close() } }
    androidx.compose.runtime.LaunchedEffect(dictation.phase) {
        if (dictation.phase == Dictation.Phase.FINISHING) { kotlinx.coroutines.delay(8000); dictation.close() }
    }
    LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_STOP) { dictation.close() }
    return dictation
}
