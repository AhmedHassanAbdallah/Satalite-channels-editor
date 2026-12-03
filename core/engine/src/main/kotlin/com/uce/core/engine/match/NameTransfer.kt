package com.uce.core.engine.match

import com.uce.core.model.ChannelDatabase
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import kotlin.math.abs

/**
 * Finds, for the channels of one file, the same channels in another file (e.g. a list edited on another receiver)
 * so that their names can be copied. Two channels match when their transponders agree within the tolerances below
 * (same satellite position, polarisation, frequency and symbol rate) and they carry the same service id and/or the
 * same video and audio PIDs. A channel with two equally good candidates of different names is reported as
 * ambiguous and never renamed.
 */
object NameTransfer {
    data class Tolerances(val frequencyKHz: Int = 9_000, val symbolRate: Int = 4_000, val positionTenths: Int = 5)

    enum class Quality { SID_AND_PIDS, SID, PIDS }

    data class Match(val serviceId: String, val currentName: String, val newName: String, val quality: Quality)

    data class Result(val matches: List<Match>, val unchanged: Int, val ambiguous: Int, val unmatched: Int) {
        val names: Map<String, String> get() = matches.associate { it.serviceId to it.newName }
    }

    fun match(target: ChannelDatabase, source: ChannelDatabase, tolerances: Tolerances = Tolerances()): Result {
        class Src(val service: Service, val tuning: SatelliteTuning, val position: Int?)
        val sources = source.services.mapNotNull { s ->
            val t = source.transponderOf(s) ?: return@mapNotNull null
            val tuning = t.tuning as? SatelliteTuning ?: return@mapNotNull null
            Src(s, tuning, source.satelliteOf(t)?.position?.tenthsEast)
        }
        // Bucket by frequency in MHz so each channel only looks at nearby transponders.
        val byMHz = sources.groupBy { it.tuning.frequencyKHz / 1000 }
        val spanMHz = tolerances.frequencyKHz / 1000 + 1

        val matches = ArrayList<Match>()
        var unchanged = 0
        var ambiguous = 0
        var unmatched = 0
        for (s in target.services) {
            val t = target.transponderOf(s)
            val tuning = t?.tuning as? SatelliteTuning
            if (tuning == null) { unmatched++; continue }
            val position = target.satelliteOf(t)?.position?.tenthsEast
            val mhz = tuning.frequencyKHz / 1000
            val candidates = (mhz - spanMHz..mhz + spanMHz).flatMap { byMHz[it].orEmpty() }.filter { c ->
                abs(c.tuning.frequencyKHz - tuning.frequencyKHz) <= tolerances.frequencyKHz &&
                    abs(c.tuning.symbolRate - tuning.symbolRate) <= tolerances.symbolRate &&
                    samePolarization(c.tuning.polarization, tuning.polarization) &&
                    (position == null || c.position == null || angularDistance(position, c.position) <= tolerances.positionTenths) &&
                    c.service.kind == s.kind
            }
            val ranked = candidates.mapNotNull { c -> quality(s, c.service)?.let { q -> q to c.service } }
            val best = ranked.minOfOrNull { it.first.ordinal }
            if (best == null) { unmatched++; continue }
            val names = ranked.filter { it.first.ordinal == best }.map { it.second.name.trim() }.filter { it.isNotEmpty() }.distinct()
            when {
                names.size != 1 -> ambiguous++
                names[0] == s.name -> unchanged++
                else -> matches += Match(s.id, s.name, names[0], Quality.entries[best])
            }
        }
        return Result(matches, unchanged, ambiguous, unmatched)
    }

    private fun quality(a: Service, b: Service): Quality? {
        val sid = a.serviceId == b.serviceId && a.serviceId != 0
        val pids = samePids(a, b)
        return when {
            sid && pids -> Quality.SID_AND_PIDS
            sid -> Quality.SID
            pids -> Quality.PIDS
            else -> null
        }
    }

    /** Same video PID (when there is video) and same first audio PID; a channel without any PID never matches on PIDs. */
    private fun samePids(a: Service, b: Service): Boolean {
        val av = a.pids.video
        val aa = a.pids.audio.firstOrNull()?.pid
        if (av == null && aa == null) return false
        return av == b.pids.video && aa == b.pids.audio.firstOrNull()?.pid
    }

    private fun samePolarization(a: Polarization, b: Polarization) = a == b

    private fun angularDistance(a: Int, b: Int): Int {
        val d = abs(a - b) % 3600
        return minOf(d, 3600 - d)
    }
}
