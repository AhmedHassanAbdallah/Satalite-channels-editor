package com.uce.core.engine.detect

import com.uce.core.engine.format.DetectionResult
import com.uce.core.engine.format.FormatAdapter
import com.uce.core.engine.format.FormatDescriptor
import com.uce.core.engine.format.FormatRegistry
import com.uce.core.engine.format.ReadResult
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.probe.FileProbe
import com.uce.core.engine.probe.ProbeReport
import com.uce.core.engine.probe.SignatureCategory
import com.uce.core.model.DatabaseStats

data class Candidate(val descriptor: FormatDescriptor, val detection: DetectionResult)

sealed interface ReadOutcome {
    data class Success(val result: ReadResult, val stats: DatabaseStats) : ReadOutcome
    data class Failure(val message: String) : ReadOutcome
    /** The format was identified but its adapter is detection-only (level 1). */
    data object NotSupported : ReadOutcome
}

data class AnalysisReport(
    val label: String,
    val probes: List<ProbeReport>,
    val candidates: List<Candidate>,
    val selected: Candidate?,
    val readOutcome: ReadOutcome?,
    /** Plain-language observations for unknown files (container type, compression, executables…). */
    val observations: List<String>,
) {
    val isUnknown: Boolean get() = selected == null
}

/**
 * Universal Receiver File Engine entry point: probe → ask every adapter → pick the most
 * confident one above the threshold → (optionally) read it. The original bytes are never modified.
 */
class DetectionEngine(private val registry: FormatRegistry, private val threshold: Int = 70) {

    fun analyze(bundle: SourceBundle, read: Boolean = true): AnalysisReport {
        val probes = bundle.files.associate { it.path to FileProbe.analyze(it) }
        val candidates = registry.adapters.mapNotNull { adapter ->
            runCatching { adapter.detect(bundle, probes) }.getOrNull()?.let { Candidate(adapter.descriptor, it) }
        }.sortedByDescending { it.detection.confidence }
        val selected = candidates.firstOrNull { it.detection.confidence >= threshold }
        val outcome = selected?.let { if (read) readWith(registry.byId(it.descriptor.id)!!, bundle) else null }
        return AnalysisReport(
            label = bundle.label,
            probes = probes.values.toList(),
            candidates = candidates,
            selected = selected,
            readOutcome = outcome,
            observations = observations(probes.values, selected),
        )
    }

    private fun readWith(adapter: FormatAdapter, bundle: SourceBundle): ReadOutcome {
        if (!adapter.descriptor.level.canRead) return ReadOutcome.NotSupported
        return try {
            val result = adapter.read(bundle)
            ReadOutcome.Success(result, result.database.stats())
        } catch (e: Exception) {
            ReadOutcome.Failure(e.message ?: e::class.simpleName ?: "error")
        }
    }

    private fun observations(probes: Collection<ProbeReport>, selected: Candidate?): List<String> {
        val out = ArrayList<String>()
        for (p in probes) {
            p.signatures.forEach { sig ->
                when (sig.category) {
                    SignatureCategory.EXECUTABLE -> out += "${p.name}: contains an executable signature (${sig.label}). It will never be run."
                    SignatureCategory.DATABASE -> if (selected == null) out += "${p.name}: is a ${sig.label}. Many TVs and Android receivers store channels in SQLite, but the schema must be identified before it can be read."
                    SignatureCategory.ARCHIVE -> out += "${p.name}: is an archive (${sig.label})."
                    SignatureCategory.IMAGE -> out += "${p.name}: is an image (${sig.label}), not a channel list."
                    else -> {}
                }
            }
            if (p.isLikelyCompressedOrEncrypted && p.signatures.isEmpty()) {
                out += "${p.name}: very high entropy (${fmt("%.2f", p.entropy)} bits/byte) — likely compressed or encrypted."
            }
            if (p.ffRatio > 0.3) out += "${p.name}: ${fmt("%.0f", p.ffRatio * 100)}% of bytes are 0xFF — typical of a raw flash dump/partition image."
            p.strides.firstOrNull()?.let { out += "${p.name}: repeating structure every ${it.stride} bytes (×${fmt("%.1f", it.lift)} above chance) — candidate record size." }
            p.structureHints.forEach { out += "${p.name}: $it" }
        }
        return out
    }

    /** File names are untrusted text: they must never become part of a format pattern (a name with '%' would crash). */
    private fun fmt(pattern: String, value: Double) = String.format(java.util.Locale.ROOT, pattern, value)
}
