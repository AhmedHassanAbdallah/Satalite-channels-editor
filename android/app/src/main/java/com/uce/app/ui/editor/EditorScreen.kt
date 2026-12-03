package com.uce.app.ui.editor

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DriveFileRenameOutline
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.material.icons.automirrored.filled.PlaylistAdd
import androidx.compose.material.icons.automirrored.filled.Redo
import androidx.compose.material.icons.automirrored.filled.Sort
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.LockOpen
import androidx.compose.material.icons.filled.Key
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Save
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.VerticalAlignTop
import androidx.compose.material.icons.filled.Visibility
import androidx.compose.material.icons.filled.VisibilityOff
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.BottomAppBar
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.uce.app.R
import com.uce.app.container
import com.uce.app.ui.common.KeyValue
import com.uce.app.ui.common.TextInputDialog
import com.uce.app.ui.common.UceTopBar
import com.uce.core.engine.edit.SortKey
import com.uce.core.model.ServiceKind

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EditorScreen(projectId: Long, versionId: Long, onBack: () -> Unit) {
    val context = LocalContext.current
    val container = context.container
    val vm: EditorViewModel = viewModel(
        key = "editor-$projectId-$versionId",
        factory = viewModelFactory { initializer { EditorViewModel(container, projectId, versionId) } },
    )
    val ui by vm.ui.collectAsStateWithLifecycle()
    val snackbar = remember { SnackbarHostState() }
    var failure by remember { mutableStateOf<List<String>?>(null) }
    var detailsFor by remember { mutableStateOf<String?>(null) }
    var renameFor by remember { mutableStateOf<String?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmLeave by remember { mutableStateOf(false) }
    val transferPicker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) vm.startNameTransfer(uris)
    }

    LaunchedEffect(vm) {
        vm.events.collect { e ->
            when (e) {
                EditorEvent.Saved -> snackbar.showSnackbar(context.getString(R.string.editor_saved))
                is EditorEvent.VerificationFailed -> failure = e.differences
                is EditorEvent.Refused -> snackbar.showSnackbar(context.getString(R.string.editor_refused, e.reason))
            }
        }
    }
    BackHandler(enabled = ui.dirty) { confirmLeave = true }
    val back: () -> Unit = {
        if (ui.dirty) {
            confirmLeave = true
        } else {
            onBack()
        }
    }

    Scaffold(
        topBar = {
            UceTopBar(
                if (ui.dirty) "• " + ui.formatName else ui.formatName,
                onBack = back,
            ) {
                IconButton(onClick = vm::undo, enabled = ui.canUndo) { Icon(Icons.AutoMirrored.Filled.Undo, stringResource(R.string.editor_undo)) }
                IconButton(onClick = vm::redo, enabled = ui.canRedo) { Icon(Icons.AutoMirrored.Filled.Redo, stringResource(R.string.editor_redo)) }
                if (ui.canWrite && !ui.loading && ui.error == null) {
                    IconButton(onClick = { transferPicker.launch(arrayOf("*/*")) }) { Icon(Icons.Filled.DriveFileRenameOutline, stringResource(R.string.transfer_title)) }
                }
                if (ui.canWrite) {
                    IconButton(onClick = vm::save, enabled = ui.dirty && !ui.saving) { Icon(Icons.Filled.Save, stringResource(R.string.editor_save)) }
                }
            }
        },
        bottomBar = { if (ui.tab == EditorTab.CHANNELS && ui.selection.isNotEmpty()) SelectionBar(ui, vm, onDelete = { confirmDelete = true }) },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        when {
            ui.loading -> Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            ui.error != null -> Box(Modifier.fillMaxSize().padding(padding).padding(24.dp), contentAlignment = Alignment.Center) { Text(ui.error!!) }
            else -> Column(Modifier.fillMaxSize().padding(padding)) {
                EditorTabs(ui, vm)
                if (ui.saving) {
                    Row(Modifier.padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                        CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(8.dp))
                        Text(stringResource(R.string.editor_saving), style = MaterialTheme.typography.bodySmall)
                    }
                }
                when (ui.tab) {
                    EditorTab.SATELLITES -> SatellitesPane(ui, vm)
                    EditorTab.TRANSPONDERS -> TranspondersPane(ui, vm)
                    EditorTab.CHANNELS -> ChannelsPane(ui, vm, onDetails = { detailsFor = it })
                }
            }
        }
    }
    ui.transfer?.let { NameTransferDialog(it, vm) }

    detailsFor?.let { id ->
        ChannelDetailsDialog(vm, id, onRename = { renameFor = id; detailsFor = null }, onDismiss = { detailsFor = null })
    }
    renameFor?.let { id ->
        TextInputDialog(stringResource(R.string.editor_rename), vm.service(id)?.name ?: "", { vm.rename(id, it) }, { renameFor = null })
    }
    if (confirmDelete) {
        val count = ui.rows.count { it.key in ui.selection && it.serviceId != null }
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.editor_delete)) },
            text = { Text(stringResource(R.string.editor_confirm_delete, count)) },
            confirmButton = { TextButton(onClick = { vm.deleteSelected(); confirmDelete = false }) { Text(stringResource(R.string.common_delete)) } },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.common_cancel)) } },
        )
    }
    if (confirmLeave) {
        AlertDialog(
            onDismissRequest = { confirmLeave = false },
            title = { Text(stringResource(R.string.editor_discard_title)) },
            text = { Text(stringResource(R.string.editor_unsaved)) },
            confirmButton = { TextButton(onClick = { confirmLeave = false; onBack() }) { Text(stringResource(R.string.editor_discard)) } },
            dismissButton = { TextButton(onClick = { confirmLeave = false }) { Text(stringResource(R.string.common_cancel)) } },
        )
    }
    failure?.let { diffs ->
        AlertDialog(
            onDismissRequest = { failure = null },
            title = { Text(stringResource(R.string.editor_verify_failed_title)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    Text(stringResource(R.string.editor_verify_failed_body))
                    diffs.take(50).forEach { Text("• $it", style = MaterialTheme.typography.bodySmall) }
                }
            },
            confirmButton = { TextButton(onClick = { failure = null }) { Text(stringResource(R.string.common_close)) } },
        )
    }
}

@Composable
private fun ChannelsPane(ui: EditorUi, vm: EditorViewModel, onDetails: (String) -> Unit) {
    Column(Modifier.fillMaxSize()) {
        ListAndSearch(ui, vm)
        FilterRow(ui, vm)
        HeaderRow()
        HorizontalDivider()
        if (ui.rows.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text(stringResource(R.string.editor_empty)) }
        } else {
            LazyColumn(Modifier.fillMaxSize()) {
                items(ui.rows, key = { it.key }) { row ->
                    ChannelRowView(
                        row = row,
                        selected = row.key in ui.selection,
                        onClick = {
                            if (ui.selection.isNotEmpty()) vm.toggleSelection(row.key)
                            else if (row.serviceId != null) onDetails(row.serviceId)
                        },
                        onLongClick = { vm.toggleSelection(row.key) },
                    )
                    HorizontalDivider()
                }
            }
        }
    }
}

@Composable
private fun ListAndSearch(ui: EditorUi, vm: EditorViewModel) {
    var listMenu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box {
            OutlinedButton(onClick = { listMenu = true }) {
                Text(
                    ui.lists.firstOrNull { it.first == ui.selectedList }?.second ?: stringResource(R.string.editor_all_channels),
                    maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.width(110.dp),
                )
            }
            DropdownMenu(expanded = listMenu, onDismissRequest = { listMenu = false }) {
                DropdownMenuItem(text = { Text(stringResource(R.string.editor_all_channels)) }, onClick = { vm.selectList(null); listMenu = false })
                ui.lists.forEach { (id, name) -> DropdownMenuItem(text = { Text(name) }, onClick = { vm.selectList(id); listMenu = false }) }
            }
        }
        Spacer(Modifier.width(8.dp))
        OutlinedTextField(
            value = ui.query,
            onValueChange = vm::setQuery,
            placeholder = { Text(stringResource(R.string.editor_search), maxLines = 1) },
            leadingIcon = { Icon(Icons.Filled.Search, null) },
            singleLine = true,
            modifier = Modifier.weight(1f),
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FilterRow(ui: EditorUi, vm: EditorViewModel) {
    val labels = listOf(
        Filter.ALL to R.string.filter_all, Filter.TV to R.string.filter_tv, Filter.RADIO to R.string.filter_radio,
        Filter.FTA to R.string.filter_fta, Filter.SCRAMBLED to R.string.filter_scrambled, Filter.HD to R.string.filter_hd,
        Filter.HIDDEN to R.string.filter_hidden, Filter.LOCKED to R.string.filter_locked,
    )
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        labels.forEach { (f, label) -> FilterChip(selected = ui.filter == f, onClick = { vm.setFilter(f) }, label = { Text(stringResource(label)) }) }
    }
}

@Composable
private fun HeaderRow() {
    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 6.dp)) {
        val style = MaterialTheme.typography.labelMedium
        Text(stringResource(R.string.col_number), Modifier.width(44.dp), style = style, fontWeight = FontWeight.Bold)
        Text(stringResource(R.string.col_name), Modifier.weight(1f), style = style, fontWeight = FontWeight.Bold)
        Text(stringResource(R.string.col_satellite) + " / " + stringResource(R.string.col_frequency), Modifier.weight(1f), style = style, fontWeight = FontWeight.Bold)
        Text(stringResource(R.string.col_type), Modifier.width(56.dp), style = style, fontWeight = FontWeight.Bold)
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChannelRowView(row: ChannelRow, selected: Boolean, onClick: () -> Unit, onLongClick: () -> Unit) {
    val bg = if (selected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface
    Row(
        Modifier.fillMaxWidth().background(bg).combinedClickable(onClick = onClick, onLongClick = onLongClick).padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(row.number.toString(), Modifier.width(44.dp), style = MaterialTheme.typography.bodySmall)
        when (row.type) {
            RowType.MARKER -> Text("— ${row.name} —", Modifier.weight(2f), style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.tertiary)
            RowType.OPAQUE -> Column(Modifier.weight(2f)) {
                Text(row.name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
                Text(stringResource(R.string.editor_opaque), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            RowType.SERVICE -> {
                Text(
                    row.name, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.bodyMedium,
                    color = if (row.hidden) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
                )
                Column(Modifier.weight(1f)) {
                    Text(row.satellite, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
                    Text(
                        row.tuning + if (row.favourites.isEmpty()) "" else "  ★" + row.favourites.joinToString(","),
                        maxLines = 1, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        Row(Modifier.width(56.dp), verticalAlignment = Alignment.CenterVertically) {
            if (row.type == RowType.SERVICE) {
                Text(
                    when (row.kind) { ServiceKind.TV -> "TV"; ServiceKind.RADIO -> "R"; else -> "D" },
                    style = MaterialTheme.typography.labelSmall,
                )
                if (row.scrambled) Icon(Icons.Filled.Key, stringResource(R.string.status_scrambled), Modifier.size(14.dp))
                if (row.locked) Icon(Icons.Filled.Lock, stringResource(R.string.status_locked), Modifier.size(14.dp))
                if (row.hidden) Icon(Icons.Filled.VisibilityOff, stringResource(R.string.status_hidden), Modifier.size(14.dp))
            }
        }
    }
}

@Composable
private fun SelectionBar(ui: EditorUi, vm: EditorViewModel, onDelete: () -> Unit) {
    var more by remember { mutableStateOf(false) }
    var addMenu by remember { mutableStateOf(false) }
    BottomAppBar {
        IconButton(onClick = vm::clearSelection) { Icon(Icons.Filled.Close, stringResource(R.string.editor_clear_selection)) }
        Text(stringResource(R.string.editor_selected, ui.selection.size), Modifier.weight(1f))
        if (ui.canReorder) {
            IconButton(onClick = { vm.move(-1) }) { Icon(Icons.Filled.ArrowUpward, stringResource(R.string.editor_move_up)) }
            IconButton(onClick = { vm.move(1) }) { Icon(Icons.Filled.ArrowDownward, stringResource(R.string.editor_move_down)) }
        }
        IconButton(onClick = onDelete) { Icon(Icons.Filled.Delete, stringResource(R.string.editor_delete)) }
        Box {
            IconButton(onClick = { more = true }) { Icon(Icons.Filled.MoreVert, null) }
            DropdownMenu(expanded = more, onDismissRequest = { more = false }) {
                if (ui.canReorder) DropdownMenuItem(
                    text = { Text(stringResource(R.string.editor_move_top)) },
                    leadingIcon = { Icon(Icons.Filled.VerticalAlignTop, null) },
                    onClick = { vm.move(Int.MIN_VALUE); more = false },
                )
                DropdownMenuItem(text = { Text(stringResource(R.string.editor_hide)) }, leadingIcon = { Icon(Icons.Filled.VisibilityOff, null) }, onClick = { vm.setHiddenSelected(true); more = false })
                DropdownMenuItem(text = { Text(stringResource(R.string.editor_show)) }, leadingIcon = { Icon(Icons.Filled.Visibility, null) }, onClick = { vm.setHiddenSelected(false); more = false })
                if (ui.supportsLock) {
                    DropdownMenuItem(text = { Text(stringResource(R.string.editor_lock)) }, leadingIcon = { Icon(Icons.Filled.Lock, null) }, onClick = { vm.setLockedSelected(true); more = false })
                    DropdownMenuItem(text = { Text(stringResource(R.string.editor_unlock)) }, leadingIcon = { Icon(Icons.Filled.LockOpen, null) }, onClick = { vm.setLockedSelected(false); more = false })
                }
                DropdownMenuItem(text = { Text(stringResource(R.string.editor_add_to_list)) }, leadingIcon = { Icon(Icons.AutoMirrored.Filled.PlaylistAdd, null) }, onClick = { addMenu = true; more = false })
                if (ui.selectedList != null) {
                    DropdownMenuItem(text = { Text(stringResource(R.string.editor_remove_from_list)) }, onClick = { vm.removeSelectedFromList(); more = false })
                    DropdownMenuItem(text = { Text(stringResource(R.string.sort_name)) }, leadingIcon = { Icon(Icons.AutoMirrored.Filled.Sort, null) }, onClick = { vm.sort(SortKey.NAME); more = false })
                    DropdownMenuItem(text = { Text(stringResource(R.string.sort_satellite)) }, onClick = { vm.sort(SortKey.SATELLITE_FREQUENCY); more = false })
                    DropdownMenuItem(text = { Text(stringResource(R.string.sort_type)) }, onClick = { vm.sort(SortKey.SERVICE_TYPE); more = false })
                }
            }
            DropdownMenu(expanded = addMenu, onDismissRequest = { addMenu = false }) {
                ui.lists.filter { it.first != ui.selectedList }.forEach { (id, name) ->
                    DropdownMenuItem(text = { Text(name) }, onClick = { vm.addSelectedTo(id); addMenu = false })
                }
            }
        }
    }
}

@Composable
private fun ChannelDetailsDialog(vm: EditorViewModel, serviceId: String, onRename: () -> Unit, onDismiss: () -> Unit) {
    val db = vm.database() ?: return
    val s = db.serviceById[serviceId] ?: return
    val t = db.transponderOf(s)
    val sat = t?.let { db.satelliteOf(it) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(s.name) },
        text = {
            SelectionContainer {
                Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    KeyValue(stringResource(R.string.detail_provider), s.provider ?: "—")
                    KeyValue(stringResource(R.string.detail_satellite), sat?.let { "${it.displayName} (${it.position.label()})" } ?: "—")
                    KeyValue(stringResource(R.string.detail_transponder), t?.tuning?.summary() ?: "—")
                    KeyValue(stringResource(R.string.col_type), "0x%02X · %s".format(s.serviceType, s.quality.name))
                    Text(stringResource(R.string.detail_ids), style = MaterialTheme.typography.titleSmall)
                    KeyValue("SID", "%d (0x%04X)".format(s.serviceId, s.serviceId))
                    KeyValue("TSID", t?.transportStreamId?.let { "%d (0x%04X)".format(it, it) } ?: "—")
                    KeyValue("ONID", t?.originalNetworkId?.let { "%d (0x%04X)".format(it, it) } ?: "—")
                    Text(stringResource(R.string.detail_pids), style = MaterialTheme.typography.titleSmall)
                    KeyValue("Video", s.pids.video?.let { "%d (0x%X)".format(it, it) } ?: "—")
                    s.pids.audio.forEach { a -> KeyValue("Audio ${a.codec}", "%d (0x%X)".format(a.pid, a.pid)) }
                    KeyValue("PCR", s.pids.pcr?.toString() ?: "—")
                    s.pids.teletext?.let { KeyValue("Teletext", it.toString()) }
                    s.pids.subtitle?.let { KeyValue("Subtitle", it.toString()) }
                    // CAIDs when the file lists them, else the file's own scrambled flag; "—" when the file stores neither.
                    val ca = when {
                        s.caSystemIds.isNotEmpty() -> s.caSystemIds.joinToString { "%04X".format(it) }
                        s.scrambledFlag == true -> stringResource(R.string.status_scrambled)
                        s.scrambledFlag == false -> stringResource(R.string.status_fta)
                        else -> "—"
                    }
                    KeyValue(stringResource(R.string.detail_ca), ca)
                    if (s.hidden) Text(stringResource(R.string.status_hidden), color = MaterialTheme.colorScheme.error)
                    if (s.locked) Text(stringResource(R.string.status_locked), color = MaterialTheme.colorScheme.error)
                }
            }
        },
        confirmButton = { TextButton(onClick = onRename) { Text(stringResource(R.string.editor_rename)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_close)) } },
    )
}
