package dev.pocketd.app.ui

import android.animation.ValueAnimator
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.server.RequestLog
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

private val Mist = Color(0xFF90B2BE)
private val Ice = Color(0xFFE3FEFF)

/** A twelve-hour dial next to the local time on a saved routine. */
@Composable
fun RoutineDial(time: java.time.LocalTime, active: Boolean) {
    val hand = if (active) Cyan else Mist
    val entered = remember { Animatable(0f) }
    LaunchedEffect(time) { entered.snapTo(0f); entered.animateTo(1f, spring(.7f, 120f)) }
    Canvas(Modifier.size(64.dp).background(Night, Corner.pill)) {
        val r = size.minDimension / 2
        halo(center, r, hand, .16f)
        repeat(60) { i ->
            rotate(6f * i) {
                val major = i % 5 == 0
                drawLine(if (major) hand else Mist.copy(.32f), center - Offset(0f, r * .87f), center - Offset(0f, r * if (major) .74f else .82f), if (major) 1.5.dp.toPx() else .75.dp.toPx(), StrokeCap.Round)
            }
        }
        fun needle(angle: Float, length: Float, tint: Color) {
            rotate(angle - 60f * (1f - entered.value)) { drawLine(tint, center, center - Offset(0f, r * length), 2.6.dp.toPx(), StrokeCap.Round) }
        }
        needle(time.hour * 30f + time.minute * .5f, .44f, Ice)
        needle(time.minute * 6f, .67f, hand)
        drawCircle(hand, r * .095f)
    }
}

/** A short spring on arrival, then the emblem rests. */
@Composable
fun Emblem(icon: androidx.compose.ui.graphics.vector.ImageVector) {
    val grow = remember { Animatable(.4f) }
    LaunchedEffect(icon) { grow.animateTo(1f, spring(.57f, 170f)) }
    val ink = Pd.colors.accent
    val fill = Pd.colors.accentSoft
    Box(Modifier.size(96.dp), Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val r = size.minDimension / 2 * grow.value
            drawCircle(fill, .75f * r)
            drawCircle(ink.copy(.2f), .92f * r, style = Stroke(1.dp.toPx()))
            drawArc(ink, 188f, 108f * grow.value, false, center - Offset(r, r) * .92f, Size(r, r) * 1.84f, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round))
            drawCircle(ink, r * .09f, center - Offset(0f, r * .92f))
        }
        Icon(icon, null, Modifier.size(38.dp).graphicsLayer { scaleX = grow.value; scaleY = grow.value }, ink)
    }
}

/** Time of arrival and length are enough to draw an answer. Even here on its own screen the phone never
 * shows a word of somebody else's conversation. One bright mark per piece, in the order it left the socket. */
private class Flight(val at: Long, val incoming: Boolean, val width: Int) {
    val duration = if (incoming) 560_000_000L else 825_000_000L
}

@Composable
fun PocketArc(
    modifier: Modifier,
    lit: Boolean = true,
    log: RequestLog? = null,
    onPower: (() -> Unit)? = null,
    checked: Boolean = lit,
) {
    val owner = LocalLifecycleOwner.current
    val light by animateFloatAsState(if (lit) 1f else 0f, spring(0.84f, 180f), label = "power")
    val enter = remember { Animatable(0f) }
    LaunchedEffect(Unit) { enter.animateTo(1f, spring(0.79f, 94f)) }
    val flights = remember(log) { ArrayDeque<Flight>() }
    var frame by remember(log) { mutableLongStateOf(0L) }
    LaunchedEffect(log, owner) {
        if (log == null) return@LaunchedEffect
        owner.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            flights.clear()
            var rendering: Job? = null
            log.pulses.collect { pulse ->
                if (!ValueAnimator.areAnimatorsEnabled()) return@collect
                if (flights.size >= 32) flights.removeFirst()
                flights.addLast(Flight(System.nanoTime(), pulse.pieces == 0, pulse.width))
                if (rendering?.isActive != true) rendering = launch {
                    // No ticker when idle, even in Desk mode.
                    while (flights.isNotEmpty()) withFrameNanos { now ->
                        while (flights.isNotEmpty() && now - flights.first().at >= flights.first().duration) flights.removeFirst()
                        frame = now
                    }
                }
            }
        }
    }
    Box(modifier, contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val f = frame
            val rise = enter.value.coerceIn(0f, 1.04f)
            val power = light.coerceIn(0f, 1f)
            val strong = lerp(Mist, Cyan, 0.12f + 0.88f * power)
            val w = size.width
            val h = size.height
            val unit = minOf(w / 340f, h / 140f)
            val radius = minOf(w * 0.37f, h * 1.12f)
            val height = h * (0.47f + 0.135f * rise)
            val base = h * 0.75f
            val top = Offset(center.x, base - height)
            fun point(t: Float) = Offset(center.x - cos(t * PI).toFloat() * radius, base - sin(t * PI).toFloat() * height)
            fun curve(r: Float, y: Float, tint: Color, thickness: Float, start: Float = 0f, end: Float = 1f) {
                drawArc(tint, 180 + start * 180f, (end - start) * 180f, false, Offset(center.x - r, base - y), Size(r * 2, y * 2), style = Stroke(thickness * unit, cap = StrokeCap.Round))
            }
            // An illuminated dome under the arc. Each successive contour is finer and turns away from the light.
            halo(Offset(center.x, base), radius * 1.25f, strong, 0.035f + power * 0.19f)
            for (i in 1..14) {
                val t = i / 14f
                val a = (1 - t) * (0.11f + power * 0.18f) * rise
                curve(radius * (1 + t * .34f), height * (1 - t * .60f), strong.copy(alpha = a), .75f)
                curve(radius * (1 - t * .34f), height * (1 - t * .72f), strong.copy(alpha = a * .6f), .7f)
            }
            val drawing = .5f * rise.coerceAtMost(1f)
            for ((stroke, alpha) in listOf(24f to .035f, 12f to .065f, 6f to .16f, 2.6f to .94f)) {
                curve(radius, height, strong.copy(alpha = alpha * (.5f + power * .5f)), stroke, .5f - drawing, .5f + drawing)
            }
            curve(radius, height, Ice.copy(alpha = .42f * power), 1.25f, .5f - drawing, .5f + drawing)
            for (i in 0..48) {
                val t = i / 48f
                val p = point(t)
                val n = (p - Offset(center.x, base)).let { it / it.getDistance() }
                drawLine(strong.copy(alpha = .42f * rise), p + n * (7f * unit), p + n * ((if (i % 4 == 0) 11f else 8f) * unit), unit, StrokeCap.Round)
            }
            halo(top, 38f * unit, Cyan, .25f + power * .42f)
            drawCircle(Cyan.copy(alpha = .23f), 12f * unit, top, style = Stroke(unit))
            drawCircle(Cyan, (5f + power * 2f) * unit, top)
            drawCircle(Ice, 2.6f * unit * power, top)
            var left = 0f
            var right = 0f
            for (flight in flights) {
                val fraction = (f - flight.at).toFloat() / flight.duration
                if (fraction !in 0f..1f) continue
                val t = if (flight.incoming) 1f - fraction else fraction
                val sign = if (flight.incoming) 1 else -1
                val head = point(t)
                val length = if (flight.incoming) .18f else .015f + flight.width * .004f
                val color = if (flight.incoming) Color.White else Cyan
                val alpha = minOf(1f, (1 - fraction) * 10)
                halo(head, (if (flight.incoming) 40 else 21) * unit, color, .55f * alpha)
                repeat(8) { i ->
                    val t0 = (t + sign * length * i / 8).coerceIn(0f, 1f)
                    val t1 = (t + sign * length * (i + 1) / 8).coerceIn(0f, 1f)
                    curve(radius, height, color.copy(alpha = (1 - i / 8f) * alpha), if (flight.incoming) 7f else 5f, t0, t1)
                }
                drawCircle(Color.White.copy(alpha = alpha), (if (flight.incoming) 6f else 3.4f) * unit, head)
                if (flight.incoming) left = maxOf(left, fraction) else right = maxOf(right, fraction)
            }
            device(point(0f), unit, true, strong, left)
            device(point(1f), unit, false, strong, right)
        }
        if (onPower != null) {
            val haptics = LocalHapticFeedback.current
            val scale by animateFloatAsState(if (checked) 1f else .92f, spring(.48f, 380f), label = "switch")
            Box(
                Modifier.graphicsLayer { translationY = size.height * .32f; scaleX = scale; scaleY = scale }
                    .size(70.dp).clip(Corner.pill).background(lerp(Color(0xFF142733), Cyan, light.coerceIn(0f, 1f)))
                    .border(1.dp, lerp(Mist.copy(alpha = .5f), Ice, light.coerceIn(0f, 1f)), Corner.pill)
                    .toggleable(checked, role = Role.Switch) {
                        haptics.performHapticFeedback(if (it) HapticFeedbackType.ToggleOn else HapticFeedbackType.ToggleOff)
                        onPower()
                    }, Alignment.Center,
            ) {
                Icon(Icons.Rounded.PowerSettingsNew, stringResource(R.string.allow_other_devices), Modifier.size(34.dp), if (lit) Night else Ice)
            }
        }
    }
}

internal fun DrawScope.halo(at: Offset, radius: Float, color: Color, strength: Float) {
    if (radius <= 0 || strength <= 0f) return
    drawCircle(Brush.radialGradient(listOf(color.copy(alpha = strength), color.copy(alpha = 0f)), at, radius), radius, at)
}

private fun DrawScope.device(at: Offset, unit: Float, phone: Boolean, tint: Color, arrival: Float) {
    fun p(x: Int, y: Int) = at + Offset(x * unit, y * unit)
    halo(at, (37f + arrival * 14) * unit, tint, .28f + .45f * arrival)
    drawCircle(Night, 22f * unit, at)
    drawCircle(tint, 22f * unit, at, style = Stroke((1f + arrival) * unit))
    val x = if (phone) 6 else 9
    val y = if (phone) 10 else 6
    drawRoundRect(Ice, p(-x, -y - 1), Size(2f * x * unit, 2f * y * unit), CornerRadius(2f * unit), style = Stroke(1.8f * unit))
    val bottom = if (phone) 6 else 8
    val half = if (phone) 1 else 11
    drawLine(Ice, p(-half, bottom), p(half, bottom), 1.8f * unit, StrokeCap.Round)
}

