package com.uce.app.ui.editor

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.uce.app.AppContainer
import com.uce.core.engine.edit.AddToList
import com.uce.core.engine.edit.DeleteServices
import com.uce.core.engine.edit.EditOperation
import com.uce.core.engine.edit.EditSession
import com.uce.core.engine.edit.MoveEntries
import com.uce.core.engine.edit.RemoveEntries
import com.uce.core.engine.edit.RenameService
import com.uce.core.engine.edit.SetHidden
import com.uce.core.engine.edit.SetLocked
import com.uce.core.engine.edit.AddTransponder
import com.uce.core.engine.edit.DeleteTransponders
import com.uce.core.engine.edit.RemoveEmptyTransponders
import com.uce.core.engine.edit.RenameServices
import com.uce.core.engine.edit.UpdateSatellite
import com.uce.core.engine.edit.UpdateTransponder
import com.uce.core.engine.detect.ReadOutcome
import com.uce.core.engine.match.NameTransfer
import com.uce.core.model.Polarization
import com.uce.core.model.Satellite
import com.uce.core.model.Transponder
import android.net.Uri
import com.uce.core.engine.edit.SortKey
import com.uce.core.engine.edit.SortList
import com.uce.core.engine.export.ExportOutcome
import com.uce.core.engine.export.ExportPipeline
import com.uce.core.engine.format.FormatAdapter
import com.uce.core.engine.io.SourceBundle
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ListEntry
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import com.uce.core.model.ServiceKind
import com.uce.core.model.VideoQuality
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class RowType { SERVICE, MARKER, OPAQUE }

enum class EditorTab { CHANNELS, SATELLITES, TRANSPONDERS }

data class SatelliteRow(
    val id: String,
    val name: String,
    val position: String,
    val lnb: String?,
    /** 1–4 = A–D, null = none. */
    val diseqcPort: Int?,
    val motorPosition: Int?,
    val transponders: Int,
    val channels: Int,
)

data class TransponderRow(
    val id: String,
    val satelliteId: String?,
    val satellite: String,
    val summary: String,
    val channels: Int,
)

sealed interface TransferState {
    data object Loading : TransferState
    data class Failed(val message: String) : TransferState
    data class Ready(val source: String, val result: NameTransfer.Result) : TransferState
}

enum class Filter { ALL, TV, RADIO, FTA, SCRAMBLED, HD, HIDDEN, LOCKED }

data class ChannelRow(
    val key: String,
    /** Index inside the selected list (list mode), null in "all channels" mode. */
    val entryIndex: Int?,
    val serviceId: String?,
    val number: Int,
    val name: String,
    val satellite: String,
    val tuning: String,
    val kind: ServiceKind?,
    val quality: VideoQuality?,
    val scrambled: Boolean,
    val hidden: Boolean,
    val type: RowType,
    val locked: Boolean = false,
    /** Favourite lists (1-based position among the favourite lists) that contain this channel. */
    val favourites: List<Int> = emptyList(),
)

data class EditorUi(
    val loading: Boolean = true,
    val error: String? = null,
    val formatName: String = "",
    val canWrite: Boolean = false,
    val lists: List<Pair<String, String>> = emptyList(),
    val selectedList: String? = null,
    val filter: Filter = Filter.ALL,
    val query: String = "",
    val rows: List<ChannelRow> = emptyList(),
    val selection: Set<String> = emptySet(),
    val canUndo: Boolean = false,
    val canRedo: Boolean = false,
    val dirty: Boolean = false,
    val saving: Boolean = false,
    val supportsLock: Boolean = false,
    val supportsHidden: Boolean = true,
    val tab: EditorTab = EditorTab.CHANNELS,
    val satellites: List<SatelliteRow> = emptyList(),
    val transponders: List<TransponderRow> = emptyList(),
    val transponderSatellite: String? = null,
    val emptyTransponders: Int = 0,
    val canEditSatellites: Boolean = false,
    val canEditTransponders: Boolean = false,
    val transfer: TransferState? = null,
) {
    /** Reordering only makes sense on the unfiltered list. */
    val canReorder: Boolean get() = selectedList != null && filter == Filter.ALL && query.isBlank()
}

sealed interface EditorEvent {
    data object Saved : EditorEvent
    data class VerificationFailed(val differences: List<String>) : EditorEvent
    data class Refused(val reason: String) : EditorEvent
}

class EditorViewModel(private val container: AppContainer, private val projectId: Long, versionId: Long) : ViewModel() {
    private val _ui = MutableStateFlow(EditorUi())
    val ui: StateFlow<EditorUi> = _ui.asStateFlow()
    private val _events = MutableSharedFlow<EditorEvent>(extraBufferCapacity = 4)
    val events = _events.asSharedFlow()

    private var session: EditSession? = null
    private var adapter: FormatAdapter? = null
    private var baseBundle: SourceBundle? = null
    private var baseVersionId: Long = versionId

    init {
        viewModelScope.launch {
            try {
                val version = container.projects.version(versionId) ?: error("Version not found")
                val a = version.formatId?.let { container.registry.byId(it) } ?: error("This project has no supported format")
                val bundle = container.projects.loadBundle(version)
                val db = withContext(Dispatchers.Default) { a.read(bundle).database }
                adapter = a
                baseBundle = bundle
                session = EditSession(db)
                _ui.value = EditorUi(
                    loading = false, formatName = a.descriptor.displayName, canWrite = a.descriptor.level.canWrite,
                    supportsLock = a.descriptor.capabilities.parentalLock, supportsHidden = a.descriptor.capabilities.hiddenFlag,
                    canEditSatellites = a.descriptor.level.canWrite && a.descriptor.capabilities.satelliteEditing,
                    canEditTransponders = a.descriptor.level.canWrite && a.descriptor.capabilities.transponderEditing,
                )
                refresh()
            } catch (e: Exception) {
                _ui.value = EditorUi(loading = false, error = e.message ?: e.toString())
            }
        }
    }

    fun service(id: String): Service? = session?.current?.serviceById?.get(id)
    fun database(): ChannelDatabase? = session?.current

    fun selectList(id: String?) { _ui.value = _ui.value.copy(selectedList = id, selection = emptySet()); refresh() }
    fun setFilter(f: Filter) { _ui.value = _ui.value.copy(filter = f, selection = emptySet()); refresh() }
    fun setQuery(q: String) { _ui.value = _ui.value.copy(query = q); refresh() }

    fun toggleSelection(key: String) {
        val s = _ui.value.selection
        _ui.value = _ui.value.copy(selection = if (key in s) s - key else s + key)
    }

    fun clearSelection() { _ui.value = _ui.value.copy(selection = emptySet()) }

    private fun selectedRows() = _ui.value.rows.filter { it.key in _ui.value.selection }
    private fun selectedServiceIds() = selectedRows().mapNotNull { it.serviceId }.toSet()
    private fun selectedIndices() = selectedRows().mapNotNull { it.entryIndex }.sorted()

    private fun apply(op: EditOperation, keepSelection: Boolean = false) {
        val s = session ?: return
        try {
            s.apply(op)
        } catch (e: IllegalArgumentException) {
            viewModelScope.launch { _events.emit(EditorEvent.Refused(e.message ?: "")) }
            return
        }
        if (!keepSelection) _ui.value = _ui.value.copy(selection = emptySet())
        refresh()
    }

    fun rename(serviceId: String, name: String) = apply(RenameService(serviceId, name))

    // ---------------------------------------------------------------- satellites / transponders

    fun selectTab(tab: EditorTab) { _ui.value = _ui.value.copy(tab = tab, selection = emptySet()); refresh() }
    fun setTransponderSatellite(id: String?) { _ui.value = _ui.value.copy(transponderSatellite = id); refresh() }
    fun satellite(id: String): Satellite? = session?.current?.satelliteById?.get(id)
    fun transponder(id: String): Transponder? = session?.current?.transponderById?.get(id)
    fun satelliteChoices(): List<Pair<String, String>> = session?.current?.satellites?.map { it.id to "${it.displayName} (${it.position.label()})" }.orEmpty()
    fun transponderChannels(id: String): Int = session?.current?.let { DeleteTransponders.channelCount(it, setOf(id)) } ?: 0

    fun saveSatellite(satellite: Satellite) = apply(UpdateSatellite(satellite))

    /** Adds a transponder when [id] is null, otherwise changes frequency / symbol rate / polarisation / satellite. */
    fun saveTransponder(id: String?, satelliteId: String, frequencyMHz: Int, symbolRateKs: Int, polarization: Polarization) {
        val db = session?.current ?: return
        if (id == null) {
            apply(AddTransponder(Transponder(AddTransponder.newId(db), satelliteId, null, null, SatelliteTuning(frequencyMHz * 1000, symbolRateKs * 1000, polarization))))
        } else {
            val t = db.transponderById[id] ?: return
            val base = t.tuning as? SatelliteTuning ?: return
            apply(UpdateTransponder(t.copy(satelliteId = satelliteId, tuning = base.copy(frequencyKHz = frequencyMHz * 1000, symbolRate = symbolRateKs * 1000, polarization = polarization))))
        }
    }

    fun deleteTransponder(id: String) = apply(DeleteTransponders(setOf(id)))
    fun removeEmptyTransponders() = apply(RemoveEmptyTransponders)

    // ---------------------------------------------------------------- name transfer wizard

    /** Reads another channel file (any supported format) and matches its channels to this one. Nothing changes yet. */
    fun startNameTransfer(uris: List<Uri>) {
        val db = session?.current ?: return
        _ui.value = _ui.value.copy(transfer = TransferState.Loading)
        viewModelScope.launch {
            val state = withContext(Dispatchers.IO) {
                try {
                    val bundle = container.importReader.read(uris)
                    val report = container.detection.analyze(bundle)
                    when (val o = report.readOutcome) {
                        is ReadOutcome.Success -> TransferState.Ready(
                            "${bundle.label} · ${report.selected?.descriptor?.displayName ?: ""}",
                            NameTransfer.match(db, o.result.database),
                        )
                        is ReadOutcome.Failure -> TransferState.Failed(o.message)
                        ReadOutcome.NotSupported, null -> TransferState.Failed(report.selected?.descriptor?.displayName ?: bundle.label)
                    }
                } catch (e: Exception) {
                    TransferState.Failed(e.message ?: e.toString())
                }
            }
            _ui.value = _ui.value.copy(transfer = state)
        }
    }

    fun applyNameTransfer() {
        val ready = _ui.value.transfer as? TransferState.Ready ?: return
        _ui.value = _ui.value.copy(transfer = null)
        if (ready.result.matches.isNotEmpty()) apply(RenameServices(ready.result.names))
    }

    fun dismissNameTransfer() { _ui.value = _ui.value.copy(transfer = null) }
    fun deleteSelected() = apply(DeleteServices(selectedServiceIds()))
    fun setHiddenSelected(hidden: Boolean) = apply(SetHidden(selectedServiceIds(), hidden))
    fun setLockedSelected(locked: Boolean) = apply(SetLocked(selectedServiceIds(), locked))
    fun addSelectedTo(listId: String) = apply(AddToList(listId, selectedRows().mapNotNull { it.serviceId }))

    fun removeSelectedFromList() {
        val list = _ui.value.selectedList ?: return
        apply(RemoveEntries(list, selectedIndices().toSet()))
    }

    fun sort(key: SortKey) {
        val list = _ui.value.selectedList ?: return
        apply(SortList(list, key))
    }

    /** Moves the selected block; selection follows the moved rows. */
    fun move(direction: Int) {
        val list = _ui.value.selectedList ?: return
        val indices = selectedIndices()
        if (indices.isEmpty() || !_ui.value.canReorder) return
        val target = when {
            direction == Int.MIN_VALUE -> 0
            direction < 0 -> (indices.first() - 1).coerceAtLeast(0)
            else -> indices.first() + 1
        }
        apply(MoveEntries(list, indices, target))
        // re-select moved entries at their new positions
        val total = _ui.value.rows.size
        val newStart = target.coerceIn(0, total - indices.size)
        val keys = _ui.value.rows.filter { it.entryIndex != null && it.entryIndex in newStart until newStart + indices.size }.map { it.key }.toSet()
        _ui.value = _ui.value.copy(selection = keys)
    }

    fun undo() { session?.undo(); _ui.value = _ui.value.copy(selection = emptySet()); refresh() }
    fun redo() { session?.redo(); _ui.value = _ui.value.copy(selection = emptySet()); refresh() }

    fun save() {
        val s = session ?: return
        val a = adapter ?: return
        val original = baseBundle ?: return
        _ui.value = _ui.value.copy(saving = true)
        viewModelScope.launch {
            val outcome = withContext(Dispatchers.Default) { ExportPipeline.export(a, s.current, original) }
            when (outcome) {
                is ExportOutcome.Verified -> {
                    val newId = container.projects.addEditedVersion(projectId, outcome.write.bundle, a.descriptor.id, baseVersionId, s.history.joinToString("; "))
                    // The verified output becomes the new baseline; edits continue from the re-read model.
                    val reread = withContext(Dispatchers.Default) { a.read(outcome.write.bundle).database }
                    baseBundle = outcome.write.bundle
                    baseVersionId = newId
                    session = EditSession(reread)
                    _events.emit(EditorEvent.Saved)
                }
                is ExportOutcome.VerificationFailed ->
                    _events.emit(EditorEvent.VerificationFailed(listOfNotNull(outcome.reason) + outcome.differences.map { "${it.area} ${it.id}: ${it.description}" }))
                is ExportOutcome.Refused ->
                    _events.emit(EditorEvent.Refused(outcome.reason + outcome.issues.take(10).joinToString("") { "\n• ${it.message}" }))
            }
            _ui.value = _ui.value.copy(saving = false)
            refresh()
        }
    }

    private var favouriteIndex: Map<String, List<Int>> = emptyMap()

    private fun refresh() {
        val s = session ?: return
        val db = s.current
        val ui = _ui.value
        val listId = ui.selectedList?.takeIf { id -> db.lists.any { it.id == id } }
        favouriteIndex = db.lists.filter { it.role == com.uce.core.model.ListRole.FAVORITES }.withIndex().flatMap { (i, l) ->
            l.entries.mapNotNull { (it as? ListEntry.ServiceRef)?.serviceId?.let { id -> id to i + 1 } }
        }.groupBy({ it.first }, { it.second })
        val rows = if (listId == null) {
            db.services.mapIndexed { i, svc -> serviceRow(db, svc, "s:${svc.id}", null, i + 1, null) }
        } else {
            val list = db.lists.first { it.id == listId }
            list.entries.mapIndexed { i, e ->
                when (e) {
                    is ListEntry.ServiceRef -> db.serviceById[e.serviceId]?.let { serviceRow(db, it, "e:$i", i, i + 1, e.customName) }
                        ?: ChannelRow("e:$i", i, null, i + 1, e.serviceId, "", "", null, null, false, false, RowType.OPAQUE)
                    is ListEntry.Marker -> ChannelRow("e:$i", i, null, i + 1, e.text, "", "", null, null, false, false, RowType.MARKER)
                    is ListEntry.Opaque -> ChannelRow("e:$i", i, null, i + 1, e.label, "", "", null, null, false, false, RowType.OPAQUE)
                }
            }
        }
        val q = ui.query.trim()
        val filtered = rows.filter { r -> matchesFilter(r, ui.filter) && (q.isEmpty() || matchesQuery(r, q, db)) }
        val channelsPerTp = db.services.groupingBy { it.transponderId }.eachCount()
        val tpPerSat = db.transponders.groupingBy { it.satelliteId }.eachCount()
        val channelsPerSat = db.services.groupingBy { db.transponderOf(it)?.satelliteId }.eachCount()
        val satellites = db.satellites.map { sat ->
            SatelliteRow(
                sat.id, sat.displayName, sat.position.label(),
                sat.setup?.let { if (it.lnbLowMHz == it.lnbHighMHz) "${it.lnbLowMHz}" else "${it.lnbLowMHz}/${it.lnbHighMHz}" },
                sat.setup?.diseqcPort, sat.setup?.motorPosition,
                tpPerSat[sat.id] ?: 0, channelsPerSat[sat.id] ?: 0,
            )
        }
        val tpSat = ui.transponderSatellite?.takeIf { it in db.satelliteById }
        val transponders = db.transponders.filter { tpSat == null || it.satelliteId == tpSat }.map { t ->
            TransponderRow(
                t.id, t.satelliteId, db.satelliteOf(t)?.displayName ?: "",
                (t.tuning as? SatelliteTuning)?.let { "${it.frequencyKHz / 1000} ${it.polarization.shortLabel} ${it.symbolRateKs}" } ?: t.tuning.summary(),
                channelsPerTp[t.id] ?: 0,
            )
        }
        _ui.value = ui.copy(
            satellites = satellites,
            transponders = transponders,
            transponderSatellite = tpSat,
            emptyTransponders = db.transponders.count { (channelsPerTp[it.id] ?: 0) == 0 },
            selectedList = listId,
            lists = db.lists.map { it.id to it.name },
            rows = filtered,
            selection = ui.selection.filter { k -> filtered.any { it.key == k } }.toSet(),
            canUndo = s.canUndo,
            canRedo = s.canRedo,
            dirty = s.isDirty,
        )
    }

    private fun serviceRow(db: ChannelDatabase, svc: Service, key: String, index: Int?, number: Int, customName: String?): ChannelRow {
        val t = db.transponderOf(svc)
        return ChannelRow(
            key = key,
            entryIndex = index,
            serviceId = svc.id,
            number = number,
            name = customName ?: svc.name,
            satellite = t?.let { db.satelliteOf(it) }?.displayName ?: t?.tuning?.system?.label ?: "",
            tuning = t?.tuning?.let { tp -> if (tp is SatelliteTuning) "${tp.frequencyKHz / 1000} ${tp.polarization.shortLabel} ${tp.symbolRateKs}" else tp.summary() } ?: "",
            kind = svc.kind,
            quality = svc.quality,
            scrambled = svc.isScrambled,
            hidden = svc.hidden,
            type = RowType.SERVICE,
            locked = svc.locked,
            favourites = favouriteIndex[svc.id].orEmpty().distinct(),
        )
    }

    private fun matchesFilter(r: ChannelRow, f: Filter): Boolean = when (f) {
        Filter.ALL -> true
        Filter.TV -> r.kind == ServiceKind.TV
        Filter.RADIO -> r.kind == ServiceKind.RADIO
        Filter.FTA -> r.type == RowType.SERVICE && !r.scrambled
        Filter.SCRAMBLED -> r.scrambled
        Filter.HD -> r.quality == VideoQuality.HD || r.quality == VideoQuality.UHD
        Filter.HIDDEN -> r.hidden
        Filter.LOCKED -> r.locked
    }

    private fun matchesQuery(r: ChannelRow, q: String, db: ChannelDatabase): Boolean {
        if (r.name.contains(q, ignoreCase = true) || r.tuning.contains(q) || r.satellite.contains(q, ignoreCase = true)) return true
        val svc = r.serviceId?.let { db.serviceById[it] } ?: return false
        return svc.serviceId.toString() == q || "%x".format(svc.serviceId).equals(q.removePrefix("0x"), ignoreCase = true) ||
            (svc.provider?.contains(q, ignoreCase = true) == true)
    }
}
