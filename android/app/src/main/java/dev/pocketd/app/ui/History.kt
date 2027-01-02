package dev.pocketd.app.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.ChatBubbleOutline
import androidx.compose.material.icons.rounded.Check
import androidx.compose.material.icons.rounded.MoreVert
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.pocketd.app.R
import dev.pocketd.app.domain.chat.Conversation
import dev.pocketd.app.domain.day.Clock

@Composable
fun HistoryPage() {
    val graph = LocalGraph.current
    val nav = LocalNav.current
    val scope = rememberCoroutineScope()
    val clock = rememberClock()
    val saved by graph.chats.history.collectAsStateWithLifecycle()
    val current by graph.chats.current.collectAsStateWithLifecycle()
    var renaming by rememberSaveable { mutableStateOf<String?>(null) }
    var deleting by rememberSaveable { mutableStateOf<String?>(null) }
    val shown = saved.orEmpty().filter { !it.isEmpty }
    Page(stringResource(R.string.past_conversations), nav::back, if (shown.isEmpty()) null else stringResource(R.string.history_kept_here)) {
        if (saved == null) return@Page androidx.compose.material3.LinearProgressIndicator(Modifier.fillMaxWidth())
        if (shown.isEmpty()) return@Page Empty(Icons.Rounded.ChatBubbleOutline, stringResource(R.string.no_conversations), stringResource(R.string.history_kept_here))
        for ((title, group) in shown.groupBy { bucket(it, clock) }) Section(stringResource(title)) {
            group.forEachIndexed { i, chat ->
                if (i > 0) RowDivider()
                ConversationRow(chat, chat.id == current.id, clock, { scope.launch { if (graph.chats.openSaved(chat.id)) nav.back() } }, { renaming = chat.id }, { deleting = chat.id })
            }
        }
    }
    renaming?.let { id ->
        val chat = shown.firstOrNull { it.id == id } ?: return@let
        var title by rememberSaveable(id) { mutableStateOf(chat.listTitle.orEmpty().removeSuffix("…")) }
        AlertDialog({ renaming = null }, { TextButton({ graph.chats.rename(id, title); renaming = null }, enabled = title.isNotBlank()) { Text(stringResource(R.string.save)) } }, dismissButton = { TextButton({ renaming = null }) { Text(stringResource(R.string.cancel)) } }, title = { Text(stringResource(R.string.rename)) }, text = { Field(title, { title = it.take(180) }, stringResource(R.string.name)) })
    }
    deleting?.let { id ->
        val chat = shown.firstOrNull { it.id == id } ?: return@let
        Confirm(stringResource(R.string.delete_conversation_title), stringResource(R.string.cant_be_undone_named, chat.listTitle.orEmpty()), stringResource(R.string.delete), { deleting = null }) { graph.chats.delete(id) }
    }
}

@Composable
fun Confirm(title: String, text: String, action: String, onClose: () -> Unit, onConfirm: () -> Unit) = AlertDialog(
    onClose, { TextButton({ onClose(); onConfirm() }) { Text(action, color = Pd.colors.danger) } }, dismissButton = { TextButton(onClose) { Text(stringResource(R.string.cancel)) } }, title = { Text(title) }, text = { Text(text) },
)

private fun bucket(chat: Conversation, clock: Clock): Int = when (clock.dayGap(chat.updatedAt)) { 0 -> R.string.today; -1 -> R.string.yesterday; in -6..-2 -> R.string.this_week; in -30..-7 -> R.string.this_month; else -> R.string.older }

@Composable
private fun ConversationRow(chat: Conversation, isOpen: Boolean, clock: Clock, onOpen: () -> Unit, onRename: () -> Unit, onDelete: () -> Unit) {
    val graph = LocalGraph.current
    var menu by remember { mutableStateOf(false) }
    val questions = chat.turns.count { it.fromUser }
    val count = if (questions == 0) stringResource(R.string.draft) else pluralStringResource(R.plurals.questions, questions, graph.words.number(questions))
    val whenText = if (isOpen) stringResource(R.string.open_now) else if (clock.dayGap(chat.updatedAt) == 0) graph.words.ago(chat.updatedAt, clock.now) else graph.words.day(chat.updatedAt, clock)
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f).clip(Corner.icon).clickable(role = Role.Button, onClick = onOpen).heightIn(min = 56.dp).padding(Space.xs), Arrangement.Center) {
            Text(chat.listTitle ?: stringResource(R.string.untitled), color = Pd.colors.ink, style = Type.rowTitle, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text("$whenText · $count", color = Pd.colors.inkSecondary, style = Type.secondary)
        }
        if (isOpen) Icon(Icons.Rounded.Check, null, tint = Pd.colors.accent)
        Box {
            IconButton({ menu = true }) { Icon(Icons.Rounded.MoreVert, stringResource(R.string.more_for, chat.listTitle.orEmpty()), tint = Pd.colors.inkSecondary) }
            DropdownMenu(menu, { menu = false }) { DropdownMenuItem({ Text(stringResource(R.string.rename)) }, { menu = false; onRename() }); DropdownMenuItem({ Text(stringResource(R.string.delete), color = Pd.colors.danger) }, { menu = false; onDelete() }) }
        }
    }
}
