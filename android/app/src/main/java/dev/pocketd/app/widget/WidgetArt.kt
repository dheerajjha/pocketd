package dev.pocketd.app.widget

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.Shader
import androidx.core.graphics.createBitmap
import java.time.LocalTime

/** Small, text-free artwork for the launcher. Time and contents stay in accessible Glance text. */
internal object WidgetArt {
    private const val CYAN = 0xFF36E9FF.toInt()
    private const val ICE = 0xFFF0FEFF.toInt()
    private const val DARK = 0xFF061018.toInt()

    private fun pen(color: Int, thickness: Float = 0f) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = color
        if (thickness > 0) { style = Paint.Style.STROKE; strokeWidth = thickness; strokeCap = Paint.Cap.ROUND }
    }

    private fun Canvas.glow(x: Float, y: Float, r: Float, alpha: Int) {
        val light = Color.argb(alpha, 54, 233, 255)
        val paint = pen(CYAN).apply { shader = RadialGradient(x, y, r, light, 0x0036E9FF, Shader.TileMode.CLAMP) }
        drawCircle(x, y, r, paint)
    }

    /** The same arc as Today meeting its reflection, so a still image never suggests live traffic. */
    fun horizon(): Bitmap = createBitmap(264, 210).apply {
        with(Canvas(this)) {
            glow(132f, 108f, 102f, 92)
            val line = pen(CYAN, 2f)
            for (i in 0..12) {
                line.alpha = 145 - i * 9
                val dx = 19f + i * 5
                val dy = 43f + i * 5
                drawArc(dx, dy, 264 - dx, 219 - dy, 180f, 180f, false, line)
            }
            for (i in 0..7) {
                val x = 17f + i * 12
                line.alpha = 190 - i * 21
                drawLine(x, 120f + i * 6, 264 - x, 120f + i * 6, line)
            }
            drawArc(19f, 43f, 245f, 176f, 180f, 180f, false, pen(CYAN, 4f))
            glow(132f, 43f, 42f, 225)
            drawCircle(132f, 43f, 13f, pen(CYAN))
            drawCircle(132f, 43f, 6f, pen(ICE))
            for (x in listOf(19f, 245f)) drawCircle(x, 109f, 7f, pen(ICE))
        }
    }

    /** A static dial at the next scheduled local time. It never needs a per-minute alarm. */
    fun clock(time: LocalTime): Bitmap = createBitmap(210, 210).apply {
        with(Canvas(this)) {
            drawCircle(105f, 105f, 101f, pen(DARK))
            glow(105f, 105f, 97f, 58)
            val tick = pen(CYAN, 3.2f)
            repeat(60) { i ->
                val hour = i % 5 == 0
                tick.alpha = if (hour) 255 else 115
                tick.strokeWidth = if (hour) 4.8f else 2.4f
                drawLine(105f, 15f, 105f, if (hour) 29f else 21f, tick)
                rotate(6f, 105f, 105f)
            }
            fun hand(angle: Float, length: Float, brush: Paint) {
                save(); rotate(angle, 105f, 105f)
                drawLine(105f, 105f, 105f, 105f - length, brush)
                restore()
            }
            hand(time.hour * 30f + time.minute / 2f, 45f, pen(ICE, 9f))
            hand(time.minute * 6f, 67f, pen(CYAN, 6f))
            drawCircle(105f, 105f, 9f, pen(CYAN))
        }
    }
}
