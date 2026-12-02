package com.uce.core.engine.detect

import java.util.Locale

/**
 * Plain-text technical report of an analysis, used for "share with developer" and the unknown
 * sample library. Contains file metadata and binary statistics only — never the file content
 * beyond the first 128 bytes of header.
 */
object ReportFormatter {
    fun render(report: AnalysisReport, userNotes: String = ""): String = buildString {
        appendLine("Universal Channel Editor — file analysis report")
        appendLine("Input: ${report.label}")
        appendLine()
        appendLine("== Identification ==")
        val sel = report.selected
        if (sel == null) appendLine("Format: UNKNOWN (no adapter reached the confidence threshold)")
        else {
            appendLine("Format: ${sel.descriptor.displayName} [${sel.descriptor.id}]")
            appendLine("Confidence: ${sel.detection.confidence}%  Version: ${sel.detection.version ?: "-"}")
            appendLine("Support level: ${sel.descriptor.level.number} (${sel.descriptor.level})")
        }
        report.candidates.forEach { c ->
            appendLine("- candidate ${c.descriptor.id}: ${c.detection.confidence}%")
            c.detection.evidence.forEach { e -> appendLine("    [${if (e.matched) "x" else " "}] ${e.description} (weight ${e.weight})") }
        }
        when (val r = report.readOutcome) {
            is ReadOutcome.Success -> {
                val s = r.stats
                appendLine()
                appendLine("== Content ==")
                appendLine("Satellites ${s.satellites}, transponders ${s.transponders}, services ${s.services} (TV ${s.tv}, radio ${s.radio}, other ${s.dataOrOther})")
                appendLine("Scrambled ${s.scrambled}, free ${s.freeToAir}, HD ${s.hd}, UHD ${s.uhd}, hidden ${s.hidden}, lists ${s.lists}")
                r.result.warnings.forEach { appendLine("warning: $it") }
            }
            is ReadOutcome.Failure -> appendLine("Read failed: ${r.message}")
            ReadOutcome.NotSupported -> appendLine("Reading is not supported for this format yet")
            null -> {}
        }
        appendLine()
        appendLine("== Files ==")
        report.probes.forEach { p ->
            appendLine("${p.path}  size=${p.size}  sha256=${p.sha256}")
            appendLine("  entropy=%.3f  00=%.1f%%  FF=%.1f%%  printable=%.1f%%  trailingFill=%d".format(Locale.ROOT, p.entropy, p.zeroRatio * 100, p.ffRatio * 100, p.printableRatio * 100, p.trailingFillBytes))
            if (p.signatures.isNotEmpty()) appendLine("  signatures: ${p.signatures.joinToString { it.label }}")
            if (p.strides.isNotEmpty()) appendLine("  record strides: ${p.strides.joinToString { "${it.stride} (x%.1f)".format(Locale.ROOT, it.lift) }}")
            p.structureHints.forEach { appendLine("  hint: $it") }
            appendLine("  text=${p.text.isLikelyText} utf8=${p.text.validUtf8} arabicUtf8=${p.text.arabicUtf8Chars} cp1256Runs=${p.text.cp1256ArabicRuns}")
            appendLine("  header:")
            p.headerHexDump.lines().filter { it.isNotBlank() }.forEach { appendLine("    $it") }
        }
        if (report.observations.isNotEmpty()) {
            appendLine()
            appendLine("== Observations ==")
            report.observations.forEach { appendLine("- $it") }
        }
        if (userNotes.isNotBlank()) {
            appendLine()
            appendLine("== Device information from user ==")
            appendLine(userNotes)
        }
    }
}
