package dev.pocketd.app.data

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.AggregateGroupByDurationRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import dev.pocketd.app.domain.day.HealthFocus
import dev.pocketd.app.domain.day.HealthArithmetic
import dev.pocketd.app.domain.day.HealthArithmetic.SleepInterval
import dev.pocketd.app.domain.day.AnswerCard.Sample
import dev.pocketd.app.domain.day.Clock
import dev.pocketd.app.domain.day.plain
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Sleep and steps from Health Connect, where Android keeps what every watch and fitness app records. Read only. */
open class HealthSource(private val context: Context) {
    fun permission(focus: HealthFocus) = HealthPermission.getReadPermission(when (focus) {
        HealthFocus.STEPS -> StepsRecord::class
        HealthFocus.SLEEP -> SleepSessionRecord::class
        HealthFocus.WEIGHT -> WeightRecord::class
        HealthFocus.WORKOUTS -> ExerciseSessionRecord::class
        HealthFocus.RESTING_HEART -> RestingHeartRateRecord::class
        HealthFocus.VARIABILITY -> HeartRateVariabilityRmssdRecord::class
        HealthFocus.DISTANCE -> DistanceRecord::class
        HealthFocus.ENERGY -> ActiveCaloriesBurnedRecord::class
        HealthFocus.OXYGEN -> OxygenSaturationRecord::class
        HealthFocus.BREATHS -> RespiratoryRateRecord::class
    })
    /** Setup asks for the Today tiles alone. Other readings are requested individually when asked about. */
    val permissions = setOf(permission(HealthFocus.STEPS), permission(HealthFocus.SLEEP))
    private val supported = HealthFocus.entries.map(::permission).toSet()

    enum class Availability { READY, NEEDS_UPDATE, NONE }

    open val availability: Availability
        get() = when (HealthConnectClient.getSdkStatus(context)) {
            HealthConnectClient.SDK_AVAILABLE -> Availability.READY
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> Availability.NEEDS_UPDATE
            else -> Availability.NONE
        }

    private val client by lazy { HealthConnectClient.getOrCreate(context) }

    open suspend fun granted(): Set<String> = if (availability != Availability.READY) emptySet() else runCatching { client.permissionController.getGrantedPermissions() }.getOrDefault(emptySet()).intersect(supported)

    open suspend fun samples(focus: HealthFocus, clock: Clock): List<Sample> {
        val end = Instant.ofEpochMilli(clock.now)
        val recent = TimeRangeFilter.between(clock.today.minusDays(27).atStartOfDay(clock.zone).toInstant(), end)
        val today = TimeRangeFilter.between(clock.today.atStartOfDay(clock.zone).toInstant(), end)
        return when (focus) {
            HealthFocus.WEIGHT -> client.readRecords(ReadRecordsRequest(WeightRecord::class, recent, ascendingOrder = false, pageSize = 1)).records.map { Sample(it.time.toEpochMilli(), it.weight.inKilograms) }
            HealthFocus.RESTING_HEART -> client.readRecords(ReadRecordsRequest(RestingHeartRateRecord::class, recent, ascendingOrder = false, pageSize = 1)).records.map { Sample(it.time.toEpochMilli(), it.beatsPerMinute.toDouble()) }
            HealthFocus.VARIABILITY -> client.readRecords(ReadRecordsRequest(HeartRateVariabilityRmssdRecord::class, recent, ascendingOrder = false, pageSize = 1)).records.map { Sample(it.time.toEpochMilli(), it.heartRateVariabilityMillis) }
            HealthFocus.OXYGEN -> client.readRecords(ReadRecordsRequest(OxygenSaturationRecord::class, recent, ascendingOrder = false, pageSize = 1)).records.map { Sample(it.time.toEpochMilli(), it.percentage.value) }
            HealthFocus.BREATHS -> client.readRecords(ReadRecordsRequest(RespiratoryRateRecord::class, recent, ascendingOrder = false, pageSize = 1)).records.map { Sample(it.time.toEpochMilli(), it.rate) }
            HealthFocus.WORKOUTS -> client.readRecords(ReadRecordsRequest(ExerciseSessionRecord::class, recent, ascendingOrder = false, pageSize = 7)).records.map {
                Sample(it.startTime.toEpochMilli(), Duration.between(it.startTime, it.endTime).toMinutes().toDouble(), it.title?.let { title -> plain(title) })
            }
            HealthFocus.DISTANCE -> DistanceRecord.DISTANCE_TOTAL.let { metric -> listOfNotNull(client.aggregate(AggregateRequest(setOf(metric), today))[metric]?.let { Sample(clock.now, it.inKilometers) }) }
            HealthFocus.ENERGY -> ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL.let { metric -> listOfNotNull(client.aggregate(AggregateRequest(setOf(metric), today))[metric]?.let { Sample(clock.now, it.inKilocalories) }) }
            else -> emptyList()
        }
    }

    /** Minutes asleep by the day each night ended on, oldest first. */
    open suspend fun nights(today: LocalDate, days: Int, zone: ZoneId): Map<LocalDate, Int> {
        // Include the evening before the first morning.
        val from = today.minusDays(days.toLong()).atTime(12, 0).atZone(zone).toInstant()
        val sessions = pages { token -> client.readRecords(ReadRecordsRequest(SleepSessionRecord::class, TimeRangeFilter.between(from, Instant.now()), ascendingOrder = false, pageToken = token)).let { it.records to it.pageToken } }
        val asleep = setOf(SleepSessionRecord.STAGE_TYPE_SLEEPING, SleepSessionRecord.STAGE_TYPE_LIGHT, SleepSessionRecord.STAGE_TYPE_DEEP, SleepSessionRecord.STAGE_TYPE_REM)
        return HealthArithmetic.sleepMinutes(sessions.flatMap { session ->
            if (session.stages.isEmpty()) listOf(SleepInterval(session.startTime, session.endTime))
            else session.stages.filter { it.stage in asleep }.map { SleepInterval(it.startTime, it.endTime) }
        }, zone)
    }

    /** Steps for each hour of the last [days] days and today. Health Connect removes what two apps both counted. */
    open suspend fun steps(today: LocalDate, days: Int, zone: ZoneId): Map<LocalDate, IntArray> {
        val from = today.minusDays(days.toLong()).atStartOfDay(zone).toInstant()
        val hours = client.aggregateGroupByDuration(AggregateGroupByDurationRequest(setOf(StepsRecord.COUNT_TOTAL), TimeRangeFilter.between(from, Instant.now()), Duration.ofHours(1)))
        return HealthArithmetic.hourlySteps(hours.map { hour ->
            HealthArithmetic.StepHour(hour.startTime, hour.result[StepsRecord.COUNT_TOTAL], hour.result.dataOrigins.isNotEmpty())
        }, zone)
    }

    private suspend fun <T> pages(read: suspend (String?) -> Pair<List<T>, String?>): List<T> {
        val all = mutableListOf<T>()
        var token: String? = null
        do { val (records, next) = read(token); all += records; token = next } while (token != null && all.size < 5000)
        return all
    }
}
