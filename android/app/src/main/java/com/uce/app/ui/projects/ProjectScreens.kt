package com.uce.app.ui.projects

import android.content.Intent
import android.net.Uri
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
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
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.uce.app.AppContainer
import com.uce.app.R
import com.uce.app.container
import com.uce.app.data.FileVersionEntity
import com.uce.app.data.ProjectEntity
import com.uce.app.data.VersionKind
import com.uce.app.io.ExportWriter
import com.uce.app.ui.common.ConfirmDialog
import com.uce.app.ui.common.KeyValue
import com.uce.app.ui.common.LevelBadge
import com.uce.app.ui.common.SectionCard
import com.uce.app.ui.common.TextInputDialog
import com.uce.app.ui.common.UceTopBar
import com.uce.app.ui.common.fileSize
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProjectsScreen(onBack: () -> Unit, onOpen: (Long) -> Unit) {
    val container = LocalContext.current.container
    val flow = remember { container.projects.observeProjects() }
    val projects by flow.collectAsState(initial = emptyList())
    Scaffold(topBar = { UceTopBar(stringResource(R.string.projects_title), onBack) }) { padding ->
        if (projects.isEmpty()) {
            Box(Modifier.fillMaxSize().padding(padding).padding(24.dp), contentAlignment = Alignment.Center) {
                Text(stringResource(R.string.projects_empty))
            }
        } else {
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(projects, key = { it.id }) { p ->
                    Card(onClick = { onOpen(p.id) }, modifier = Modifier.fillMaxWidth()) {
                        ListItem(
                            headlineContent = { Text(p.name) },
                            supportingContent = {
                                Text(listOf(p.manufacturer, p.model, container.registry.byId(p.formatId ?: "")?.descriptor?.displayName ?: stringResource(R.string.samples_unknown))
                                    .filter { it.isNotBlank() }.joinToString(" · "))
                            },
                            trailingContent = { Text(DateUtils.getRelativeTimeSpanString(p.updatedAt).toString(), style = MaterialTheme.typography.labelSmall) },
                        )
                    }
                }
            }
        }
    }
}

class ProjectDetailViewModel(private val container: AppContainer, val projectId: Long) : ViewModel() {
    val project = container.projects.observeProject(projectId)
    val versions = container.projects.observeVersions(projectId)
    private val _messages = MutableSharedFlow<Int>(extraBufferCapacity = 4)
    val messages = _messages.asSharedFlow()
    private val _shares = MutableSharedFlow<Intent>(extraBufferCapacity = 2)
    val shares = _shares.asSharedFlow()
    private val _duplicated = MutableSharedFlow<Long>(extraBufferCapacity = 1)
    val duplicated = _duplicated.asSharedFlow()

    fun update(p: ProjectEntity) = viewModelScope.launch { container.projects.update(p); _messages.emit(R.string.project_saved) }

    fun delete(onDone: () -> Unit) = viewModelScope.launch { container.projects.delete(projectId); onDone() }

    fun duplicate(name: String) = viewModelScope.launch { _duplicated.emit(container.projects.duplicate(projectId, name)) }

    suspend fun suggestedName(version: FileVersionEntity): String = ExportWriter.suggestedName(container.projects.loadBundle(version))

    fun exportTo(context: android.content.Context, uri: Uri, version: FileVersionEntity) = viewModelScope.launch {
        val ok = runCatching {
            val bundle = container.projects.loadBundle(version)
            withContext(Dispatchers.IO) { ExportWriter.writeTo(context.contentResolver, uri, bundle) }
        }.isSuccess
        _messages.emit(if (ok) R.string.project_exported else R.string.common_error)
    }

    fun share(context: android.content.Context, version: FileVersionEntity) = viewModelScope.launch {
        val bundle = container.projects.loadBundle(version)
        val intent = withContext(Dispatchers.IO) { ExportWriter.shareIntent(context, bundle) }
        _shares.emit(Intent.createChooser(intent, null))
    }
}

@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
fun ProjectDetailScreen(
    projectId: Long,
    onBack: () -> Unit,
    onEdit: (Long) -> Unit,
    onDeleted: () -> Unit,
    onOpenProject: (Long) -> Unit,
) {
    val context = LocalContext.current
    val container = context.container
    val vm: ProjectDetailViewModel = viewModel(key = "project-$projectId", factory = viewModelFactory { initializer { ProjectDetailViewModel(container, projectId) } })
    val project by vm.project.collectAsState(initial = null)
    val versions by vm.versions.collectAsState(initial = emptyList())
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    var exporting by remember { mutableStateOf<FileVersionEntity?>(null) }
    var confirmDelete by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    var duplicating by remember { mutableStateOf(false) }
    var editingDetails by remember { mutableStateOf(false) }

    val createDocument = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")) { uri ->
        val v = exporting
        if (uri != null && v != null) vm.exportTo(context, uri, v)
        exporting = null
    }
    LaunchedEffect(vm) { vm.messages.collect { snackbar.showSnackbar(context.getString(it)) } }
    LaunchedEffect(vm) { vm.shares.collect { context.startActivity(it) } }
    LaunchedEffect(vm) { vm.duplicated.collect { onOpenProject(it) } }

    val p = project
    Scaffold(
        topBar = {
            UceTopBar(p?.name ?: "", onBack) {
                IconButton(onClick = { renaming = true }) { Icon(Icons.Filled.Edit, stringResource(R.string.project_rename)) }
                IconButton(onClick = { duplicating = true }) { Icon(Icons.Filled.ContentCopy, stringResource(R.string.project_duplicate)) }
                IconButton(onClick = { confirmDelete = true }) { Icon(Icons.Filled.Delete, stringResource(R.string.project_delete)) }
            }
        },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        if (p == null) return@Scaffold
        val descriptor = p.formatId?.let { container.registry.byId(it)?.descriptor }
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item {
                SectionCard(stringResource(R.string.project_details)) {
                    KeyValue(stringResource(R.string.project_format), descriptor?.displayName ?: stringResource(R.string.samples_unknown))
                    descriptor?.let { LevelBadge(it.level) }
                    KeyValue(stringResource(R.string.project_manufacturer), p.manufacturer.ifBlank { "—" })
                    KeyValue(stringResource(R.string.project_model), p.model.ifBlank { "—" })
                    KeyValue(stringResource(R.string.project_firmware), p.firmware.ifBlank { "—" })
                    if (p.notes.isNotBlank()) KeyValue(stringResource(R.string.project_notes), p.notes)
                    TextButton(onClick = { editingDetails = true }) { Text(stringResource(R.string.project_edit_details)) }
                }
            }
            item { Text(stringResource(R.string.project_versions), style = MaterialTheme.typography.titleMedium) }
            items(versions, key = { it.id }) { v ->
                Card(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            stringResource(if (v.kind == VersionKind.ORIGINAL) R.string.project_original else R.string.project_working),
                            style = MaterialTheme.typography.titleSmall,
                        )
                        Text(
                            DateUtils.formatDateTime(context, v.createdAt, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_TIME) +
                                " · ${v.fileCount} · " + fileSize(v.totalBytes),
                            style = MaterialTheme.typography.bodySmall,
                        )
                        if (v.summary.isNotBlank()) Text(v.summary, style = MaterialTheme.typography.bodySmall, maxLines = 4)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            if (descriptor?.level?.canRead == true) {
                                OutlinedButton(onClick = { onEdit(v.id) }) { Text(stringResource(R.string.project_open_editor)) }
                            }
                            OutlinedButton(onClick = {
                                exporting = v
                                scope.launch { createDocument.launch(vm.suggestedName(v)) }
                            }) { Text(stringResource(R.string.project_export)) }
                            OutlinedButton(onClick = { vm.share(context, v) }) { Text(stringResource(R.string.project_share)) }
                        }
                        if (v.fileCount > 1) Text(stringResource(R.string.project_export_zip_note), style = MaterialTheme.typography.labelSmall)
                    }
                }
            }
            if (descriptor?.level?.canRead != true) item { Text(stringResource(R.string.project_not_editable), style = MaterialTheme.typography.bodySmall) }
        }
    }

    if (p != null && renaming) TextInputDialog(stringResource(R.string.project_rename), p.name, { vm.update(p.copy(name = it)) }, { renaming = false })
    if (p != null && duplicating) TextInputDialog(stringResource(R.string.project_duplicate), p.name + " (2)", { vm.duplicate(it) }, { duplicating = false })
    if (confirmDelete) ConfirmDialog(
        stringResource(R.string.project_delete), stringResource(R.string.project_delete_confirm), stringResource(R.string.common_delete),
        onConfirm = { vm.delete(onDeleted) }, onDismiss = { confirmDelete = false },
    )
    if (p != null && editingDetails) DeviceDetailsDialog(p, onSave = { vm.update(it) }, onDismiss = { editingDetails = false })
}

@Composable
private fun DeviceDetailsDialog(p: ProjectEntity, onSave: (ProjectEntity) -> Unit, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(p.name) }
    var manufacturer by remember { mutableStateOf(p.manufacturer) }
    var model by remember { mutableStateOf(p.model) }
    var firmware by remember { mutableStateOf(p.firmware) }
    var notes by remember { mutableStateOf(p.notes) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.project_details)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.project_name)) }, singleLine = true)
                OutlinedTextField(manufacturer, { manufacturer = it }, label = { Text(stringResource(R.string.project_manufacturer)) }, singleLine = true)
                OutlinedTextField(model, { model = it }, label = { Text(stringResource(R.string.project_model)) }, singleLine = true)
                OutlinedTextField(firmware, { firmware = it }, label = { Text(stringResource(R.string.project_firmware)) }, singleLine = true)
                OutlinedTextField(notes, { notes = it }, label = { Text(stringResource(R.string.project_notes)) })
            }
        },
        confirmButton = {
            TextButton(enabled = name.isNotBlank(), onClick = {
                onSave(p.copy(name = name.trim(), manufacturer = manufacturer.trim(), model = model.trim(), firmware = firmware.trim(), notes = notes.trim()))
                onDismiss()
            }) { Text(stringResource(R.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel)) } },
    )
}
