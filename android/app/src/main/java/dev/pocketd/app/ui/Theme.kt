package dev.pocketd.app.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

/** Cyan light on ink. The same hue needs a much darker value for text on a white page. */
val Cyan = Color(0xFF36E9FF)
val Night = Color(0xFF061018)

@Immutable
data class Palette(
    val canvas: Color, val canvasTop: Color, val card: Color, val stroke: Color, val chip: Color, val fill: Color, val fillPill: Color, val float: Color,
    val ink: Color, val inkSecondary: Color, val inkTertiary: Color,
    val accent: Color, val accentSoft: Color, val accentTile: Color, val onAccent: Color,
    val positive: Color, val positiveSoft: Color, val caution: Color, val cautionSoft: Color, val danger: Color, val dangerSoft: Color,
    val avatar: Color, val onAvatar: Color, val primary: Color, val onPrimary: Color, val track: Color, val isDark: Boolean,
) {
    val progress = listOf(Color(0xFF0096AC), if (isDark) Cyan else Color(0xFF00C8DC))
}

private val Light = Palette(
    canvas = Color(0xFFF3F7F9), canvasTop = Color(0xFFE3F7FA), card = Color.White, stroke = Color(0xFFDDE6EA), chip = Color(0xFFF1F6F8), fill = Color(0xFFE5EDF0), fillPill = Color(0xFFE6F8FA), float = Color.White,
    ink = Color(0xFF07131B), inkSecondary = Color(0xFF485F6A), inkTertiary = Color(0xFF5F727B),
    accent = Color(0xFF006979), accentSoft = Color(0xFFD4F7FB), accentTile = Color(0xFFDBF7FA), onAccent = Color.White,
    positive = Color(0xFF006575), positiveSoft = Color(0xFFD4F7FB), caution = Color(0xFF89500F), cautionSoft = Color(0xFFFFF1D8), danger = Color(0xFFAC3332), dangerSoft = Color(0xFFFFE6E3),
    avatar = Night, onAvatar = Cyan, primary = Night, onPrimary = Color.White, track = Color(0xFFD2E1E6), isDark = false,
)

private val Dark = Palette(
    canvas = Color(0xFF030709), canvasTop = Color(0xFF0D2029), card = Color(0xFF10181D), stroke = Color(0xFF243137), chip = Color(0xFF17232A), fill = Color(0xFF1B292F), fillPill = Color(0xFF16323B), float = Color(0xFF172127),
    ink = Color(0xFFF2FAFF), inkSecondary = Color(0xFFA8BBC3), inkTertiary = Color(0xFF90A5AF),
    accent = Cyan, accentSoft = Color(0xFF0A353E), accentTile = Color(0xFF10313A), onAccent = Night,
    positive = Color(0xFF80ECF4), positiveSoft = Color(0xFF10313A), caution = Color(0xFFFFCC8F), cautionSoft = Color(0xFF35291F), danger = Color(0xFFFF9390), dangerSoft = Color(0xFF3B1F21),
    avatar = Cyan, onAvatar = Night, primary = Cyan, onPrimary = Night, track = Color(0xFF273B43), isDark = true,
)

@Immutable
object Type {
    val hero = TextStyle(fontSize = 32.sp, lineHeight = 38.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.5).sp)
    val title = TextStyle(fontSize = 28.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp)
    val lead = TextStyle(fontSize = 20.sp, lineHeight = 30.sp)
    val headline = TextStyle(fontSize = 19.sp, lineHeight = 25.sp, fontWeight = FontWeight.SemiBold)
    val body = TextStyle(fontSize = 16.sp, lineHeight = 24.sp)
    val rowTitle = TextStyle(fontSize = 16.sp, lineHeight = 22.sp, fontWeight = FontWeight.Medium)
    val secondary = TextStyle(fontSize = 14.sp, lineHeight = 20.sp)
    val footnote = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    /** Small capitals set wide: the app's way of naming a section without raising its voice. */
    val label = TextStyle(fontSize = 12.sp, lineHeight = 17.sp, fontWeight = FontWeight.Bold, letterSpacing = 0.065.em, fontFeatureSettings = "tnum")
    val mono = TextStyle(fontSize = 14.sp, lineHeight = 20.sp, fontFamily = FontFamily.Monospace)
    val figure = TextStyle(fontSize = 26.sp, lineHeight = 32.sp, fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum")
    val clock = TextStyle(fontSize = 34.sp, lineHeight = 40.sp, letterSpacing = (-0.5).sp, fontFeatureSettings = "tnum")
}

object Space { val xxs = 4.dp; val xs = 8.dp; val s = 12.dp; val m = 16.dp; val l = 20.dp; val xl = 24.dp; val xxl = 32.dp }

object Corner { val card = RoundedCornerShape(26.dp); val tile = RoundedCornerShape(22.dp); val callout = RoundedCornerShape(20.dp); val icon = RoundedCornerShape(16.dp); val iconSmall = RoundedCornerShape(8.dp); val pill = CircleShape }

private val LocalPalette = staticCompositionLocalOf { Light }

object Pd { val colors: Palette @Composable @ReadOnlyComposable get() = LocalPalette.current }

@Composable
fun PocketdTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val p = if (dark) Dark else Light
    val base = if (dark) darkColorScheme() else lightColorScheme()
    // Material's own controls draw from these, so a switch, a date picker and a snackbar belong to the same app.
    val scheme = base.copy(
        primary = p.accent, onPrimary = p.onAccent, primaryContainer = p.accentSoft, onPrimaryContainer = p.accent, inversePrimary = if (dark) Light.accent else Dark.accent,
        secondary = p.accent, onSecondary = p.onAccent, secondaryContainer = p.accentSoft, onSecondaryContainer = p.accent, tertiary = p.avatar, onTertiary = p.onAvatar, tertiaryContainer = p.accentSoft, onTertiaryContainer = p.accent,
        background = p.canvas, onBackground = p.ink, surface = p.canvas, onSurface = p.ink, surfaceVariant = p.fill, onSurfaceVariant = p.inkSecondary, surfaceTint = p.accent,
        surfaceContainerLowest = p.canvas, surfaceContainerLow = p.card, surfaceContainer = p.float, surfaceContainerHigh = p.float, surfaceContainerHighest = p.fill, surfaceBright = p.card, surfaceDim = p.chip,
        inverseSurface = p.primary, inverseOnSurface = p.onPrimary, error = p.danger, onError = p.canvas, errorContainer = p.dangerSoft, onErrorContainer = p.danger, outline = p.inkTertiary, outlineVariant = p.stroke,
    )
    val type = Typography().let { t ->
        t.copy(
            headlineLarge = Type.hero, headlineMedium = Type.title, headlineSmall = Type.headline, titleLarge = Type.headline, titleMedium = Type.rowTitle, bodyLarge = Type.body, bodyMedium = Type.secondary, bodySmall = Type.footnote,
        )
    }
    CompositionLocalProvider(LocalPalette provides p) {
        MaterialTheme(colorScheme = scheme, typography = type, shapes = Shapes(extraSmall = RoundedCornerShape(12.dp), small = RoundedCornerShape(14.dp), medium = Corner.callout, large = Corner.card, extraLarge = Corner.card), content = content)
    }
}
