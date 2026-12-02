package com.uce.app.ui.analysis

import android.app.Application
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import com.uce.app.R
import com.uce.app.container
import com.uce.app.io.ExportWriter
import com.uce.app.ui.common.KeyValue
import com.uce.app.ui.common.LevelBadge
import com.uce.app.ui.common.SectionCard
import com.uce.app.ui.common.StatsGrid
import com.uce.app.ui.common.TextInputDialog
import com.uce.app.ui.common.fileSize
import com.uce.core.engine.detect.AnalysisReport
import com.uce.core.engine.detect.ReadOutcome
import com.uce.core.engine.detect.ReportFormatter
import com.uce.core.engine.io.SourceBundle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

sealed interface AnalysisState {
    data object Loading : AnalysisState
    data class Failed(val message: String) : AnalysisState
    data class Ready(val bundle: SourceBundle, val report: AnalysisReport) : AnalysisState
}

sealed interface AnalysisEvent {
    data class ProjectCreated(val id: Long) : AnalysisEvent
    data class SamplesSaved(val count: Int) : AnalysisEvent
}

class AnalysisViewModel(app: Application) : AndroidViewModel(app) {
    private val container = app.container
    private val _state = MutableStateFlow<AnalysisState>(AnalysisState.Loading)
    val state: StateFlow<AnalysisState> = _state.asStateFlow()
    private val _events = MutableSharedFlow<AnalysisEvent>(extraBufferCapacity = 4)
    val events = _events.asSharedFlow()

    init {
        val uris = container.pendingUris
        viewModelScope.launch {
            _state.value = try {
                withContext(Dispatchers.IO) {
                    val bundle = container.importReader.read(uris)
                    AnalysisState.Ready(bundle, container.detection.analyze(bundle))
                }
            } catch (e: Exception) {
                AnalysisState.Failed(e.message ?: e.toString())
            }
        }
    }

    fun createProject(name: String) {
        val ready = _state.value as? AnalysisState.Ready ?: return
        viewModelScope.launch {
            val id = container.projects.createProject(name, ready.bundle, ready.report.selected?.descriptor?.id)
            _events.emit(AnalysisEvent.ProjectCreated(id))
        }
    }

    fun saveSamples() {
        val ready = _state.value as? AnalysisState.Ready ?: return
        viewModelScope.launch {
            _events.emit(AnalysisEvent.SamplesSaved(container.samples.saveFromAnalysis(ready.bundle, ready.report)))
        }
    }
}

@Composable
fun AnalysisScreen(onBack: () -> Unit, onProjectCreated: (Long) -> Unit) {
    val vm: AnalysisViewModel = viewModel()
    val state by vm.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val snackbar = remember { SnackbarHostState() }
    var askName by remember { mutableStateOf(false) }
    LaunchedEffect(vm) {
        vm.events.collect { e ->
            when (e) {
                is AnalysisEvent.ProjectCreated -> onProjectCreated(e.id)
                is AnalysisEvent.SamplesSaved -> snackbar.showSnackbar(context.getString(R.string.analysis_sample_saved, e.count))
            }
        }
    }

    Scaffold(
        topBar = { com.uce.app.ui.common.UceTopBar(stringResource(R.string.analysis_title), onBack) },
        snackbarHost = { SnackbarHost(snackbar) },
    ) { padding ->
        when (val s = state) {
            AnalysisState.Loading -> Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CircularProgressIndicator()
                    Text(stringResource(R.string.analysis_reading))
                }
            }
            is AnalysisState.Failed -> Box(Modifier.fillMaxSize().padding(padding).padding(24.dp), contentAlignment = Alignment.Center) {
                SectionCard(stringResource(R.string.analysis_failed)) { Text(s.message) }
            }
            is AnalysisState.Ready -> AnalysisContent(
                s.report,
                Modifier.padding(padding),
                onCreate = { askName = true },
                onSaveSample = vm::saveSamples,
                onShare = {
                    val text = ReportFormatter.render(s.report)
                    context.startActivity(android.content.Intent.createChooser(ExportWriter.shareText(s.report.label, text), null))
                },
            )
        }
    }
    val ready = state as? AnalysisState.Ready
    if (askName && ready != null) {
        TextInputDialog(
            title = stringResource(R.string.project_name),
            initial = ready.bundle.label.substringBeforeLast('.'),
            onConfirm = vm::createProject,
            onDismiss = { askName = false },
        )
    }
}

@Composable
private fun AnalysisContent(report: AnalysisReport, modifier: Modifier, onCreate: () -> Unit, onSaveSample: () -> Unit, onShare: () -> Unit) {
    LazyColumn(modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            val sel = report.selected
            if (sel != null) {
                SectionCard(stringResource(R.string.analysis_identified)) {
                    Text(sel.descriptor.displayName, style = MaterialTheme.typography.titleLarge)
                    Text(sel.descriptor.family, style = MaterialTheme.typography.bodyMedium)
                    LevelBadge(sel.descriptor.level)
                    Text(stringResource(R.string.analysis_confidence, sel.detection.confidence))
                    sel.detection.version?.let { Text(stringResource(R.string.analysis_version, it)) }
                    Text(stringResource(R.string.analysis_evidence), style = MaterialTheme.typography.titleSmall)
                    sel.detection.evidence.forEach { e -> Text((if (e.matched) "✓ " else "✗ ") + e.description, style = MaterialTheme.typography.bodySmall) }
                }
            } else {
                SectionCard(stringResource(R.string.analysis_unknown)) { Text(stringResource(R.string.analysis_unknown_body)) }
            }
        }
        val others = report.candidates.filter { it != report.selected }
        if (others.isNotEmpty()) item {
            SectionCard(stringResource(R.string.analysis_candidates)) {
                others.forEach { Text("${it.descriptor.displayName}: ${it.detection.confidence}%") }
            }
        }
        when (val r = report.readOutcome) {
            is ReadOutcome.Success -> item {
                SectionCard(stringResource(R.string.analysis_content)) {
                    StatsGrid(r.stats)
                    if (r.result.warnings.isNotEmpty()) {
                        Text(stringResource(R.string.analysis_warnings), style = MaterialTheme.typography.titleSmall)
                        r.result.warnings.take(20).forEach { Text("• $it", style = MaterialTheme.typography.bodySmall) }
                    }
                }
            }
            is ReadOutcome.Failure -> item { SectionCard(stringResource(R.string.common_error)) { Text(stringResource(R.string.analysis_read_failed, r.message)) } }
            ReadOutcome.NotSupported -> item { SectionCard(stringResource(R.string.analysis_content)) { Text(stringResource(R.string.analysis_read_unsupported)) } }
            null -> {}
        }
        item {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = onCreate, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.analysis_create_project)) }
                if (report.isUnknown) {
                    OutlinedButton(onClick = onSaveSample, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.analysis_save_sample)) }
                }
                OutlinedButton(onClick = onShare, modifier = Modifier.fillMaxWidth()) { Text(stringResource(R.string.analysis_share_report)) }
            }
        }
        item {
            SectionCard(stringResource(R.string.analysis_files)) {
                report.probes.forEach { p ->
                    Text(p.path, style = MaterialTheme.typography.titleSmall)
                    KeyValue(stringResource(R.string.label_size), fileSize(p.size.toLong()))
                    KeyValue("SHA-256", "\u2066" + p.sha256.take(16) + "…\u2069")
                    KeyValue(stringResource(R.string.label_entropy), "%.2f".format(p.entropy))
                    if (p.signatures.isNotEmpty()) KeyValue(stringResource(R.string.label_signature), p.signatures.joinToString { it.label })
                    // Hex dumps are left-to-right data; without this an Arabic (RTL) layout scrambles the columns.
                    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())) {
                            Text(
                                p.headerHexDump.lines().take(8).joinToString("\n"),
                                fontFamily = FontFamily.Monospace,
                                fontSize = 10.sp,
                                style = LocalTextStyle.current.copy(textDirection = TextDirection.Ltr),
                                softWrap = false,
                            )
                        }
                    }
                }
            }
        }
        if (report.observations.isNotEmpty()) item {
            SectionCard(stringResource(R.string.analysis_observations)) {
                report.observations.forEach { Text("• $it", style = MaterialTheme.typography.bodySmall) }
            }
        }
    }
}
