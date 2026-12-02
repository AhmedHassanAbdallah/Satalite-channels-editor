package com.uce.app.ui.formats

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.uce.app.R
import com.uce.app.container
import com.uce.app.ui.common.LevelBadge
import com.uce.app.ui.common.SectionCard
import com.uce.app.ui.common.UceTopBar
import com.uce.formats.catalog.ResearchItem
import com.uce.formats.catalog.ResearchState
import com.uce.formats.catalog.ResearchStatus

/** Compatibility page: generated from adapter declarations and the research list — never hand-edited claims. */
@Composable
fun FormatsScreen(onBack: () -> Unit) {
    val registry = LocalContext.current.container.registry
    Scaffold(topBar = { UceTopBar(stringResource(R.string.formats_title), onBack) }) { padding ->
        LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            item { Text(stringResource(R.string.formats_disclaimer), style = MaterialTheme.typography.bodySmall) }
            item { Text(stringResource(R.string.formats_adapters), style = MaterialTheme.typography.titleMedium) }
            items(registry.descriptors, key = { it.id }) { d ->
                SectionCard(d.displayName) {
                    LevelBadge(d.level)
                    Text(d.family, style = MaterialTheme.typography.bodyMedium)
                    Text(stringResource(R.string.formats_devices), style = MaterialTheme.typography.titleSmall)
                    Text(d.manufacturers.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                    Text(stringResource(R.string.formats_files), style = MaterialTheme.typography.titleSmall)
                    Text(d.extensions.joinToString(", "), style = MaterialTheme.typography.bodySmall)
                    Text(stringResource(R.string.formats_verification), style = MaterialTheme.typography.titleSmall)
                    d.verification.forEach { Text("• $it", style = MaterialTheme.typography.bodySmall) }
                    if (d.notes.isNotEmpty()) {
                        Text(stringResource(R.string.formats_notes), style = MaterialTheme.typography.titleSmall)
                        d.notes.forEach { Text("• $it", style = MaterialTheme.typography.bodySmall) }
                    }
                }
            }
            item { Text(stringResource(R.string.formats_research), style = MaterialTheme.typography.titleMedium) }
            items(ResearchStatus.items, key = { it.family }) { r ->
                SectionCard(r.family) {
                    Text(
                        stringResource(if (r.kind == ResearchItem.Kind.SMART_TV) R.string.research_tv else R.string.research_receiver) + " · " +
                            stringResource(
                                when (r.state) {
                                    ResearchState.SAMPLES_AVAILABLE_NOT_ANALYSED -> R.string.research_samples_available
                                    ResearchState.ANALYSING -> R.string.research_analysing
                                    ResearchState.NEEDS_SAMPLES -> R.string.research_needs_samples
                                },
                            ),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.tertiary,
                    )
                    Text(r.note, style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }
}
