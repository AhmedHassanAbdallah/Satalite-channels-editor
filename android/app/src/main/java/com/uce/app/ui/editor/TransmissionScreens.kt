package com.uce.app.ui.editor

import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CleaningServices
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.uce.app.R
import com.uce.core.engine.match.NameTransfer
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteTuning
import kotlin.math.abs
import kotlin.math.roundToInt

private val PORTS = listOf(null, 1, 2, 3, 4)
private fun portLabel(p: Int?) = if (p == null) "—" else "ABCD"[p - 1].toString()

@Composable
fun EditorTabs(ui: EditorUi, vm: EditorViewModel) {
    val tabs = listOf(
        EditorTab.CHANNELS to stringResource(R.string.tab_channels),
        EditorTab.SATELLITES to stringResource(R.string.stat_satellites) + " (${ui.satellites.size})",
        EditorTab.TRANSPONDERS to stringResource(R.string.stat_transponders),
    )
    TabRow(selectedTabIndex = tabs.indexOfFirst { it.first == ui.tab }) {
        tabs.forEach { (tab, label) ->
            Tab(selected = ui.tab == tab, onClick = { vm.selectTab(tab) }, text = { Text(label, maxLines = 1, overflow = TextOverflow.Ellipsis) })
        }
    }
}

// ------------------------------------------------------------------ satellites

@Composable
fun SatellitesPane(ui: EditorUi, vm: EditorViewModel) {
    var editing by remember { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxSize()) {
        if (!ui.canEditSatellites) Note(stringResource(R.string.sat_read_only))
        LazyColumn(Modifier.fillMaxSize()) {
            items(ui.satellites, key = { it.id }) { s ->
                Column(
                    Modifier.fillMaxWidth().clickable(enabled = ui.canEditSatellites) { editing = s.id }.padding(horizontal = 16.dp, vertical = 10.dp),
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(s.name, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(s.position, style = MaterialTheme.typography.bodyMedium)
                    }
                    Text(
                        listOfNotNull(
                            s.lnb?.let { stringResource(R.string.sat_lnb_value, it) },
                            stringResource(R.string.sat_diseqc_value, portLabel(s.diseqcPort)),
                            s.motorPosition?.let { stringResource(R.string.sat_motor_value, it) },
                            stringResource(R.string.sat_counts, s.transponders, s.channels),
                        ).joinToString(" · "),
                        style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                HorizontalDivider()
            }
        }
    }
    editing?.let { id -> SatelliteDialog(vm, id) { editing = null } }
}

@Composable
private fun SatelliteDialog(vm: EditorViewModel, id: String, onDismiss: () -> Unit) {
    val sat = vm.satellite(id) ?: return onDismiss()
    val setup = sat.setup
    var name by remember { mutableStateOf(sat.name) }
    var degrees by remember { mutableStateOf("%.1f".format(java.util.Locale.ROOT, abs(sat.position.tenthsEast) / 10.0)) }
    var west by remember { mutableStateOf(sat.position.tenthsEast < 0) }
    var low by remember { mutableStateOf(setup?.lnbLowMHz?.toString() ?: "") }
    var high by remember { mutableStateOf(setup?.lnbHighMHz?.toString() ?: "") }
    var port by remember { mutableStateOf(setup?.diseqcPort) }
    var motorOn by remember { mutableStateOf(setup?.motorPosition != null) }
    var motor by remember { mutableStateOf((setup?.motorPosition ?: 1).toString()) }
    var error by remember { mutableStateOf<String?>(null) }
    val badNumber = stringResource(R.string.sat_invalid)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.sat_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(R.string.col_name)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        degrees, { degrees = it }, label = { Text(stringResource(R.string.sat_position)) }, singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal), modifier = Modifier.weight(1f),
                    )
                    FilterChip(selected = !west, onClick = { west = false }, label = { Text("E") })
                    FilterChip(selected = west, onClick = { west = true }, label = { Text("W") })
                }
                if (setup != null) {
                    Text(stringResource(R.string.sat_lnb), style = MaterialTheme.typography.titleSmall)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(low, { low = it }, label = { Text(stringResource(R.string.sat_lnb_low)) }, singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
                        OutlinedTextField(high, { high = it }, label = { Text(stringResource(R.string.sat_lnb_high)) }, singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.weight(1f))
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { low = "9750"; high = "10600" }) { Text("Ku 9750/10600") }
                        OutlinedButton(onClick = { low = "5150"; high = "5150" }) { Text("C 5150") }
                    }
                    Text(stringResource(R.string.sat_diseqc), style = MaterialTheme.typography.titleSmall)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        PORTS.forEach { p -> FilterChip(selected = port == p, onClick = { port = p }, label = { Text(if (p == null) stringResource(R.string.sat_none) else portLabel(p)) }) }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(motorOn, { motorOn = it })
                        Text(stringResource(R.string.sat_motor), Modifier.weight(1f))
                        if (motorOn) OutlinedTextField(motor, { motor = it }, singleLine = true, modifier = Modifier.width(96.dp),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number))
                    }
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val tenths = degrees.replace(',', '.').toDoubleOrNull()?.let { (it * 10).roundToInt() }
                val l = low.toIntOrNull()
                val h = high.toIntOrNull()
                val m = motor.toIntOrNull()
                when {
                    name.isBlank() || tenths == null || tenths !in 0..1800 -> error = badNumber
                    setup != null && (l == null || h == null || l !in 1..65535 || h !in 1..65535) -> error = badNumber
                    setup != null && motorOn && (m == null || m !in 1..255) -> error = badNumber
                    else -> {
                        vm.saveSatellite(
                            sat.copy(
                                name = name.trim(),
                                position = OrbitalPosition(if (west) -tenths else tenths),
                                setup = setup?.copy(lnbLowMHz = l!!, lnbHighMHz = h!!, diseqcPort = port, motorPosition = if (motorOn) m else null),
                            ),
                        )
                        onDismiss()
                    }
                }
            }) { Text(stringResource(R.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel)) } },
    )
}

// ------------------------------------------------------------------ transponders

@Composable
fun TranspondersPane(ui: EditorUi, vm: EditorViewModel) {
    var editing by remember { mutableStateOf<String?>(null) }
    var adding by remember { mutableStateOf(false) }
    var satMenu by remember { mutableStateOf(false) }
    var confirmCleanup by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize()) {
        if (!ui.canEditTransponders) Note(stringResource(R.string.tp_read_only))
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
                TextButton(onClick = { satMenu = true }) {
                    Text(ui.satellites.firstOrNull { it.id == ui.transponderSatellite }?.name ?: stringResource(R.string.tp_all_satellites), maxLines = 1)
                }
                DropdownMenu(satMenu, { satMenu = false }) {
                    DropdownMenuItem(text = { Text(stringResource(R.string.tp_all_satellites)) }, onClick = { vm.setTransponderSatellite(null); satMenu = false })
                    ui.satellites.forEach { s -> DropdownMenuItem(text = { Text("${s.name} (${s.position})") }, onClick = { vm.setTransponderSatellite(s.id); satMenu = false }) }
                }
            }
            if (ui.canEditTransponders) {
                TextButton(onClick = { confirmCleanup = true }, enabled = ui.emptyTransponders > 0) {
                    Icon(Icons.Filled.CleaningServices, null, Modifier.size(18.dp)); Spacer(Modifier.width(4.dp))
                    Text(stringResource(R.string.tp_cleanup, ui.emptyTransponders))
                }
                TextButton(onClick = { adding = true }, enabled = ui.satellites.isNotEmpty()) {
                    Icon(Icons.Filled.Add, null, Modifier.size(18.dp)); Text(stringResource(R.string.tp_add))
                }
            }
        }
        HorizontalDivider()
        LazyColumn(Modifier.fillMaxSize()) {
            items(ui.transponders, key = { it.id }) { t ->
                Row(
                    Modifier.fillMaxWidth().clickable(enabled = ui.canEditTransponders) { editing = t.id }.padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(t.summary, style = MaterialTheme.typography.bodyMedium)
                        Text(t.satellite, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Text(
                        stringResource(R.string.tp_channels, t.channels), style = MaterialTheme.typography.labelMedium,
                        color = if (t.channels == 0) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                HorizontalDivider()
            }
        }
    }
    if (adding) TransponderDialog(vm, null, ui.transponderSatellite ?: ui.satellites.firstOrNull()?.id) { adding = false }
    editing?.let { id -> TransponderDialog(vm, id, null) { editing = null } }
    if (confirmCleanup) {
        AlertDialog(
            onDismissRequest = { confirmCleanup = false },
            title = { Text(stringResource(R.string.tp_cleanup, ui.emptyTransponders)) },
            text = { Text(stringResource(R.string.tp_cleanup_confirm, ui.emptyTransponders)) },
            confirmButton = { TextButton(onClick = { vm.removeEmptyTransponders(); confirmCleanup = false }) { Text(stringResource(R.string.common_delete)) } },
            dismissButton = { TextButton(onClick = { confirmCleanup = false }) { Text(stringResource(R.string.common_cancel)) } },
        )
    }
}

@Composable
private fun TransponderDialog(vm: EditorViewModel, id: String?, defaultSatellite: String?, onDismiss: () -> Unit) {
    val existing = id?.let { vm.transponder(it) }
    val tuning = existing?.tuning as? SatelliteTuning
    if (id != null && tuning == null) return onDismiss()
    val choices = remember { vm.satelliteChoices() }
    var sat by remember { mutableStateOf(existing?.satelliteId ?: defaultSatellite) }
    var freq by remember { mutableStateOf(tuning?.let { (it.frequencyKHz / 1000).toString() } ?: "") }
    var sr by remember { mutableStateOf(tuning?.let { (it.symbolRate / 1000).toString() } ?: "27500") }
    var pol by remember { mutableStateOf(tuning?.polarization ?: Polarization.HORIZONTAL) }
    var satMenu by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val badNumber = stringResource(R.string.tp_invalid)

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (id == null) R.string.tp_add else R.string.tp_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Box {
                    OutlinedButton(onClick = { satMenu = true }, modifier = Modifier.fillMaxWidth()) {
                        Text(choices.firstOrNull { it.first == sat }?.second ?: stringResource(R.string.detail_satellite), maxLines = 1)
                    }
                    DropdownMenu(satMenu, { satMenu = false }) {
                        choices.forEach { (sid, label) -> DropdownMenuItem(text = { Text(label) }, onClick = { sat = sid; satMenu = false }) }
                    }
                }
                OutlinedTextField(freq, { freq = it }, label = { Text(stringResource(R.string.tp_frequency)) }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
                OutlinedTextField(sr, { sr = it }, label = { Text(stringResource(R.string.tp_symbol_rate)) }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number), modifier = Modifier.fillMaxWidth())
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(selected = pol == Polarization.HORIZONTAL, onClick = { pol = Polarization.HORIZONTAL }, label = { Text("H") })
                    FilterChip(selected = pol == Polarization.VERTICAL, onClick = { pol = Polarization.VERTICAL }, label = { Text("V") })
                }
                if (id != null) {
                    TextButton(onClick = { confirmDelete = true }) { Text(stringResource(R.string.tp_delete), color = MaterialTheme.colorScheme.error) }
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val f = freq.toIntOrNull()
                val s = sr.toIntOrNull()
                val satId = sat
                if (satId == null || f == null || s == null || f !in 2000..22000 || s !in 100..100000) {
                    error = badNumber
                } else {
                    vm.saveTransponder(id, satId, f, s, pol)
                    onDismiss()
                }
            }) { Text(stringResource(R.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.common_cancel)) } },
    )
    if (confirmDelete && id != null) {
        val n = vm.transponderChannels(id)
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(R.string.tp_delete)) },
            text = { Text(stringResource(R.string.tp_delete_confirm, n)) },
            confirmButton = { TextButton(onClick = { vm.deleteTransponder(id); confirmDelete = false; onDismiss() }) { Text(stringResource(R.string.common_delete)) } },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(R.string.common_cancel)) } },
        )
    }
}

// ------------------------------------------------------------------ name transfer wizard

@Composable
fun NameTransferDialog(state: TransferState, vm: EditorViewModel) {
    AlertDialog(
        onDismissRequest = vm::dismissNameTransfer,
        title = { Text(stringResource(R.string.transfer_title)) },
        text = {
            when (state) {
                TransferState.Loading -> Row(verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp); Spacer(Modifier.width(12.dp))
                    Text(stringResource(R.string.transfer_reading))
                }
                is TransferState.Failed -> Text(stringResource(R.string.transfer_failed, state.message))
                is TransferState.Ready -> Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    val r = state.result
                    Text(state.source, style = MaterialTheme.typography.labelMedium)
                    Text(stringResource(R.string.transfer_summary, r.matches.size, r.unchanged, r.ambiguous, r.unmatched))
                    Text(stringResource(R.string.transfer_rules), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    HorizontalDivider()
                    r.matches.take(200).forEach { m ->
                        Text("${m.currentName} → ${m.newName}${if (m.quality == NameTransfer.Quality.PIDS) "  (PID)" else ""}", style = MaterialTheme.typography.bodySmall)
                    }
                    if (r.matches.size > 200) Text("…")
                }
            }
        },
        confirmButton = {
            val ready = state as? TransferState.Ready
            TextButton(onClick = vm::applyNameTransfer, enabled = ready != null && ready.result.matches.isNotEmpty()) {
                Text(stringResource(R.string.transfer_apply, ready?.result?.matches?.size ?: 0))
            }
        },
        dismissButton = { TextButton(onClick = vm::dismissNameTransfer) { Text(stringResource(R.string.common_cancel)) } },
    )
}

@Composable
private fun Note(text: String) {
    Text(text, Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
}
