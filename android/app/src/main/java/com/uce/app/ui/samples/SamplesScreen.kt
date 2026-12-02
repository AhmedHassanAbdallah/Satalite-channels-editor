package com.uce.app.ui.samples

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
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
import com.uce.app.R
import com.uce.app.container
import com.uce.app.data.SampleFileEntity
import com.uce.app.io.ExportWriter
import com.uce.app.ui.common.UceTopBar
import com.uce.app.ui.common.fileSize
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SamplesScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    val repo = context.container.samples
    val flow = remember { repo.observeAll() }
    val samples by flow.collectAsState(initial = emptyList())
    var open by remember { mutableStateOf<SampleFileEntity?>(null) }
    Scaffold(topBar = { UceTopBar(stringResource(R.string.samples_title), onBack) }) { padding ->
        if (samples.isEmpty()) {
            Box(Modifier.fillMaxSize().padding(padding).padding(24.dp), contentAlignment = Alignment.Center) { Text(stringResource(R.string.samples_empty)) }
        } else {
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                items(samples, key = { it.id }) { s ->
                    Card(onClick = { open = s }, modifier = Modifier.fillMaxWidth()) {
                        ListItem(
                            headlineContent = { Text(s.fileName) },
                            supportingContent = {
                                Text(
                                    listOf(fileSize(s.size), s.sha256.take(12), s.manufacturer, s.model).filter { it.isNotBlank() }.joinToString(" · ") + "\n" +
                                        stringResource(R.string.samples_detected, s.detectedFormat ?: stringResource(R.string.samples_unknown)),
                                )
                            },
                            trailingContent = {
                                IconButton(onClick = {
                                    context.startActivity(android.content.Intent.createChooser(ExportWriter.shareText(s.fileName, s.report + deviceInfo(s)), null))
                                }) { Icon(Icons.Filled.Share, stringResource(R.string.analysis_share_report)) }
                            },
                        )
                    }
                }
            }
        }
    }
    open?.let { s -> SampleDialog(s, onDismiss = { open = null }) }
}

private fun deviceInfo(s: SampleFileEntity) =
    if (s.manufacturer.isBlank() && s.model.isBlank() && s.notes.isBlank()) "" else "\n== Device information from user ==\n${s.manufacturer} ${s.model}\n${s.notes}\n"

@Composable
private fun SampleDialog(sample: SampleFileEntity, onDismiss: () -> Unit) {
    val repo = LocalContext.current.container.samples
    val scope = rememberCoroutineScope()
    var manufacturer by remember { mutableStateOf(sample.manufacturer) }
    var model by remember { mutableStateOf(sample.model) }
    var notes by remember { mutableStateOf(sample.notes) }
    var similar by remember { mutableStateOf<List<Pair<SampleFileEntity, Double>>?>(null) }
    LaunchedEffect(sample.id) { similar = repo.similarTo(sample) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(sample.fileName) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.samples_device_info), style = MaterialTheme.typography.titleSmall)
                OutlinedTextField(manufacturer, { manufacturer = it }, label = { Text(stringResource(R.string.project_manufacturer)) }, singleLine = true)
                OutlinedTextField(model, { model = it }, label = { Text(stringResource(R.string.project_model)) }, singleLine = true)
                OutlinedTextField(notes, { notes = it }, label = { Text(stringResource(R.string.project_notes)) })
                Text(stringResource(R.string.samples_similar), style = MaterialTheme.typography.titleSmall)
                val list = similar
                when {
                    list == null -> Text("…")
                    list.isEmpty() -> Text(stringResource(R.string.samples_none_similar), style = MaterialTheme.typography.bodySmall)
                    else -> list.forEach { (other, score) -> Text("%.0f%% · %s".format(score * 100, other.fileName), style = MaterialTheme.typography.bodySmall) }
                }
                TextButton(onClick = { scope.launch { repo.delete(sample.id); onDismiss() } }) {
                    Icon(Icons.Filled.Delete, null)
                    Text(stringResource(R.string.common_delete))
                }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                scope.launch { repo.update(sample.copy(manufacturer = manufacturer.trim(), model = model.trim(), notes = notes.trim())); onDismiss() }
            }) { Text(stringResource(R.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel)) } },
    )
}
