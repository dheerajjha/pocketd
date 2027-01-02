package dev.pocketd.app.ui

import android.app.Activity
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Alarm
import androidx.compose.material.icons.rounded.AutoAwesome
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.LaptopMac
import androidx.compose.material.icons.rounded.Psychology
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Verified
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.pro.ProFeature
import dev.pocketd.app.domain.track.Event
import dev.pocketd.app.domain.track.Event.Offer
import dev.pocketd.app.pro.PlansState
import dev.pocketd.app.pro.PurchaseOutcome

/** Runs something, or offers Pocketd Pro first when it needs it. What was asked for happens the moment Pro is on. */
interface ProGate {
    fun gate(feature: ProFeature, needed: Boolean = true, action: () -> Unit)
    fun offer()
    fun afterSetup()
}

val LocalPro = staticCompositionLocalOf<ProGate> { error("no Pro host") }

@Composable
fun ProHost(activity: Activity?, content: @Composable () -> Unit) {
    val graph = LocalGraph.current
    val toast = LocalToast.current
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    var showing by rememberSaveable { mutableStateOf<String?>(null) }
    var pending by remember { mutableStateOf<(() -> Unit)?>(null) }
    val thanks = stringResource(R.string.pro_thanks)

    fun show(trigger: String, then: (() -> Unit)?) {
        if (showing != null) return
        pending = then
        showing = trigger
        graph.pro.outcomeShown()
        graph.pro.refresh()
        graph.track.record(Event.offer(Offer.REQUESTED, trigger))
        graph.track.record(Event.paywallViewed(trigger))
    }

    val gate = remember(isPro) {
        object : ProGate {
            override fun gate(feature: ProFeature, needed: Boolean, action: () -> Unit) {
                if (!needed || graph.pro.isPro.value) return action()
                graph.track.record(Event.offer(Offer.BLOCKED, feature.wire))
                show(feature.wire, action)
            }
            override fun offer() = show("pro", null)
            override fun afterSetup() = show("onboarding", null)
        }
    }
    LaunchedEffect(isPro, showing) {
        if (!isPro || showing == null) return@LaunchedEffect
        showing = null
        toast.show(thanks)
        pending?.invoke()
        pending = null
    }
    CompositionLocalProvider(LocalPro provides gate) { content() }
    showing?.takeUnless { isPro }?.let { trigger ->
        ProSheet(activity, trigger) { exit ->
            graph.track.record(Event.offer(exit, trigger))
            showing = null; pending = null
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ProSheet(activity: Activity?, trigger: String, dismiss: (Offer) -> Unit) {
    val graph = LocalGraph.current
    val context = LocalContext.current
    val plans by graph.pro.plans.collectAsStateWithLifecycle()
    val outcome by graph.pro.outcome.collectAsStateWithLifecycle()
    val busy by graph.pro.busy.collectAsStateWithLifecycle()
    var note by rememberSaveable { mutableStateOf<String?>(null) }
    var retried by rememberSaveable { mutableStateOf(false) }
    var reported by rememberSaveable { mutableStateOf<String?>(null) }
    fun record(step: Offer) = graph.track.record(Event.offer(step, trigger))
    val onClose = { dismiss(Offer.CLOSED) }
    val unavailable = stringResource(R.string.pro_unavailable)
    LaunchedEffect(plans) {
        val event = when (plans) {
            PlansState.Loading -> return@LaunchedEffect
            PlansState.Unavailable -> Offer.UNAVAILABLE
            is PlansState.Ready -> if (retried) Offer.RECOVERED else Offer.READY
        }
        if (reported != event.name) { record(event); reported = event.name }
    }
    val pending = stringResource(R.string.pro_pending); val failed = stringResource(R.string.pro_failed); val nothing = stringResource(R.string.pro_nothing_to_restore)
    LaunchedEffect(outcome) {
        val end = outcome ?: return@LaunchedEffect
        graph.pro.outcomeShown()
        note = when (end) { PurchaseOutcome.Pending -> pending; PurchaseOutcome.Failed -> failed; else -> null }
    }
    Sheet({ dismiss(Offer.SWIPED) }, Space.l) {
        Box(Modifier.fillMaxWidth().background(Night, Corner.card)) {
            Column(Modifier.fillMaxWidth().padding(horizontal = Space.m, vertical = Space.l), horizontalAlignment = Alignment.CenterHorizontally) {
                PocketArc(Modifier.fillMaxWidth().height(100.dp))
                Text(stringResource(R.string.pro_name), color = Color.White, style = Type.hero)
                Text(stringResource(R.string.pro_tagline), color = Cyan, style = Type.body)
            }
            IconButton(onClose, Modifier.align(Alignment.TopEnd)) { Icon(Icons.Rounded.Close, stringResource(R.string.close), tint = Color.White) }
        }
        for ((icon, title, about) in listOf(Triple(Icons.Rounded.LaptopMac, R.string.pro_laptop, R.string.pro_laptop_about), Triple(Icons.Rounded.Alarm, R.string.pro_routines, R.string.pro_routines_about), Triple(Icons.Rounded.Psychology, R.string.pro_brains, R.string.pro_brains_about))) Row(horizontalArrangement = Arrangement.spacedBy(Space.m), verticalAlignment = Alignment.CenterVertically) {
            IconTile(icon, small = true)
            Column(Modifier.weight(1f)) { Text(stringResource(title), color = Pd.colors.ink, style = Type.rowTitle); Text(stringResource(about), color = Pd.colors.inkSecondary, style = Type.secondary) }
        }
        val plan = (plans as? PlansState.Ready)?.plans?.firstOrNull()
        val message = note ?: if (plans == PlansState.Unavailable) unavailable else null
        if (message != null) Text(message, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, Pd.colors.caution, style = Type.secondary)
        PrimaryButton(when { plan != null -> stringResource(R.string.pro_unlock_for, plan.price); plans == PlansState.Unavailable -> stringResource(R.string.try_again); else -> stringResource(R.string.pro_unlock) }, {
            note = null
            if (plan == null) { record(Offer.RETRY); retried = true; reported = null; graph.pro.retry() }
            else if (activity == null) { record(Offer.MISSING); note = unavailable }
            else { record(Offer.CTA); graph.track.record(Event.planSelected()); graph.track.record(Event.purchase("started")); graph.pro.buy(activity, plan) }
        }, busy = plans == PlansState.Loading || busy)
        Text(stringResource(R.string.pro_footer), Modifier.align(Alignment.CenterHorizontally), Pd.colors.inkSecondary, style = Type.footnote)
        FlowRow(Modifier.fillMaxWidth(), Arrangement.Center) {
            TextLink(stringResource(R.string.pro_restore), { graph.track.record(Event.restoreStarted()); graph.pro.restore { owned -> graph.track.record(Event.restoreCompleted(restoreOutcome(owned))); if (owned != true) note = if (owned == null) unavailable else nothing } }, color = Pd.colors.inkSecondary)
            TextLink(stringResource(R.string.privacy), { context.openLink(PRIVACY_URL) }, color = Pd.colors.inkSecondary)
            TextLink(stringResource(R.string.not_now), onClose, color = Pd.colors.ink)
        }
    }
}

/** Pocketd Pro on the About card: what it is while it is locked, and that it is on once it is. */
@Composable
fun ProRows() {
    val graph = LocalGraph.current
    val pro = LocalPro.current
    val toast = LocalToast.current
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    val nothing = stringResource(R.string.pro_nothing_to_restore)
    val unavailable = stringResource(R.string.pro_unavailable)
    val thanks = stringResource(R.string.pro_thanks)
    if (isPro) { ListRow(stringResource(R.string.pro_name), stringResource(R.string.pro_on), Icons.Rounded.Verified); return }
    ListRow(stringResource(R.string.pro_name), stringResource(R.string.pro_tagline), Icons.Rounded.AutoAwesome, onClick = pro::offer, trailing = { Badge(stringResource(R.string.unlock)) })
    RowDivider()
    ListRow(stringResource(R.string.pro_restore), icon = Icons.Rounded.Refresh, onClick = { graph.track.record(Event.restoreStarted()); graph.pro.restore { owned -> graph.track.record(Event.restoreCompleted(restoreOutcome(owned))); toast.show(when (owned) { true -> thanks; false -> nothing; null -> unavailable }) } })
}

private fun restoreOutcome(owned: Boolean?) = when (owned) { true -> "restored"; false -> "empty"; null -> "failed" }
