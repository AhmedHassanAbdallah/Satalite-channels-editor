package com.uce.tools.formatlab

import com.uce.core.engine.util.Hashing

/** Human-readable research report (Markdown) generated from a [Catalog]. */
object ReportWriter {
    fun markdown(c: Catalog, samples: List<Sample>): String = buildString {
        val bytes = samples.associate { it.path to it.bytes }
        appendLine("# Sample archive report")
        appendLine()
        appendLine("Generated ${c.generatedAt} by ${c.tool}. **Automatic analysis: evidence only, not conclusions.**")
        appendLine("A family is \"understood\" only after a parser has been written and tested against these samples.")
        appendLine()
        appendLine("- Files: ${c.totalFiles} (${c.totalBytes} bytes)")
        appendLine("- Folders: ${c.folders.size}")
        appendLine("- Exact duplicate groups: ${c.duplicateGroups.size}")
        appendLine("- Recognised by an existing adapter: ${c.files.count { it.detectedFormat != null }}")
        appendLine()

        appendLine("## Extensions")
        appendLine()
        appendLine("| Extension | Files |")
        appendLine("|---|---:|")
        c.extensionCounts.forEach { (e, n) -> appendLine("| $e | $n |") }
        appendLine()

        appendLine("## Folders")
        appendLine()
        appendLine("| Folder | Files | Bytes |")
        appendLine("|---|---:|---:|")
        c.folders.forEach { appendLine("| ${md(it.path)} | ${it.files} | ${it.totalBytes} |") }
        appendLine()

        appendLine("## Inventory")
        appendLine()
        appendLine("| Path | Size | SHA-256 | Entropy | 00 % | FF % | Text % | Signatures | Record stride | Detected |")
        appendLine("|---|---:|---|---:|---:|---:|---:|---|---|---|")
        c.files.forEach { f ->
            appendLine("| ${md(f.path)} | ${f.size} | `${f.sha256.take(12)}` | ${f.entropy} | ${f.zeroPct} | ${f.ffPct} | ${f.printablePct} | " +
                "${f.signatures.joinToString(", ").ifEmpty { "—" }} | ${f.strides.firstOrNull()?.let { "${it.stride} (×${it.lift})" } ?: "—"} | " +
                "${f.detectedFormat?.let { "$it (${f.detectedConfidence}%)" } ?: "unknown"} |")
        }
        appendLine()

        appendLine("## Exact duplicates")
        appendLine()
        if (c.duplicateGroups.isEmpty()) appendLine("None.")
        c.duplicateGroups.forEach { g -> appendLine("- " + g.joinToString(" = ") { md(it) }) }
        appendLine()

        appendLine("## Same size, different content")
        appendLine()
        appendLine("Files of identical size are the best candidates for variant analysis (Arabic/English, Nilesat/motor, versions).")
        appendLine("Few, small differing regions usually mean the same structure with different data.")
        appendLine()
        c.sameSizeGroups.forEach { g ->
            appendLine("### ${g.size} bytes — ${g.paths.size} files")
            g.paths.forEach { appendLine("- ${md(it)}") }
            if (g.pairDiffs.isNotEmpty()) {
                appendLine()
                appendLine("| A | B | Differing bytes | Regions | First regions |")
                appendLine("|---|---|---:|---:|---|")
                g.pairDiffs.forEach { d -> appendLine("| ${md(d.a)} | ${md(d.b)} | ${d.differingBytes} | ${d.regionCount} | ${d.firstRegions.joinToString(" ")} |") }
            }
            appendLine()
        }

        appendLine("## Header clusters")
        appendLine()
        c.headerClusters.forEach { cl -> appendLine("- **${cl.label}** (${cl.paths.size}): " + cl.paths.joinToString(", ") { md(it) }) }
        appendLine()

        appendLine("## Similarity clusters")
        appendLine()
        appendLine("Byte histogram + header + size + record stride. Similar files are *candidates* for one family.")
        appendLine()
        c.similarityClusters.forEachIndexed { i, cl -> appendLine("${i + 1}. " + cl.paths.joinToString(", ") { md(it) }) }
        appendLine()

        appendLine("## Per-file details")
        appendLine()
        c.files.forEach { f ->
            appendLine("### ${md(f.path)}")
            appendLine()
            appendLine("- size ${f.size}, sha256 `${f.sha256}`, crc32 `${f.crc32}`")
            appendLine("- entropy ${f.entropy}; 00 ${f.zeroPct}%, FF ${f.ffPct}%, printable ${f.printablePct}%, trailing fill ${f.trailingFill}")
            appendLine("- text: ${f.isText}, valid UTF-8: ${f.validUtf8}, Arabic UTF-8 chars: ${f.arabicUtf8Chars}, windows-1256 Arabic runs: ${f.cp1256ArabicRuns}")
            if (f.strides.isNotEmpty()) appendLine("- record stride candidates: " + f.strides.joinToString { "${it.stride} (rate ${it.matchRate}, ×${it.lift})" })
            f.structureHints.forEach { appendLine("- hint: $it") }
            if (f.candidates.isNotEmpty()) appendLine("- adapter candidates: ${f.candidates.joinToString()}")
            appendLine()
            appendLine("```")
            append(Hashing.hexDump(bytes.getValue(f.path), 0, 64))
            appendLine("```")
            if (f.topStrings.isNotEmpty()) {
                appendLine()
                appendLine("Strings: " + f.topStrings.take(15).joinToString(" · ") { "`${it.replace("`", "'").take(40)}`" })
            }
            appendLine()
        }
    }

    private fun md(s: String) = s.replace("|", "\\|")
}
