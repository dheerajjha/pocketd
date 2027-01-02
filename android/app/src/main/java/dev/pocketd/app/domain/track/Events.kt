package dev.pocketd.app.domain.track

import dev.pocketd.app.domain.chat.AnswerReport
import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.server.RequestLogEntry

/**
 * Something Pocketd may report. The names and properties are the iPhone app's (docs/ANALYTICS.md), so one chart covers
 * both. Values are closed sets, counts and times: never a question, an answer, an address, or anything from a calendar,
 * a reminder or a health reading.
 */
class Event private constructor(val name: String, val properties: Map<String, Any> = emptyMap()) {
    companion object {
        fun appForegrounded() = Event("app_foregrounded")
        fun appOpened(first: Boolean) = Event("app_opened", mapOf("is_first_launch" to first))
        fun screenViewed(screen: Screen) = Event("screen_viewed", mapOf("screen" to screen.wire))
        fun firstValueReached(seconds: Double) = Event("first_value_reached", mapOf("action" to "external_client", "seconds_since_install" to seconds))
        fun featureUsed(feature: String, surface: String) = Event("feature_used", mapOf("feature" to feature, "surface" to surface))
        fun paywallViewed(trigger: String) = offer(Offer.VIEWED, trigger)
        fun offer(step: Offer, trigger: String) = Event(step.wire, buildMap {
            put("trigger", trigger); put("placement", if (trigger == "onboarding") "onboarding" else "sheet")
            put("surface", "phone"); put("flow_version", 1); put("variant", "baseline")
            when (step) {
                Offer.BLOCKED -> { put("gate", trigger); put("kind", "feature"); put("period", "none"); put("action", "denied") }
                Offer.READY, Offer.RECOVERED -> { put("catalog_state", "ready"); put("option_count", 1); put("retry", step == Offer.RECOVERED); put("selected_plan", "lifetime") }
                Offer.UNAVAILABLE -> put("catalog_state", "empty")
                Offer.CLOSED, Offer.SWIPED -> put("exit", if (step == Offer.CLOSED) "close" else "swipe")
                Offer.CTA -> put("selection_method", "fixed")
                Offer.MISSING -> put("reason", "unavailable")
                else -> Unit
            }
        })
        fun planSelected() = Event("plan_selected", mapOf("selected_plan" to "lifetime"))
        fun restoreStarted() = Event("restore_started")
        fun restoreCompleted(outcome: String, code: Int = 0) = Event("restore_completed", mapOf("outcome" to outcome, "error_code" to code))
        fun permissionPrompted(permission: String) = Event("permission_prompted", mapOf("permission" to permission))
        fun permissionResult(permission: String, outcome: String) = Event("permission_result", mapOf("permission" to permission, "outcome" to outcome))
        fun settingChanged(setting: String, enabled: Boolean) = Event("setting_changed", mapOf("setting" to setting, "enabled" to enabled))
        fun shareUsed(kind: String) = Event("share_used", mapOf("kind" to kind))
        fun errorShown(area: String, code: Int) = Event("error_shown", mapOf("area" to area, "error_code" to code))
        fun onboardingStep(step: String) = Event("onboarding_step_viewed", mapOf("step" to step))
        fun onboardingCompleted(via: String) = Event("onboarding_completed", mapOf("via" to via, "destination" to "today"))
        fun downloadStarted(model: String, bytes: Long) = Event("model_download_started", mapOf("model_id" to model, "size_bytes" to bytes))
        fun downloadCompleted(model: String, seconds: Double) = Event("model_download_completed", mapOf("model_id" to model, "duration_s" to seconds))
        fun downloadCancelled(model: String, percent: Int) = Event("model_download_cancelled", mapOf("model_id" to model, "percent_complete" to percent))
        fun downloadFailed(model: String, reason: String) = Event("model_download_failed", mapOf("model_id" to model, "reason" to reason))
        fun loadSucceeded(model: String, ram: String, millis: Long) = Event("model_load_succeeded", mapOf("model_id" to model, "ram_class" to ram, "load_ms" to millis))
        fun loadFailed(model: String, ram: String, reason: String) = Event("model_load_failed", mapOf("model_id" to model, "ram_class" to ram, "reason" to reason))
        fun chatMessageSent(model: String) = Event("chat_message_sent", mapOf("model_id" to model))
        fun answerFinished(report: AnswerReport) = Event("answer_finished", report.properties)
        fun serverStarted() = Event("server_started")
        fun serverStopped(seconds: Double) = Event("server_stopped", mapOf("served_s" to seconds))
        fun clientConnected(external: Boolean, dialect: String) = Event(if (external) "external_client_connected" else "on_device_client_connected", mapOf("dialect" to dialect))
        fun abilityEnabled(ability: String, source: String) = Event("ability_enabled", mapOf("ability" to ability, "source" to source))
        fun abilityDisabled(ability: String) = Event("ability_disabled", mapOf("ability" to ability))
        fun offerShown(ability: String) = Event("ability_offer_shown", mapOf("ability" to ability))
        fun offerAccepted(ability: String) = Event("ability_offer_accepted", mapOf("ability" to ability))
        fun taskRan(kind: String, context: String) = Event("scheduled_task_ran", mapOf("kind" to kind, "context" to context))
        fun taskLapsed(kind: String) = Event("scheduled_task_lapsed", mapOf("kind" to kind))
        fun briefGenerated(manual: Boolean, millis: Long) = Event("brief_generated", mapOf("source" to if (manual) "manual" else "auto", "duration_ms" to millis))
        fun briefReadAloud() = Event("brief_read_aloud")
        fun voiceAskUsed() = Event("voice_ask_used")
        fun answerFeedback(positive: Boolean) = Event("answer_feedback", mapOf("positive" to positive))
        fun routineCreated(template: String) = Event("routine_created", mapOf("template" to template))
        fun tileTapped(tile: String) = Event("today_tile_tapped", mapOf("tile" to tile))
        fun purchase(step: String) = Event("purchase_$step", mapOf("purchase_entry" to "in_app"))
    }

    enum class Offer(val wire: String) {
        REQUESTED("paywall_requested"), VIEWED("paywall_viewed"), BLOCKED("pro_feature_blocked"), READY("paywall_offer_ready"), RECOVERED("paywall_offer_ready"), UNAVAILABLE("paywall_unavailable_shown"),
        RETRY("paywall_products_retried"), CLOSED("paywall_dismissed"), SWIPED("paywall_dismissed"), CTA("purchase_cta_tapped"), MISSING("checkout_blocked"),
    }

    enum class Screen(val wire: String) {
        ONBOARDING("onboarding"), TODAY("today"), ASK("ask"), ROUTINES("routines"), YOU("you"), DAY("day"), REMINDERS("reminders"), SLEEP("sleep"), ACTIVITY("activity"),
        ROUTINE_RESULT("routine_result"), BRAIN("brain"), ADD_BRAIN("add_brain"), BRAIN_ADVANCED("brain_advanced"), DEVICES("devices"), DESK_MODE("desk_mode"),
        PRIVACY("privacy"), PRIVACY_DETAILS("privacy_details"), SETTINGS("settings"), INSTRUCTIONS("instructions"), DIAGNOSTICS("diagnostics"),
    }
}

object Schema {
    /** Sent with every event. Not one of them is about a person's day. */
    val context = setOf("install_env", "plan", "is_pro", "appearance", "dynamic_type", "notification_status", "notifications_authorised", "install_age_days", "platform")

    /** Names no event may ever carry, whatever its value. */
    val forbidden = setOf(
        "prompt", "message", "text", "content", "completion", "response", "answer", "conversation", "transcript", "input", "output", "query", "address", "host", "ip",
        "hostname", "url", "endpoint", "filename", "file_name", "path", "email", "name", "user_name", "username", "api_key", "key", "token", "error_message", "device_model",
        "steps", "heart_rate", "sleep", "workout", "calendar", "reminder", "event_title",
    )

    fun ramClass(bytes: Long): String = (bytes / 1_073_741_824.0).let { gb -> when { gb < 3.5 -> "3gb"; gb < 5 -> "4gb"; gb < 7 -> "6gb"; gb < 9 -> "8gb"; gb < 13 -> "12gb"; else -> "16gb_plus" } }

    fun installAge(days: Long): String = when (days) { 0L -> "day_0"; in 1..6 -> "days_1_6"; in 7..29 -> "days_7_29"; in 30..89 -> "days_30_89"; else -> "days_90_plus" }

    /** A searched model's id contains the publisher and file name. Neither belongs in usage data. */
    fun safeProperties(event: Event): Map<String, Any> = event.properties.mapValues { (name, value) ->
        if (name == "model_id" && value != "phone" && ModelCatalog.find(value.toString()) == null) "custom" else value
    }
}

/** Turns the request log into at most one event per finished answer. A 200 isn't enough: the brain has to have reached its own end. */
class RequestObserver {
    private val handled = mutableSetOf<java.util.UUID>()

    /** Newly finished answers, as whether another device asked and in which dialect. */
    fun finished(entries: List<RequestLogEntry>): List<Pair<Boolean, String>> {
        handled.retainAll(entries.map { it.id }.toSet())
        return entries.asReversed().filter { it.status != 0 && handled.add(it.id) }.mapNotNull { entry ->
            val dialect = when { entry.path.startsWith("/v1/") -> "openai"; entry.path.startsWith("/api/") -> "ollama"; else -> return@mapNotNull null }
            if (!entry.generationCompleted || entry.status !in 200..299 || entry.clientAddress == null) null else !isLoopback(entry.clientAddress) to dialect
        }
    }

    companion object {
        fun isLoopback(address: String) = address.trim().lowercase().removePrefix("::ffff:").let { it.startsWith("127.") || it == "::1" || it == "0:0:0:0:0:0:0:1" || it == "localhost" }
    }
}
