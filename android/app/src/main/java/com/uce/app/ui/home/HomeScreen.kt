package com.uce.app.ui.home

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FolderOpen
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Inventory2
import androidx.compose.material.icons.filled.Science
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Tv
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.uce.app.R
import com.uce.app.container
import com.uce.app.ui.common.UceTopBar

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomeScreen(
    onImported: () -> Unit,
    onOpenProject: (Long) -> Unit,
    onProjects: () -> Unit,
    onFormats: () -> Unit,
    onSamples: () -> Unit,
    onSettings: () -> Unit,
) {
    val context = LocalContext.current
    val container = context.container
    val projectsFlow = remember { container.projects.observeProjects() }
    val projects by projectsFlow.collectAsState(initial = emptyList())
    // Storage Access Framework picker: phone storage, SD card and USB OTG drives, no storage permission.
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) {
            container.pendingUris = uris
            onImported()
        }
    }
    Scaffold(topBar = { UceTopBar(stringResource(R.string.app_name), onBack = null) }) { padding ->
        LazyColumn(
            Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Card(
                    onClick = { picker.launch(arrayOf("*/*")) },
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.primaryContainer),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    ListItem(
                        headlineContent = { Text(stringResource(R.string.home_open_file), style = MaterialTheme.typography.titleLarge) },
                        supportingContent = { Text(stringResource(R.string.home_open_file_desc)) },
                        leadingContent = { Icon(Icons.Filled.FolderOpen, contentDescription = null) },
                    )
                }
            }
            projects.firstOrNull()?.let { last ->
                item {
                    HomeAction(Icons.Filled.History, stringResource(R.string.home_continue), last.name) { onOpenProject(last.id) }
                }
            }
            item { HomeAction(Icons.Filled.Inventory2, stringResource(R.string.home_projects), projects.size.toString(), onProjects) }
            item { HomeAction(Icons.Filled.Tv, stringResource(R.string.home_formats), null, onFormats) }
            item { HomeAction(Icons.Filled.Science, stringResource(R.string.home_samples), null, onSamples) }
            item { HomeAction(Icons.Filled.Settings, stringResource(R.string.home_settings), null, onSettings) }
            item {
                // Planned features are described, not shown as buttons, so nothing on screen is non-functional.
                OutlinedCard(Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(stringResource(R.string.home_planned_title), style = MaterialTheme.typography.titleSmall)
                        Text(stringResource(R.string.home_planned_body), style = MaterialTheme.typography.bodySmall)
                        Text(stringResource(R.string.home_offline_note), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun HomeAction(icon: ImageVector, title: String, trailing: String?, onClick: () -> Unit) {
    Card(onClick = onClick, modifier = Modifier.fillMaxWidth()) {
        ListItem(
            headlineContent = { Text(title) },
            leadingContent = { Icon(icon, contentDescription = null) },
            trailingContent = trailing?.let { { Text(it, maxLines = 1) } },
        )
    }
}
