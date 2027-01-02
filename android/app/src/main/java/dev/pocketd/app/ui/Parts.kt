package dev.pocketd.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SheetValue
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.pocketd.app.R

/** Text this large needs its rows stacked, not squeezed. */
val isLargeText: Boolean @Composable get() = LocalDensity.current.fontScale >= 1.5f

@Composable
fun String.caps() = uppercase(androidx.compose.ui.platform.LocalConfiguration.current.locales[0])

@Composable
fun withTap(action: () -> Unit): () -> Unit {
    val feedback = androidx.compose.ui.platform.LocalHapticFeedback.current
    return { feedback.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick); action() }
}

/** Long lines are hard to read, so on a tablet or on its side a page keeps a phone's width and sits in the middle. */
val PAGE_WIDTH = 640.dp

val LocalSnackbar = compositionLocalOf { SnackbarHostState() }

/** One page behind a back arrow: a title that scrolls away, and the content under it. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Page(
    title: String, onBack: () -> Unit, subtitle: String? = null, close: Boolean = false, actions: @Composable RowScope.() -> Unit = {}, bottom: @Composable () -> Unit = {},
    snackbar: SnackbarHostState = LocalSnackbar.current, content: @Composable ColumnScope.() -> Unit,
) {
    val scroll = rememberScrollState()
    val isUnder by remember { derivedStateOf { scroll.value > 140 } }
    Scaffold(
        containerColor = Pd.colors.canvas, contentWindowInsets = WindowInsets.systemBars.union(WindowInsets.displayCutout),
        topBar = {
            TopAppBar(
                title = { Text(title, style = Type.headline, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.alpha(if (isUnder) 1f else 0f).clearAndSetSemantics { }) },
                navigationIcon = { BackButton(onBack, close) }, actions = actions,
                colors = TopAppBarDefaults.topAppBarColors(containerColor = Pd.colors.canvas, scrolledContainerColor = Pd.colors.canvas),
            )
        },
        bottomBar = bottom, snackbarHost = { SnackbarHost(snackbar) },
    ) { inner ->
        Column(Modifier.fillMaxSize().padding(inner).consumeWindowInsets(inner).windowInsetsPadding(WindowInsets.ime).verticalScroll(scroll), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.widthIn(max = PAGE_WIDTH).fillMaxWidth().padding(horizontal = Space.m).padding(bottom = Space.xxl), verticalArrangement = Arrangement.spacedBy(Space.m)) {
                Column(Modifier.padding(horizontal = Space.xxs), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
                    Text(title, style = Type.title, color = Pd.colors.ink, modifier = Modifier.semantics { heading() })
                    if (subtitle != null) Text(subtitle, style = Type.body, color = Pd.colors.inkSecondary)
                }
                content()
            }
        }
    }
}

/** A sheet that opens all the way: every one here is short enough to read whole, and the keyboard never covers its button. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Sheet(onClose: () -> Unit, gutter: Dp = Space.m, content: @Composable ColumnScope.() -> Unit) = ModalBottomSheet(onClose, sheetState = rememberBottomSheetState(SheetValue.Hidden, setOf(SheetValue.Hidden, SheetValue.Expanded)), containerColor = Pd.colors.canvas) {
    Column(Modifier.verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = gutter).padding(bottom = Space.m), Arrangement.spacedBy(Space.m), content = content)
}

@Composable
fun BackButton(onBack: () -> Unit, close: Boolean = false) = IconButton(onBack) { Icon(if (close) Icons.Rounded.Close else Icons.AutoMirrored.Rounded.ArrowBack, stringResource(if (close) R.string.close else R.string.back), tint = Pd.colors.ink) }

/** The bar a page's one action sits on, clear of the gesture area and the keyboard. */
@Composable
fun BottomBar(content: @Composable ColumnScope.() -> Unit) = Surface(color = Pd.colors.canvas) {
    Column(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal)), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = PAGE_WIDTH).fillMaxWidth().padding(horizontal = Space.m, vertical = Space.s), verticalArrangement = Arrangement.spacedBy(Space.xs), content = content)
    }
}

@Composable
fun Card(modifier: Modifier = Modifier, padding: Dp = Space.l, shape: Shape = Corner.card, onClick: (() -> Unit)? = null, color: Color = Pd.colors.card, content: @Composable ColumnScope.() -> Unit) {
    val lift = if (Pd.colors.isDark) Modifier else Modifier.shadow(10.dp, shape, ambientColor = Color(0x14000000), spotColor = Color(0x14000000))
    val inside: @Composable () -> Unit = { Column(Modifier.fillMaxWidth().padding(padding), content = content) }
    if (onClick == null) Surface(modifier.then(lift), shape, color, Pd.colors.ink, border = BorderStroke(1.dp, Pd.colors.stroke), content = inside)
    else Surface(onClick, modifier.then(lift), shape = shape, color = color, contentColor = Pd.colors.ink, border = BorderStroke(1.dp, Pd.colors.stroke), content = inside)
}

@Composable
fun IconTile(icon: ImageVector, small: Boolean = false, fill: Color = Pd.colors.accentTile, tint: Color = Pd.colors.accent) = Box(
    Modifier.size(if (small) 34.dp else 52.dp).background(fill, if (small) RoundedCorner10 else Corner.icon), Alignment.Center,
) { Icon(icon, null, Modifier.size(if (small) 19.dp else 26.dp), tint) }

private val RoundedCorner10 = androidx.compose.foundation.shape.RoundedCornerShape(10.dp)

@Composable
fun SectionLabel(text: String, modifier: Modifier = Modifier) = Text(text.caps(), modifier.padding(horizontal = Space.xxs).semantics { heading(); contentDescription = text }, Pd.colors.inkSecondary, style = Type.label)

@Composable
fun Section(title: String, footnote: String? = null, padding: Dp = Space.xs, content: @Composable ColumnScope.() -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
    SectionLabel(title)
    Card(padding = padding, content = content)
    if (footnote != null) Text(footnote, Modifier.padding(horizontal = Space.xs), Pd.colors.inkSecondary, style = Type.footnote)
}

@Composable
fun RowDivider(inset: Dp = Space.xs) = Box(Modifier.fillMaxWidth().padding(horizontal = inset).height(1.dp).background(Pd.colors.stroke))

/** The one row every list is made of. What it does decides whether it can be tapped. */
@Composable
fun ListRow(
    title: String, detail: String? = null, icon: ImageVector? = null, modifier: Modifier = Modifier, danger: Boolean = false, onClick: (() -> Unit)? = null, description: String? = null,
    badge: (@Composable () -> Unit)? = null, trailing: (@Composable () -> Unit)? = null,
) = Row(
    modifier.fillMaxWidth().clip(Corner.icon).then(if (onClick == null) Modifier else Modifier.clickable(role = Role.Button, onClick = onClick)).heightIn(min = 56.dp).padding(horizontal = Space.xs, vertical = Space.xs)
        .then(if (description == null) Modifier else Modifier.semantics(mergeDescendants = true) { contentDescription = description }),
    Arrangement.spacedBy(Space.s), Alignment.CenterVertically,
) {
    if (icon != null) IconTile(icon, small = true, fill = if (danger) Pd.colors.dangerSoft else Pd.colors.accentTile, tint = if (danger) Pd.colors.danger else Pd.colors.accent)
    val stack = isLargeText || androidx.compose.ui.platform.LocalWindowInfo.current.containerDpSize.width < 360.dp
    Column(Modifier.weight(1f)) {
        Row(horizontalArrangement = Arrangement.spacedBy(Space.xs), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f, fill = false), if (danger) Pd.colors.danger else Pd.colors.ink, style = Type.rowTitle)
            if (!stack) badge?.invoke()
        }
        if (stack) badge?.invoke()
        if (!detail.isNullOrEmpty()) Text(detail, color = Pd.colors.inkSecondary, style = Type.secondary)
        if (stack) trailing?.invoke()
    }
    if (!stack) trailing?.invoke()
}

@Composable
fun SwitchRow(title: String, checked: Boolean, onChange: (Boolean) -> Unit, detail: String? = null, icon: ImageVector? = null, enabled: Boolean = true, badge: (@Composable () -> Unit)? = null) = Row(
    Modifier.fillMaxWidth().clip(Corner.icon).toggleable(checked, enabled, Role.Switch, onValueChange = onChange).heightIn(min = 56.dp).padding(horizontal = Space.xs, vertical = Space.xs), Arrangement.spacedBy(Space.s), Alignment.CenterVertically,
) {
    if (icon != null && !isLargeText) IconTile(icon, small = true)
    Column(Modifier.weight(1f)) {
        androidx.compose.foundation.layout.FlowRow(horizontalArrangement = Arrangement.spacedBy(Space.xs), itemVerticalAlignment = Alignment.CenterVertically) { Text(title, color = Pd.colors.ink, style = Type.rowTitle); badge?.invoke() }
        if (detail != null) Text(detail, color = Pd.colors.inkSecondary, style = Type.secondary)
    }
    // The whole row is the switch, so TalkBack reads one thing and a thumb can land anywhere on it.
    Switch(checked, null, enabled = enabled, colors = SwitchDefaults.colors(uncheckedTrackColor = Pd.colors.fill, uncheckedBorderColor = Pd.colors.inkTertiary, uncheckedThumbColor = Pd.colors.inkSecondary))
}

@Composable
fun ValueRow(title: String, value: String, mono: Boolean = false) {
    val pair: @Composable (Modifier, TextAlign) -> Unit = { modifier, align -> Text(value, modifier, Pd.colors.inkSecondary, style = if (mono) Type.mono else Type.secondary, textAlign = align) }
    if (isLargeText) Column(Modifier.fillMaxWidth().padding(Space.xs)) { Text(title, color = Pd.colors.ink, style = Type.rowTitle); pair(Modifier, TextAlign.Start) }
    else Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = Space.xs, vertical = Space.xxs), Arrangement.spacedBy(Space.m), Alignment.CenterVertically) { Text(title, Modifier.weight(1f), Pd.colors.ink, style = Type.rowTitle); pair(Modifier.weight(1.2f), TextAlign.End) }
}

@Composable
fun PrimaryButton(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, busy: Boolean = false, icon: ImageVector? = null) = Surface(
    withTap(onClick), modifier.fillMaxWidth(), enabled && !busy, Corner.pill, if (enabled) Pd.colors.primary else Pd.colors.fill, if (enabled) Pd.colors.onPrimary else Pd.colors.inkTertiary,
) {
    Row(Modifier.heightIn(min = 54.dp).padding(horizontal = Space.xl, vertical = Space.xs), Arrangement.spacedBy(Space.xs, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        if (busy) CircularProgressIndicator(Modifier.size(20.dp), Pd.colors.onPrimary, 2.dp)
        Text(title, style = Type.rowTitle.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), textAlign = TextAlign.Center)
        if (icon != null) Icon(icon, null, Modifier.size(18.dp))
    }
}

/** A smaller action inside a card. Compose widens the touch area of anything this short to 48 dp by itself. */
@Composable
fun PillButton(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, icon: ImageVector? = null, enabled: Boolean = true, description: String? = null) = Box(
    modifier.clip(Corner.pill).clickable(enabled, role = Role.Button, onClick = withTap(onClick)).heightIn(min = 48.dp).then(if (description == null) Modifier else Modifier.semantics(mergeDescendants = true) { contentDescription = description }), Alignment.Center,
) {
    Row(Modifier.background(Pd.colors.fillPill, Corner.pill).border(1.dp, Pd.colors.stroke, Corner.pill).padding(horizontal = 14.dp, vertical = 7.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
        if (icon != null) Icon(icon, null, Modifier.size(16.dp), Pd.colors.ink)
        Text(title, color = if (enabled) Pd.colors.ink else Pd.colors.inkTertiary, style = Type.secondary.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold))
    }
}

@Composable
fun TextLink(title: String, onClick: () -> Unit, modifier: Modifier = Modifier, icon: ImageVector? = null, color: Color = Pd.colors.accent) = Row(
    modifier.clip(Corner.pill).clickable(role = Role.Button, onClick = onClick).defaultMinSize(minHeight = 48.dp).padding(horizontal = Space.xs), Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
) {
    Text(title, color = color, style = Type.secondary.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold))
    if (icon != null) Icon(icon, null, Modifier.size(16.dp), color)
}

/** Something true about right now, and the one thing to do about it. */
@Composable
fun NoticeCard(icon: ImageVector, text: String, modifier: Modifier = Modifier, title: String? = null, tint: Color = Pd.colors.ink, link: String? = null, onLink: () -> Unit = {}, onDismiss: (() -> Unit)? = null) = Card(modifier, Space.m, Corner.callout) {
    Row(horizontalArrangement = Arrangement.spacedBy(Space.s)) {
        Icon(icon, null, Modifier.padding(top = 2.dp).size(20.dp), tint)
        Column(Modifier.weight(1f)) {
            if (title != null) Text(title, color = Pd.colors.ink, style = Type.rowTitle)
            Text(text, color = if (title == null) Pd.colors.ink else Pd.colors.inkSecondary, style = Type.secondary)
            // Pulled out by its own padding, so the words line up and the press still has room around them.
            if (link != null) TextLink(link, onLink, Modifier.align(Alignment.Start).padding(top = 2.dp).offset(x = -Space.xs))
        }
        if (onDismiss != null) IconButton(onDismiss) { Icon(Icons.Rounded.Close, stringResource(R.string.dismiss), Modifier.size(18.dp), Pd.colors.inkSecondary) }
    }
}

@Composable
fun Badge(text: String, fill: Color = Pd.colors.accentSoft, tint: Color = Pd.colors.accent) = Text(text, Modifier.background(fill, Corner.pill).padding(horizontal = 9.dp, vertical = 2.dp), tint, style = Type.footnote.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), maxLines = 1)

@Composable fun ProBadge() = Badge(stringResource(R.string.pro_badge))

@Composable
fun Stripe(fraction: Float?, modifier: Modifier = Modifier) = Box(modifier.fillMaxWidth().height(6.dp).clip(Corner.pill).background(Pd.colors.track)) {
    if (fraction == null) androidx.compose.material3.LinearProgressIndicator(Modifier.fillMaxSize(), Pd.colors.accent, Pd.colors.track)
    else {
        val filled by androidx.compose.animation.core.animateFloatAsState(fraction, androidx.compose.animation.core.spring(.92f, 190f), label = "bytes")
        Box(Modifier.fillMaxHeight().fillMaxWidth(filled.coerceIn(0.02f, 1f)).clip(Corner.pill).background(Brush.horizontalGradient(Pd.colors.progress)))
    }
}

@Composable
fun StatTile(label: String, value: String, modifier: Modifier = Modifier, unit: String? = null, quiet: Boolean = false) = Column(modifier.background(Pd.colors.chip, Corner.icon).padding(Space.m).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(Space.xxs)) {
    Text(label.caps(), Modifier.semantics { contentDescription = label }, Pd.colors.inkSecondary, style = Type.label)
    Text(value, color = if (quiet) Pd.colors.inkSecondary else Pd.colors.ink, style = Type.figure)
    if (unit != null) Text(unit, color = Pd.colors.inkSecondary, style = Type.secondary)
}

/** Equal tiles in rows of [columns], each row as tall as its tallest. One column once the text is large. */
@Composable
fun <T> TileGrid(items: List<T>, columns: Int = 2, tile: @Composable (T, Modifier) -> Unit) {
    val across = if (isLargeText) 1 else columns
    Column(verticalArrangement = Arrangement.spacedBy(Space.s)) {
        items.chunked(across).forEach { row ->
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(Space.s)) {
                row.forEach { tile(it, Modifier.weight(1f).fillMaxHeight()) }
                repeat(across - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
fun Avatar(name: String, size: Dp) = Box(Modifier.size(size).background(Pd.colors.avatar, Corner.pill), Alignment.Center) {
    val initial = name.trim().takeIf { it.isNotEmpty() }?.let { it.substring(0, it.offsetByCodePoints(0, 1)).caps() }
    if (initial != null) Text(initial, color = Pd.colors.onAvatar, style = Type.rowTitle.copy(fontSize = with(LocalDensity.current) { (size * 0.44f).toSp() }))
    else Icon(androidx.compose.ui.res.painterResource(R.drawable.ic_mark), null, Modifier.size(size * 0.6f), Pd.colors.onAvatar)
}

/** For a page with nothing on it yet: what would be here, and how to get it here. */
@Composable
fun Empty(icon: ImageVector, title: String, text: String, action: (@Composable () -> Unit)? = null) = Card {
    Column(Modifier.fillMaxWidth().padding(vertical = Space.l), verticalArrangement = Arrangement.spacedBy(Space.s), horizontalAlignment = Alignment.CenterHorizontally) {
        Emblem(icon)
        Text(title, color = Pd.colors.ink, style = Type.headline, textAlign = TextAlign.Center)
        Text(text, color = Pd.colors.inkSecondary, style = Type.body, textAlign = TextAlign.Center)
        action?.invoke()
    }
}
