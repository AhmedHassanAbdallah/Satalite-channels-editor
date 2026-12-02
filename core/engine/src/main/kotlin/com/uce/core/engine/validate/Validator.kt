package com.uce.core.engine.validate

import com.uce.core.engine.format.FormatCapabilities
import com.uce.core.model.CableTuning
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.IpTuning
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.core.model.OpaqueTuning
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.ServiceKind
import com.uce.core.model.TerrestrialTuning

enum class Severity { ERROR, WARNING, INFO }

data class ValidationIssue(val severity: Severity, val code: String, val message: String, val entityId: String? = null)

/**
 * Validation Engine: structural integrity of the universal model plus device limits.
 * Errors block export; warnings are shown to the user before export.
 */
object Validator {

    fun validate(db: ChannelDatabase, capabilities: FormatCapabilities? = null): List<ValidationIssue> {
        val issues = ArrayList<ValidationIssue>()
        fun err(code: String, msg: String, id: String? = null) { issues += ValidationIssue(Severity.ERROR, code, msg, id) }
        fun warn(code: String, msg: String, id: String? = null) { issues += ValidationIssue(Severity.WARNING, code, msg, id) }

        listOf(
            "satellite" to db.satellites.map { it.id },
            "transponder" to db.transponders.map { it.id },
            "service" to db.services.map { it.id },
            "list" to db.lists.map { it.id },
        ).forEach { (kind, ids) ->
            ids.groupBy { it }.filterValues { it.size > 1 }.keys.forEach { err("DUPLICATE_ID", "Duplicate $kind id $it", it) }
        }

        for (t in db.transponders) {
            if (t.satelliteId != null && t.satelliteId !in db.satelliteById) err("MISSING_SATELLITE", "Transponder ${t.id} references missing satellite ${t.satelliteId}", t.id)
            t.transportStreamId?.let { if (it !in 0..0xFFFF) err("BAD_TSID", "TSID out of range on ${t.id}", t.id) }
            t.originalNetworkId?.let { if (it !in 0..0xFFFF) err("BAD_ONID", "ONID out of range on ${t.id}", t.id) }
            when (val p = t.tuning) {
                is SatelliteTuning -> {
                    if (p.frequencyKHz !in 2_000_000..22_000_000) err("BAD_FREQUENCY", "Satellite frequency ${p.frequencyKHz} kHz is outside 2–22 GHz", t.id)
                    if (p.symbolRate !in 100_000..100_000_000) err("BAD_SYMBOL_RATE", "Symbol rate ${p.symbolRate} is outside 100 kS/s–100 MS/s", t.id)
                    p.streamId?.let { if (it !in -1..255) err("BAD_STREAM_ID", "Input stream id $it out of range", t.id) }
                    p.plsCode?.let { if (it !in 0..262_143) err("BAD_PLS", "PLS code $it out of range", t.id) }
                    if (t.satelliteId == null) err("MISSING_SATELLITE", "Satellite transponder ${t.id} has no satellite", t.id)
                }
                is TerrestrialTuning -> if (p.frequencyHz !in 40_000_000L..1_000_000_000L) err("BAD_FREQUENCY", "Terrestrial frequency out of range", t.id)
                is CableTuning -> if (p.frequencyKHz !in 40_000..1_100_000) err("BAD_FREQUENCY", "Cable frequency out of range", t.id)
                is IpTuning -> if (p.url.isBlank()) err("BAD_URL", "Empty stream URL", t.id)
                is OpaqueTuning -> {}
            }
            if (capabilities != null && t.tuning.system.family !in capabilities.deliveryFamilies) {
                err("UNSUPPORTED_DELIVERY", "Target format cannot store ${t.tuning.system.label} transponders", t.id)
            }
        }

        val serviceKeys = HashMap<String, String>()
        for (s in db.services) {
            if (s.transponderId !in db.transponderById) err("MISSING_TRANSPONDER", "Service '${s.name}' references missing transponder ${s.transponderId}", s.id)
            if (s.serviceId !in 0..0xFFFF) err("BAD_SID", "Service id ${s.serviceId} out of range on '${s.name}'", s.id)
            val pids = listOfNotNull(s.pids.video, s.pids.pcr, s.pids.pmt, s.pids.subtitle, s.pids.teletext) + s.pids.audio.map { it.pid }
            pids.filter { it !in 0..0x1FFF }.forEach { err("BAD_PID", "PID $it out of range on '${s.name}'", s.id) }
            val key = "${s.transponderId}/${s.serviceId}"
            serviceKeys[key]?.let { other -> warn("DUPLICATE_SERVICE", "Services ${s.id} and $other share the same transponder and service id", s.id) }
            serviceKeys[key] = s.id
            if (s.name.isBlank()) warn("EMPTY_NAME", "Service ${s.id} has an empty name", s.id)
            capabilities?.maxNameBytes?.let { max ->
                if (s.name.toByteArray(Charsets.UTF_8).size > max) warn("NAME_TOO_LONG", "'${s.name}' exceeds $max bytes and may be truncated by the device", s.id)
            }
            if (capabilities != null) {
                if (s.locked && !capabilities.parentalLock) warn("LOCK_UNSUPPORTED", "Target format cannot store the lock flag of '${s.name}'", s.id)
                if (s.hidden && !capabilities.hiddenFlag) warn("HIDDEN_UNSUPPORTED", "Target format cannot store the hidden flag of '${s.name}'", s.id)
                if (s.kind == ServiceKind.RADIO && !capabilities.radio) warn("RADIO_UNSUPPORTED", "Target format has no radio list; '${s.name}' may be dropped", s.id)
            }
        }
        capabilities?.maxServices?.let { if (db.services.size > it) err("TOO_MANY_SERVICES", "Device limit is $it services; database has ${db.services.size}") }

        for (list in db.lists) {
            list.entries.forEachIndexed { index, e ->
                if (e is ListEntry.ServiceRef && e.serviceId !in db.serviceById) {
                    err("DANGLING_REFERENCE", "List '${list.name}' entry #${index + 1} references a missing service", list.id)
                }
                if (e is ListEntry.Marker && capabilities != null && !capabilities.markers) {
                    warn("MARKER_UNSUPPORTED", "Target format has no separators; marker '${e.text}' will be dropped", list.id)
                }
            }
        }
        if (capabilities != null) {
            val favs = db.lists.count { it.role != ListRole.MAIN }
            if (favs > 0 && !capabilities.favoriteLists) warn("FAVORITES_UNSUPPORTED", "Target format has no favourite lists")
            capabilities.maxFavoriteLists?.let { if (favs > it) warn("TOO_MANY_LISTS", "Target supports $it lists; ${favs - it} will not be exported") }
        }
        return issues
    }
}
