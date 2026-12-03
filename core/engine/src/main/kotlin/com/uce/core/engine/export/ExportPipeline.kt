package com.uce.core.engine.export

import com.uce.core.engine.compare.DatabaseComparator
import com.uce.core.engine.compare.IdRemap
import com.uce.core.engine.compare.Difference
import com.uce.core.engine.format.FormatAdapter
import com.uce.core.engine.format.WriteResult
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.validate.Severity
import com.uce.core.engine.validate.ValidationIssue
import com.uce.core.engine.validate.Validator
import com.uce.core.model.ChannelDatabase

sealed interface ExportOutcome {
    /** Output written and re-read with the same adapter; no semantic differences were found. */
    data class Verified(val write: WriteResult, val warnings: List<ValidationIssue>) : ExportOutcome

    /** Output was written but re-reading it did not reproduce the project. It must not be offered as compatible. */
    data class VerificationFailed(val write: WriteResult, val differences: List<Difference>, val reason: String?) : ExportOutcome

    /** Export was refused before writing. */
    data class Refused(val reason: String, val issues: List<ValidationIssue> = emptyList()) : ExportOutcome
}

/**
 * Export = Validate → Write (using the original as template) → Re-read → Compare.
 * The original bundle is never modified; the result is a new bundle.
 */
object ExportPipeline {
    fun export(adapter: FormatAdapter, edited: ChannelDatabase, original: SourceBundle): ExportOutcome {
        val d = adapter.descriptor
        if (!d.level.canWrite) return ExportOutcome.Refused("${d.displayName} is supported at level ${d.level.number} (${d.level}); writing is not available.")
        val database = try {
            adapter.normalize(edited)
        } catch (e: Exception) {
            return ExportOutcome.Refused("Writer failed: ${e.message}")
        }
        // Problems the device file already had (e.g. a junk transponder) must not make it impossible to export
        // the user's own changes: errors also found in the original are reported as warnings.
        val inOriginal = runCatching { Validator.validate(adapter.read(original).database, d.capabilities) }.getOrDefault(emptyList())
            .filter { it.severity == Severity.ERROR }.mapTo(HashSet()) { it.code to it.message }
        val issues = Validator.validate(database, d.capabilities).map {
            if (it.severity == Severity.ERROR && (it.code to it.message) in inOriginal) it.copy(severity = Severity.WARNING, message = "${it.message} (already in the original file)") else it
        }
        val errors = issues.filter { it.severity == Severity.ERROR }
        if (errors.isNotEmpty()) return ExportOutcome.Refused("Validation failed (${errors.size} error(s))", issues)

        val written = try {
            adapter.write(database, original)
        } catch (e: Exception) {
            return ExportOutcome.Refused("Writer failed: ${e.message}")
        }
        val reread = try {
            adapter.read(written.bundle).database
        } catch (e: Exception) {
            return ExportOutcome.VerificationFailed(written, emptyList(), "Re-reading the exported file failed: ${e.message}")
        }
        val diff = DatabaseComparator.compare(IdRemap.apply(database, written.idRemap), reread)
        return if (diff.isEmpty) ExportOutcome.Verified(written, issues)
        else ExportOutcome.VerificationFailed(written, diff.differences, null)
    }
}
