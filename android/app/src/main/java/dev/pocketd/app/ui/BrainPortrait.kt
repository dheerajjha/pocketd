package dev.pocketd.app.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** A model keeps its colour and silhouette from the first download to the little button on Today. */
private fun colour(id: String) = when (id) {
    "gemma-4-e2b", "ask" -> Cyan
    "gemma-4-e4b" -> Color(0xFFC6A2FF)
    "smollm2-360m" -> Color(0xFFFFBA58)
    "smolvlm2-500m" -> Color(0xFF63FFBB)
    else -> Color.hsv((id.hashCode() and Int.MAX_VALUE) % 360f, .6f, 1f)
}

/** The contours meet the portrait at the centre. They settle once and only move again as bytes arrive. */
@Composable
fun BrainSky(id: String, progress: Float?) {
    val tint = colour(id)
    val offset by animateFloatAsState(progress ?: 0f, spring(.92f, 85f), label = "contour")
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxWidth().height(146.dp)) {
            val h = size.height
            val w = size.width
            halo(center, h * .9f, tint, .24f)
            val ink = Brush.horizontalGradient(listOf(tint.copy(0f), tint, tint.copy(0f)))
            repeat(17) { i ->
                val d = (i - 8) / 8f
                val y = h * (.5f + .18f * d)
                val lift = h * (.22f - .32f * d + .08f * sin(2f * PI.toFloat() * offset))
                val path = Path().apply {
                    moveTo(0f, y)
                    cubicTo(w * .18f, y + lift, w * .26f, y - lift, w * .5f, y)
                    cubicTo(w * .74f, y + lift, w * .82f, y - lift, w, y)
                }
                drawPath(path, ink, alpha = if (i == 8) .8f else .32f, style = Stroke(if (i == 8) 1.5.dp.toPx() else .8.dp.toPx()))
            }
        }
        BrainPortrait(id, 140.dp, progress)
    }
}

@Composable
fun BrainPortrait(id: String, size: Dp, progress: Float? = null) {
    val detailed = size >= 60.dp
    val fraction by animateFloatAsState(progress ?: 0f, spring(.95f, 140f), label = "download")
    val enter = remember(id) { Animatable(if (detailed) .64f else 1f) }
    LaunchedEffect(id) { if (enter.value != 1f) enter.animateTo(1f, spring(.63f, 185f)) }
    val tint = colour(id)
    Canvas(Modifier.size(size)) {
        val r = this.size.minDimension / 2
        val fill = fraction.coerceIn(0f, 1f)
        drawCircle(Night, r)
        halo(center, r, tint, .36f)
        drawCircle(tint.copy(.3f), .98f * r, style = Stroke(.016f * r))
        val seed = id.hashCode() and Int.MAX_VALUE
        if (detailed) repeat(34) { i ->
            val at = polar(r * (.62f + ((seed % 23 + i * 7) % 23) * .014f), (seed % 180) + i * 137.5f)
            drawCircle(tint.copy(.64f), r * (if (i % 6 == 0) .018f else .007f), at)
        }
        scale(enter.value * (if (progress == null) 1f else .78f + .22f * fill)) {
            when (id) {
                "gemma-4-e2b" -> prism(r, tint)
                "gemma-4-e4b" -> planet(r, tint)
                "smollm2-360m" -> bolt(r, tint)
                "smolvlm2-500m" -> aperture(r, tint)
                "ask" -> spark(center, .68f * r, tint)
                else -> constellation(r, tint, seed)
            }
        }
        if (progress != null) {
            val dot = polar(.93f * r, 360f * fill - 90)
            drawArc(tint, -90f, 360f * fill, false, center - Offset(r, r) * .93f, Size(r, r) * 1.86f, style = Stroke(r * .10f, cap = StrokeCap.Round))
            halo(dot, r * .22f, tint, .65f)
            drawCircle(Color.White, r * .052f, dot)
        }
    }
}

private fun DrawScope.polar(radius: Float, degrees: Float): Offset {
    val angle = degrees * PI / 180
    return center + Offset(cos(angle).toFloat(), sin(angle).toFloat()) * radius
}

private fun face(points: List<Offset>) = Path().apply {
    moveTo(points.first().x, points.first().y)
    for (i in 1 until points.size) lineTo(points[i].x, points[i].y)
    close()
}

private fun DrawScope.prism(r: Float, tint: Color) {
    val top = center - Offset(0f, .75f * r)
    val base = center + Offset(0f, .75f * r)
    val edge = listOf(Offset(-.56f, 0f), Offset(-.22f, -.28f), Offset(.34f, -.2f), Offset(.56f, 0f), Offset(.22f, .27f), Offset(-.34f, .19f)).map { center + it * r }
    val deep = Color(0xFF0664A4)
    for (i in edge.indices) {
        val apex = if (i < 3) top else base
        val a = edge[i]
        val b = edge[(i + 1) % edge.size]
        val light = when (i) { 0, 4 -> Color.White; 1, 5 -> tint; else -> deep }
        val dark = when (i) { 0, 4 -> tint; 1, 5 -> deep; else -> Night }
        val facet = face(listOf(apex, a, b))
        drawPath(facet, Brush.linearGradient(listOf(light, dark), apex, a))
        drawPath(facet, Color.White.copy(.7f), style = Stroke(.012f * r))
        drawPath(face(listOf(center, a, b)), Brush.linearGradient(listOf(if (i % 2 == 0) Color.White else tint, deep), a, b))
    }
    spark(edge[1], r * .21f, Color.White)
    spark(edge[4], r * .12f, tint)
}

private fun DrawScope.planet(r: Float, tint: Color) = rotate(-25f) {
    val rings = center - Offset(.86f, .195f) * r
    val orbit = Size(1.72f, .39f) * r
    drawOval(tint.copy(.8f), rings, orbit, style = Stroke(.043f * r))
    drawCircle(Brush.radialGradient(listOf(Color.White, tint, Color(0xFF6635BA), Night), center - Offset(.24f, .35f) * r, .86f * r), r * .56f)
    drawCircle(tint, .56f * r, style = Stroke(.014f * r))
    drawArc(Night.copy(.7f), 0f, 180f, false, rings + Offset(0f, .055f * r), orbit, style = Stroke(.06f * r))
    drawArc(Brush.horizontalGradient(listOf(tint, Color.White, tint)), 0f, 180f, false, rings, orbit, style = Stroke(.055f * r))
    val moon = polar(.79f * r, -33f)
    halo(moon, r * .18f, tint, .74f)
    drawCircle(Color.White, .067f * r, moon)
}

private fun DrawScope.bolt(r: Float, tint: Color) {
    fun p(x: Float, y: Float) = center + Offset(x, y) * r
    rotate(-18f) {
        for (i in 0..2) {
            val length = .72f - i * .08f
            val y = .11f * (i - 1)
            drawLine(tint.copy(.75f), p(-length, y), p(length, y), r * .035f, StrokeCap.Round)
        }
    }
    val points = face(listOf(p(.39f, -.76f), p(-.53f, .11f), p(-.06f, .15f), p(-.32f, .74f), p(.54f, -.16f), p(.08f, -.16f)))
    drawPath(points, Night, style = Stroke(.12f * r))
    drawPath(points, Brush.linearGradient(listOf(Color.White, tint, Color(0xFFFF682B)), p(-.2f, -.51f), p(.35f, .5f)))
    drawPath(face(listOf(p(.39f, -.76f), p(-.53f, .11f), p(-.16f, -.01f))), Color.White.copy(.85f))
    spark(p(.4f, -.72f), r * .13f, tint)
}

private fun DrawScope.aperture(r: Float, tint: Color) {
    drawCircle(Night, .7f * r)
    drawCircle(tint, .7f * r, style = Stroke(.022f * r))
    repeat(7) { i ->
        rotate(i * (360f / 7)) {
            val a = polar(r * .65f, 3f)
            val b = polar(r * .65f, 51f)
            val blade = face(listOf(a, b, polar(.31f * r, 114f), polar(.31f * r, 68f)))
            drawPath(blade, Brush.linearGradient(listOf(tint, Color(0xFF007164)), a, center))
            drawPath(blade, Night, style = Stroke(.014f * r))
        }
    }
    halo(center, r * .29f, tint, .76f)
    drawCircle(Color.White, r * .08f, center - Offset(.07f, .09f) * r)
}

private fun DrawScope.constellation(r: Float, tint: Color, seed: Int) {
    val n = 5 + (seed % 5)
    val points = List(n) { i -> polar((.46f + ((seed ushr (i * 3)) and 7) * .038f) * r, seed % 90 + i * 360f / n) }
    for ((index, p) in points.withIndex()) {
        drawLine(tint, p, points[(index + 2) % n], .026f * r)
        drawCircle(Color.White, .05f * r, p)
    }
    spark(center, .28f * r, tint)
}

private fun DrawScope.spark(at: Offset, radius: Float, tint: Color) {
    halo(at, radius, tint, .85f)
    repeat(4) { i ->
        rotate(i * 90f, at) {
            val path = Path().apply {
                moveTo(at.x, at.y - radius)
                quadraticTo(at.x + .1f * radius, at.y - .1f * radius, at.x + radius, at.y)
                lineTo(at.x, at.y)
                close()
            }
            drawPath(path, if (i % 2 == 0) Color.White else tint)
        }
    }
}
