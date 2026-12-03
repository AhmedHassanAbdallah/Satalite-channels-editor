package com.uce.core.engine.compare

import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ListEntry

data class Difference(val area: String, val id: String, val description: String)

data class DatabaseDiff(val differences: List<Difference>) {
    val isEmpty: Boolean get() = differences.isEmpty()
}

/**
 * Semantic comparison of two databases produced by the same adapter (ids are comparable).
 * Used for post-export verification (Export → Re-import → Compare) and for project version diffs.
 * Adapter-private `extras` are excluded: they are checked by byte-level round-trip tests instead.
 */
object DatabaseComparator {

    fun compare(expected: ChannelDatabase, actual: ChannelDatabase, maxDifferences: Int = 500): DatabaseDiff {
        val out = ArrayList<Difference>()
        fun add(area: String, id: String, d: String) { if (out.size < maxDifferences) out += Difference(area, id, d) }

        diffById("satellite", expected.satellites.associateBy { it.id }, actual.satellites.associateBy { it.id }, ::add) { a, b ->
            listOfNotNull(
                if (a.position != b.position) "position ${a.position} → ${b.position}" else null,
                if (a.name != b.name) "name '${a.name}' → '${b.name}'" else null,
                if (a.setup != b.setup) "antenna setup ${a.setup} → ${b.setup}" else null,
            )
        }
        diffById("transponder", expected.transponderById, actual.transponderById, ::add) { a, b ->
            listOfNotNull(
                if (a.tuning != b.tuning) "tuning ${a.tuning.summary()} → ${b.tuning.summary()}" else null,
                if (a.satelliteId != b.satelliteId) "satellite ${a.satelliteId} → ${b.satelliteId}" else null,
                if (a.transportStreamId != b.transportStreamId) "TSID ${a.transportStreamId} → ${b.transportStreamId}" else null,
                if (a.originalNetworkId != b.originalNetworkId) "ONID ${a.originalNetworkId} → ${b.originalNetworkId}" else null,
            )
        }
        diffById("service", expected.serviceById, actual.serviceById, ::add) { a, b ->
            listOfNotNull(
                if (a.name != b.name) "name '${a.name}' → '${b.name}'" else null,
                if (a.serviceId != b.serviceId) "SID ${a.serviceId} → ${b.serviceId}" else null,
                if (a.serviceType != b.serviceType) "type ${a.serviceType} → ${b.serviceType}" else null,
                if (a.transponderId != b.transponderId) "transponder ${a.transponderId} → ${b.transponderId}" else null,
                if (a.provider != b.provider) "provider '${a.provider}' → '${b.provider}'" else null,
                if (a.pids != b.pids) "PIDs changed" else null,
                if (a.caSystemIds != b.caSystemIds) "CAIDs changed" else null,
                if (a.hidden != b.hidden) "hidden ${a.hidden} → ${b.hidden}" else null,
                if (a.locked != b.locked) "locked ${a.locked} → ${b.locked}" else null,
                if (a.isScrambled != b.isScrambled) "scrambled ${a.isScrambled} → ${b.isScrambled}" else null,
            )
        }
        diffById("list", expected.lists.associateBy { it.id }, actual.lists.associateBy { it.id }, ::add) { a, b ->
            val d = ArrayList<String>()
            if (a.name != b.name) d += "name '${a.name}' → '${b.name}'"
            if (a.role != b.role) d += "role ${a.role} → ${b.role}"
            if (a.content != b.content) d += "content ${a.content} → ${b.content}"
            val ea = a.entries.map(::entryKey)
            val eb = b.entries.map(::entryKey)
            if (ea != eb) {
                val first = ea.indices.firstOrNull { it >= eb.size || ea[it] != eb[it] } ?: eb.size
                d += "entries differ (${ea.size} vs ${eb.size}, first difference at #${first + 1})"
            }
            d
        }
        return DatabaseDiff(out)
    }

    fun entryKey(e: ListEntry): String = when (e) {
        is ListEntry.ServiceRef -> "S:${e.serviceId}:${e.customName ?: ""}"
        is ListEntry.Marker -> "M:${e.text}"
        is ListEntry.Opaque -> "O:${e.rawLines.joinToString("\n")}"
    }

    private fun <T> diffById(
        area: String,
        a: Map<String, T>,
        b: Map<String, T>,
        add: (String, String, String) -> Unit,
        fields: (T, T) -> List<String>,
    ) {
        for ((id, x) in a) {
            val y = b[id]
            if (y == null) add(area, id, "missing after re-read") else fields(x, y).forEach { add(area, id, it) }
        }
        for (id in b.keys - a.keys) add(area, id, "unexpected new entry")
    }
}
