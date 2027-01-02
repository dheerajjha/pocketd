package dev.pocketd.app.data

import android.os.Build
import dev.pocketd.app.BuildConfig
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * What Pocketd has been doing, for somebody to copy when it goes wrong. The entries are fixed shapes with nowhere to
 * put a title, a question or an answer, so the page can promise there is none without anything being filtered.
 */
class Diagnostics {
    enum class What(val text: String) {
        LOADED("brain loaded"), LOAD_FAILED("brain failed to load"), RELEASED("brain released"), DOWNLOADED("brain downloaded"), DOWNLOAD_FAILED("download failed"),
        SERVER_ON("server listening"), SERVER_OFF("server stopped"), SERVER_FAILED("server failed"), CONDITION("condition"), READ("read"), CHANGED("changed"), REFUSED("refused"),
        ANSWERED("answered"), ANSWER_FAILED("answer failed"), PERMISSION("permission"), ROUTINE("routine ran"), ALARM("alarm set"),
    }

    private val entries = ArrayDeque<String>()
    private val stamp = DateTimeFormatter.ofPattern("MM-dd HH:mm:ss").withZone(ZoneOffset.UTC)

    /** [detail] is a brain's id, one of the app's own fixed words, or a number. Never anything somebody wrote. */
    @Synchronized
    fun note(what: What, detail: String = "", millis: Long? = null) {
        entries.addLast(listOfNotNull(stamp.format(Instant.now()), what.text, detail.ifEmpty { null }, millis?.let { "$it ms" }).joinToString("  "))
        while (entries.size > CAPACITY) entries.removeFirst()
    }

    @Synchronized fun clear() = entries.clear()

    @Synchronized
    fun export(brain: String?, context: Int): String = if (entries.isEmpty()) "" else
        (listOf("Pocketd ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})", "Android ${Build.VERSION.RELEASE}, API ${Build.VERSION.SDK_INT}, ${Build.SUPPORTED_ABIS.first()}", "brain ${brain ?: "none"}, context $context", "times are UTC", "") + entries).joinToString("\n")

    companion object { const val CAPACITY = 300 }
}
