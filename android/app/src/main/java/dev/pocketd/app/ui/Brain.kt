package dev.pocketd.app.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material.icons.rounded.ArrowDownward
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.ErrorOutline
import androidx.compose.material.icons.rounded.ExpandLess
import androidx.compose.material.icons.rounded.ExpandMore
import androidx.compose.material.icons.rounded.Inventory2
import androidx.compose.material.icons.rounded.MoreHoriz
import androidx.compose.material.icons.rounded.Psychology
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.SearchOff
import androidx.compose.material.icons.rounded.SwapHoriz
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.WifiOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.brain.BrainRecommendation
import dev.pocketd.app.domain.brain.DownloadError
import dev.pocketd.app.domain.brain.DownloadException
import dev.pocketd.app.domain.brain.Fit
import dev.pocketd.app.domain.brain.HubSearch
import dev.pocketd.app.domain.brain.ModelCatalog
import dev.pocketd.app.domain.brain.ModelRecord
import dev.pocketd.app.domain.brain.ModelTransfer
import dev.pocketd.app.domain.brain.TransferPace
import dev.pocketd.app.domain.brain.dayAccess
import dev.pocketd.app.domain.pro.ProAccess
import dev.pocketd.app.domain.pro.ProFeature
import kotlinx.coroutines.delay
import kotlin.math.floor

@Composable
fun BrainPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val chosenId by graph.device.brain.flow.collectAsStateWithLifecycle()
    val transfers by graph.downloads.transfers.collectAsStateWithLifecycle()
    val chosen = remember(installed, chosenId) { graph.brains.chosen() }
    val budget = graph.brains.budget
    val available = ModelCatalog.listing(installed, emptyList()).filter { budget.fit(it).isDownloadable || it in installed }
    // The name on Today and a download notification both lead here, including for a file found by search.
    val cards = buildList<ModelRecord> {
        addAll(transfers.values.sortedByDescending { it.isActive }.map { it.record })
        chosen?.let(::add)
        if (none { it.dayAccess.readsYourDay }) (installed.firstOrNull { it.dayAccess.readsYourDay } ?: graph.brains.recommended())?.let(::add)
        if (isEmpty()) available.minByOrNull { it.sizeBytes }?.let(::add)
    }.distinctBy { it.id }
    Page(stringResource(R.string.brain), nav::back, stringResource(R.string.brain_about)) {
        if (cards.isEmpty()) NoticeCard(Icons.Rounded.Psychology, stringResource(R.string.no_brain_fits), tint = Pd.colors.caution)
        cards.forEachIndexed { index, card -> key(card.id) { BrainCard(card, featured = index == 0) } }
        val others = available.filter { model -> cards.none { it.id == model.id } }.take(3)
        PocketdTheme(dark = true) {
            Card(padding = Space.m, color = Night, onClick = { nav.go(Route.MORE_BRAINS) }) {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(Space.xxs)) {
                        Text(stringResource(R.string.more_brains), color = Cyan, style = Type.headline)
                        Text(stringResource(R.string.more_brains_line), color = Pd.colors.inkSecondary, style = Type.secondary)
                    }
                    if (!isLargeText && others.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy((-12).dp)) {
                        others.forEach { BrainPortrait(it.id, 50.dp) }
                    }
                    Icon(Icons.AutoMirrored.Rounded.KeyboardArrowRight, null, tint = Cyan)
                }
            }
        }
        Card(padding = Space.xs) {
            ListRow(stringResource(R.string.technical), stringResource(R.string.technical_line), Icons.Rounded.Tune, onClick = { nav.go(Route.TECHNICAL) })
        }
    }
}

@Composable
private fun BrainDescription(model: ModelRecord, centered: Boolean) {
    val text = when (model.id) {
        "gemma-4-e2b" -> R.string.brain_gemma
        "gemma-4-e4b" -> R.string.brain_gemma_large
        "smollm2-360m" -> R.string.brain_smol
        "smolvlm2-500m" -> R.string.brain_smol_vision
        else -> return
    }
    Text(stringResource(text), Modifier.padding(vertical = Space.xxs), color = Pd.colors.ink, style = Type.body, textAlign = if (centered) TextAlign.Center else TextAlign.Start)
}

/** The quantity used to decide fit is peak working memory. The number on the download button is the file size. */
@Composable
private fun MemoryMeter(model: ModelRecord) {
    val graph = LocalGraph.current
    val budget = graph.brains.budget
    val fill = remember(model.id) { Animatable(0f) }
    LaunchedEffect(model, budget) { fill.animateTo(budget.fill(model), spring(1f, 115f)) }
    val needed = graph.words.bytes(model.estimatedResidentBytes)
    val capacity = graph.words.bytes(budget.usableBytes)
    val meter = if (budget.fit(model).isDownloadable) Cyan else Pd.colors.caution
    val label = stringResource(R.string.estimated_memory)
    val spoken = "$label: $needed. ${stringResource(R.string.may_use)}: $capacity."
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) { contentDescription = spoken }, Arrangement.spacedBy(6.dp)) {
        FlowRow(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, itemVerticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.padding(end = Space.xs), color = Pd.colors.inkSecondary, style = Type.footnote)
            Text("$needed / $capacity", color = Pd.colors.ink, style = Type.footnote.copy(fontFeatureSettings = "tnum", textDirection = TextDirection.Ltr))
        }
        Canvas(Modifier.fillMaxWidth().height(15.dp)) {
            val track = Color(0xFF26414D)
            val inset = 3.dp.toPx()
            val gap = 2.dp.toPx()
            val bars = 32
            val step = (size.width - 2 * inset + gap) / bars
            if (step <= gap) return@Canvas
            drawRoundRect(track, cornerRadius = CornerRadius(inset * 1.4f), style = Stroke(1.dp.toPx()))
            repeat(bars) { i ->
                val index = if (layoutDirection == LayoutDirection.Rtl) bars - i - 1 else i
                val origin = Offset(inset + index * step, inset)
                val cell = Size(step - gap, size.height - inset * 2)
                val amount = (fill.value * bars - i).coerceIn(0f, 1f)
                val ink = lerp(meter.copy(alpha = .64f), meter, i.toFloat() / bars)
                drawRoundRect(lerp(track, ink, amount), origin, cell, CornerRadius(gap * .6f))
            }
        }
    }
}

/** Shared by first run and the picker. The portrait changes with the download; the fit estimate does not. */
@Composable
fun BrainPanel(model: ModelRecord, featured: Boolean, transfer: ModelTransfer?, installed: Boolean, actions: @Composable () -> Unit) {
    val graph = LocalGraph.current
    val fit = graph.brains.budget.fit(model)
    val centered = featured || isLargeText
    val align = if (centered) TextAlign.Center else TextAlign.Start
    PocketdTheme(dark = true) {
        Card(padding = if (featured) Space.l else Space.m, color = Night) {
            val title: @Composable (Modifier) -> Unit = { modifier ->
                Column(modifier, horizontalAlignment = if (centered) Alignment.CenterHorizontally else Alignment.Start) {
                    Text(model.displayName, Modifier.semantics { heading() }, color = Color.White, style = if (featured) Type.title else Type.headline, textAlign = align)
                    BrainDescription(model, centered)
                    val features = listOfNotNull(stringResource(if (model.dayAccess.readsYourDay) R.string.reads_your_day else R.string.chat_only), if (model.vision) stringResource(R.string.sees_photos) else null)
                    Text(features.joinToString("  ·  "), color = Cyan, style = Type.secondary, textAlign = align)
                }
            }
            if (centered) {
                BrainSky(model.id, transfer?.progress?.fraction?.toFloat())
                title(Modifier.fillMaxWidth().padding(top = Space.xs))
            } else Row(horizontalArrangement = Arrangement.spacedBy(Space.s), verticalAlignment = Alignment.CenterVertically) {
                BrainPortrait(model.id, 80.dp, transfer?.progress?.fraction?.toFloat())
                title(Modifier.weight(1f))
            }
            Column(Modifier.fillMaxWidth().animateContentSize(spring(.9f, 265f)).padding(top = if (featured) Space.l else Space.s), Arrangement.spacedBy(Space.xs)) {
                if (transfer == null) MemoryMeter(model) else TransferLine(transfer)
                if (!installed && fit != Fit.COMFORTABLE && transfer == null) Text(stringResource(if (fit == Fit.TIGHT) R.string.tight_fit else R.string.too_big), color = Pd.colors.caution, style = Type.secondary)
                actions()
            }
        }
    }
}

@Composable
private fun BrainButton(title: String, description: String, icon: ImageVector, action: () -> Unit) {
    Surface(withTap(action), Modifier.semantics(mergeDescendants = true) { contentDescription = description }, shape = Corner.pill, color = Cyan, contentColor = Night) {
        Row(Modifier.heightIn(min = 48.dp).padding(horizontal = Space.m, vertical = Space.xs), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Icon(icon, null, Modifier.size(18.dp))
            Text(title, style = Type.rowTitle)
        }
    }
}

/** One brain, what it can do on this phone, and the one thing to do about it next. */
@Composable
fun BrainCard(model: ModelRecord, featured: Boolean = false) {
    val graph = LocalGraph.current
    val pro = LocalPro.current
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val transfers by graph.downloads.transfers.collectAsStateWithLifecycle()
    val loading by graph.brains.loading.collectAsStateWithLifecycle()
    val failure by graph.brains.failure.collectAsStateWithLifecycle()
    val chosenId by graph.device.brain.flow.collectAsStateWithLifecycle()
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    val here = installed.any { it.id == model.id }
    val inUse = here && remember(installed, chosenId) { graph.brains.chosen() }?.id == model.id
    val transfer = transfers[model.id]
    val failed = failure?.takeIf { it.id == model.id && here }
    val fit = graph.brains.budget.fit(model)
    val needsPro = !isPro && ProAccess.brainNeedsPro(model.id, graph.brains.recommended()?.id, installed.map { it.id }.toSet())
    var removing by rememberSaveable(model.id) { mutableStateOf(false) }
    BrainPanel(model, featured, transfer, here) {
        if (loading == model.id) Row(horizontalArrangement = Arrangement.spacedBy(Space.xs), verticalAlignment = Alignment.CenterVertically) {
            CircularProgressIndicator(Modifier.size(16.dp), Cyan, 2.dp)
            Text(stringResource(R.string.getting_ready), color = Pd.colors.inkSecondary, style = Type.secondary)
        }
        failed?.let { Text(graph.words.load(it.reason), color = Pd.colors.caution, style = Type.secondary) }
        if (here || fit.isDownloadable || transfer != null) FlowRow(Modifier.fillMaxWidth().padding(top = Space.xxs), Arrangement.spacedBy(Space.s), itemVerticalAlignment = Alignment.CenterVertically) {
            when {
                transfer?.isActive == true || transfer?.state is ModelTransfer.State.Paused -> PillButton(stringResource(R.string.cancel), { graph.brains.cancelDownload(model) }, description = stringResource(R.string.cancel_download, model.displayName))
                failed != null -> PillButton(stringResource(R.string.try_again), { graph.brains.use(model) }, icon = Icons.Rounded.Refresh)
                here && !inUse -> BrainButton(stringResource(R.string.use_this), stringResource(R.string.use_named, model.displayName), Icons.Rounded.SwapHoriz) { graph.brains.use(model) }
                here && loading != model.id -> Row(horizontalArrangement = Arrangement.spacedBy(Space.xxs), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Check, null, Modifier.size(18.dp), Cyan)
                    Text(stringResource(R.string.in_use), color = Cyan, style = Type.rowTitle)
                }
                !here && fit.isDownloadable -> {
                    BrainButton(stringResource(if (transfer == null) R.string.download else R.string.try_again), stringResource(R.string.download_named, model.displayName), if (transfer == null) Icons.Rounded.ArrowDownward else Icons.Rounded.Refresh) {
                        pro.gate(ProFeature.BRAINS, needsPro) { graph.brains.download(model) }
                    }
                    if (needsPro) ProBadge()
                    Column {
                        Text(graph.words.bytes(model.sizeBytes), color = Color.White, style = Type.secondary)
                        Text(stringResource(R.string.about_minutes_on_wifi, TransferPace.expectedMinutes(model.sizeBytes)), color = Pd.colors.inkSecondary, style = Type.footnote)
                    }
                }
            }
            if (here && loading != model.id) TextLink(stringResource(R.string.remove), { removing = true }, color = Pd.colors.danger)
        }
    }
    if (removing) Confirm(stringResource(R.string.remove_named_title, model.displayName), stringResource(R.string.remove_brain_text, graph.words.bytes(model.sizeBytes)), stringResource(R.string.remove), { removing = false }) { graph.brains.remove(model) }
}

@Composable
fun TransferLine(transfer: ModelTransfer) {
    val graph = LocalGraph.current
    val percent = floor(transfer.fraction * 100).toInt()
    val size = graph.words.bytes(transfer.progress?.totalBytes ?: transfer.record.sizeBytes)
    Column(Modifier.fillMaxWidth().padding(top = Space.xs), Arrangement.spacedBy(Space.xxs)) {
        when (val state = transfer.state) {
            ModelTransfer.State.Waiting -> { Stripe(null); Text(stringResource(R.string.server_starting), color = Pd.colors.inkSecondary, style = Type.secondary) }
            ModelTransfer.State.Running -> {
                Stripe(transfer.fraction.toFloat())
                val left = transfer.progress?.secondsLeft?.let { dev.pocketd.app.domain.brain.BrainStatus.minutes(it) }
                Text(if (left == null) stringResource(R.string.percent_of, percent, size) else stringResource(R.string.percent_of_left, percent, size, left), color = Pd.colors.inkSecondary, style = Type.secondary)
            }
            ModelTransfer.State.Checking -> { Stripe(1f); Text(stringResource(R.string.checking_file), color = Pd.colors.inkSecondary, style = Type.secondary) }
            is ModelTransfer.State.Paused -> { Stripe(transfer.fraction.toFloat()); Text(stringResource(R.string.dot_pair, stringResource(R.string.percent_of, percent, size), graph.words.download(state.error)), color = Pd.colors.caution, style = Type.secondary) }
            is ModelTransfer.State.Failed -> Text(graph.words.download(state.error), color = Pd.colors.caution, style = Type.secondary)
        }
    }
}

@Composable
fun MoreBrainsPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val pro = LocalPro.current
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val transfers by graph.downloads.transfers.collectAsStateWithLifecycle()
    val isPro by graph.pro.isPro.collectAsStateWithLifecycle()
    val listing = ModelCatalog.listing(installed, transfers.values.map { it.record })
    val budget = graph.brains.budget
    val (fits, tooBig) = BrainRecommendation.toDownload(installed.map { it.id }.toSet(), listing).partition { budget.fit(it).isDownloadable || it.id in transfers }
    var expanded by rememberSaveable { mutableStateOf(false) }
    Page(stringResource(R.string.more_brains), nav::back) {
        Card(padding = Space.xs) { ListRow(stringResource(R.string.search_hub), stringResource(R.string.search_hub_line), Icons.Rounded.Search, badge = if (!isPro) ({ ProBadge() }) else null, onClick = { pro.gate(ProFeature.BRAINS) { nav.go(Route.SEARCH) } }) }
        if (installed.isNotEmpty()) { SectionLabel(stringResource(R.string.on_this_phone)); installed.forEach { key(it.id) { BrainCard(it) } } }
        if (fits.isNotEmpty()) { SectionLabel(stringResource(R.string.to_download)); fits.forEach { key(it.id) { BrainCard(it) } } }
        if (tooBig.isNotEmpty()) {
            Card(padding = Space.xs) {
                ListRow(stringResource(R.string.too_big), onClick = { expanded = !expanded }, trailing = {
                    Badge(graph.words.number(tooBig.size))
                    Icon(if (expanded) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, stringResource(if (expanded) R.string.hide else R.string.show), tint = Pd.colors.inkSecondary)
                })
            }
            AnimatedVisibility(expanded) {
                Column(verticalArrangement = Arrangement.spacedBy(Space.m)) { tooBig.forEach { key(it.id) { BrainCard(it) } } }
            }
        }
    }
}

private sealed interface Found { data object Nothing : Found; data object Looking : Found; data class Results(val list: List<HubSearch.Repository>) : Found; data class Trouble(val error: DownloadError) : Found }

@Composable
fun SearchPage() {
    val access by LocalGraph.current.pro.isPro.collectAsStateWithLifecycle()
    val gate = LocalPro.current
    val back = LocalNav.current
    if (!access) {
        Page(stringResource(R.string.search_hub), back::back) {
            Empty(Icons.Rounded.Search, stringResource(R.string.pro_brains), stringResource(R.string.pro_brains_about)) { PillButton(stringResource(R.string.pro_name), { gate.gate(ProFeature.BRAINS) {} }) }
        }
        return
    }
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val keyboard = LocalFocusManager.current
    var query by rememberSaveable { mutableStateOf("") }
    var attempt by rememberSaveable { mutableIntStateOf(0) }
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    val term = query.trim()
    val found by produceState<Found>(Found.Nothing, term, attempt) {
        if (term.length < 2) { value = Found.Nothing; return@produceState }
        value = Found.Looking
        // Wait for a pause in the typing. A search for every letter would be six requests for one word.
        delay(450)
        value = try { Found.Results(HubSearch.ranked(graph.store.repositories(term), graph.brains.budget)) } catch (e: DownloadException) { Found.Trouble(e.error) }
    }
    Page(stringResource(R.string.search_hub), nav::back, stringResource(R.string.search_about)) {
        OutlinedTextField(
            query, { query = it.take(256) }, Modifier.fillMaxWidth(), placeholder = { Text(stringResource(R.string.search_hint)) }, leadingIcon = { Icon(Icons.Rounded.Search, null) }, singleLine = true, shape = Corner.pill,
            keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { keyboard.clearFocus() }),
            colors = OutlinedTextFieldDefaults.colors(focusedContainerColor = Pd.colors.card, unfocusedContainerColor = Pd.colors.card, unfocusedBorderColor = Pd.colors.stroke, focusedBorderColor = Pd.colors.accent),
        )
        when (val result = found) {
            Found.Nothing -> Empty(Icons.Rounded.Search, stringResource(R.string.search_start), stringResource(R.string.search_start_text))
            Found.Looking -> Empty(Icons.Rounded.MoreHoriz, stringResource(R.string.search_looking), stringResource(R.string.search_looking_text))
            is Found.Trouble -> Empty(Icons.Rounded.WifiOff, stringResource(R.string.search_trouble), stringResource(if (result.error == DownloadError.OFFLINE) R.string.search_offline else R.string.search_unreachable)) { PillButton(stringResource(R.string.try_again), { attempt++ }, icon = Icons.Rounded.Refresh) }
            is Found.Results -> if (result.list.isEmpty()) Empty(Icons.Rounded.SearchOff, stringResource(R.string.search_nothing, term), stringResource(R.string.search_nothing_text))
                else Section(stringResource(R.string.best_first)) {
                    result.list.forEachIndexed { i, repository ->
                        if (i > 0) RowDivider()
                        ListRow(repository.name, if (repository.gated) stringResource(R.string.wants_account) else stringResource(R.string.by_downloads, repository.owner, graph.words.compact(repository.downloads)), Icons.Rounded.Inventory2, onClick = if (repository.gated) null else ({ keyboard.clearFocus(); open = repository.id }))
                    }
                }
        }
    }
    open?.let { id -> FilesSheet(id) { open = null } }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FilesSheet(repository: String, onClose: () -> Unit) {
    val graph = LocalGraph.current
    val context = LocalContext.current
    val installed by graph.store.installed.collectAsStateWithLifecycle()
    val transfers by graph.downloads.transfers.collectAsStateWithLifecycle()
    var attempt by remember { mutableIntStateOf(0) }
    val files by produceState<Result<List<HubSearch.File>>?>(null, repository, attempt) { value = null; value = try { Result.success(graph.store.files(repository)) } catch (e: DownloadException) { Result.failure(e) } }
    Sheet(onClose) {
        Column(Modifier.padding(horizontal = Space.xs)) { Text(repository.substringAfter('/'), color = Pd.colors.ink, style = Type.headline); Text(stringResource(R.string.published_by, repository.substringBefore('/')), color = Pd.colors.inkSecondary, style = Type.secondary) }
        val listed = files
        when {
            listed == null -> Row(Modifier.padding(Space.xs), Arrangement.spacedBy(Space.s), Alignment.CenterVertically) { CircularProgressIndicator(Modifier.size(20.dp), Pd.colors.accent, 2.dp); Text(stringResource(R.string.reading_files), color = Pd.colors.inkSecondary, style = Type.body) }
            listed.isFailure -> Empty(Icons.Rounded.ErrorOutline, stringResource(R.string.search_trouble), stringResource(R.string.search_unreachable)) { PillButton(stringResource(R.string.try_again), { attempt++ }, icon = Icons.Rounded.Refresh) }
            listed.getOrThrow().isEmpty() -> Empty(Icons.Rounded.Inventory2, stringResource(R.string.no_files), stringResource(R.string.no_files_text))
            else -> Section(stringResource(R.string.download_options), stringResource(R.string.smallest_first)) {
                listed.getOrThrow().forEachIndexed { i, file ->
                    if (i > 0) RowDivider()
                    val record = remember(file) { HubSearch.record(repository, file) }
                    val transfer = transfers[record.id]
                    val fits = graph.brains.budget.fit(record).isDownloadable
                    ListRow(file.stem.replace('_', ' '), graph.words.bytes(file.sizeBytes), trailing = {
                        when {
                            installed.any { it.id == record.id } -> Text(stringResource(R.string.on_this_phone), color = Pd.colors.positive, style = Type.secondary)
                            transfer?.isActive == true -> Text(stringResource(R.string.getting_it), color = Pd.colors.inkSecondary, style = Type.secondary)
                            !fits -> Text(stringResource(R.string.too_big), color = Pd.colors.inkSecondary, style = Type.secondary)
                            else -> PillButton(stringResource(R.string.get), { graph.brains.download(record) }, icon = Icons.Rounded.ArrowDownward)
                        }
                    })
                    if (transfer != null) Column(Modifier.padding(horizontal = Space.xs)) { TransferLine(transfer) }
                }
            }
        }
        TextLink(stringResource(R.string.see_on_hub), { context.openLink("https://huggingface.co/$repository") }, icon = Icons.AutoMirrored.Rounded.OpenInNew)
    }
}

@Composable
fun TechnicalPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val loaded by graph.brains.loaded.collectAsStateWithLifecycle()
    val onGpu by graph.brains.onGpu.collectAsStateWithLifecycle()
    val requests by graph.serving.log.entries.collectAsStateWithLifecycle()
    val server by graph.device.server.flow.collectAsStateWithLifecycle()
    val budget = graph.brains.budget
    val rates = requests.mapNotNull { it.tokensPerSecond }
    fun rate(value: Double) = "%.1f".format(value)
    Page(stringResource(R.string.technical), nav::back, stringResource(R.string.technical_about)) {
        val model = loaded
        if (model == null) Section(stringResource(R.string.in_use), padding = Space.m) { Text(stringResource(R.string.nothing_loaded), color = Pd.colors.inkSecondary, style = Type.secondary) }
        else Section(stringResource(R.string.in_use), stringResource(R.string.identifier_note)) {
            ValueRow(stringResource(R.string.brain), model.displayName); RowDivider()
            ValueRow(stringResource(R.string.identifier), model.id, mono = true); RowDivider()
            if (model.parameters != "—") { ValueRow(stringResource(R.string.parameters), model.parameters); RowDivider() }
            ValueRow(stringResource(R.string.quantisation), model.quantization); RowDivider()
            ValueRow(stringResource(R.string.file_size), graph.words.bytes(model.sizeBytes)); RowDivider()
            ValueRow(stringResource(R.string.estimated_memory), graph.words.bytes(model.estimatedResidentBytes)); RowDivider()
            ValueRow(stringResource(R.string.context_window), stringResource(R.string.tokens, graph.words.number(graph.brains.engine.contextWindow ?: server.maxContextTokens))); RowDivider()
            ValueRow(stringResource(R.string.runs_on), stringResource(if (onGpu) R.string.graphics_chip else R.string.processor)); RowDivider()
            ValueRow(stringResource(R.string.licence), model.license)
        }
        Section(stringResource(R.string.speed), if (rates.isEmpty()) null else stringResource(R.string.speed_note)) {
            if (rates.isEmpty()) Text(stringResource(R.string.nothing_measured), Modifier.padding(Space.xs), Pd.colors.inkSecondary, style = Type.secondary)
            else { ValueRow(stringResource(R.string.most_recent), stringResource(R.string.tokens_a_second, rate(rates.first()))); RowDivider(); ValueRow(stringResource(R.string.best_so_far), stringResource(R.string.tokens_a_second, rate(rates.max()))); RowDivider(); ValueRow(stringResource(R.string.answers_measured), graph.words.number(rates.size)) }
        }
        Section(stringResource(R.string.memory), stringResource(R.string.memory_note)) {
            ValueRow(stringResource(R.string.may_use), graph.words.bytes(budget.usableBytes)); RowDivider()
            ValueRow(stringResource(R.string.phone_has), graph.words.bytes(budget.physicalBytes)); RowDivider()
            ValueRow(stringResource(R.string.ceiling), stringResource(if (budget.isProven) R.string.proven else R.string.estimated))
        }
    }
}
