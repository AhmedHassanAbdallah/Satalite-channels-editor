package com.uce.tools.formatlab

import com.uce.core.engine.probe.ByteDiff
import com.uce.core.engine.probe.FileProbe
import com.uce.core.engine.util.Hashing
import java.io.File
import kotlin.system.exitProcess

/**
 * format-lab — research CLI for receiver channel files.
 *
 *   format-lab index <dir|zip|rar>... --out <dir>   catalogue samples: catalog.json + REPORT.md
 *   format-lab probe <file>                          binary analysis of one file
 *   format-lab diff <fileA> <fileB>                  byte-level comparison of two samples
 *
 * Samples are only read. Nothing is executed, and output never goes next to the inputs.
 */
fun main(args: Array<String>) {
    if (args.isEmpty()) usage()
    try {
        when (args[0]) {
            "index" -> index(args.drop(1))
            "probe" -> probe(args.drop(1))
            "diff" -> diff(args.drop(1))
            else -> usage()
        }
    } catch (e: CliException) {
        System.err.println("error: ${e.message}")
        exitProcess(2)
    }
}

class CliException(message: String) : RuntimeException(message)

private fun usage(): Nothing {
    System.err.println(
        """
        format-lab — receiver channel-file research tool

          index <dir|zip|rar>... --out <dir>   catalogue all samples (catalog.json, REPORT.md)
          probe <file>                         analyse one file
          diff <fileA> <fileB>                 compare two files byte by byte
        """.trimIndent(),
    )
    exitProcess(1)
}

private fun index(args: List<String>) {
    val outIdx = args.indexOf("--out")
    if (outIdx < 0 || outIdx == args.size - 1) throw CliException("--out <dir> is required")
    val out = File(args[outIdx + 1])
    val inputs = args.filterIndexed { i, _ -> i != outIdx && i != outIdx + 1 }.map(::File)
    if (inputs.isEmpty()) throw CliException("no inputs")
    val samples = inputs.flatMap { SampleLoader.load(it) }
    if (samples.isEmpty()) throw CliException("no files found in inputs")
    out.mkdirs()
    val catalog = Indexer.build(samples)
    File(out, "catalog.json").writeText(CatalogJson.encode(catalog))
    File(out, "REPORT.md").writeText(ReportWriter.markdown(catalog, samples))
    println("Indexed ${catalog.files.size} files (${catalog.folders.size} folders) -> ${out.absolutePath}")
}

private fun probe(args: List<String>) {
    val f = File(args.singleOrNull() ?: throw CliException("probe takes exactly one file"))
    if (!f.isFile) throw CliException("not a file: $f")
    val p = FileProbe.analyze(f.name, f.readBytes())
    println("file      ${p.name}")
    println("size      ${p.size}")
    println("sha256    ${p.sha256}")
    println("crc32     %08x".format(p.crc32))
    println("entropy   %.3f bits/byte (blocks: min %.2f max %.2f)".format(p.entropy, p.blockEntropy.min, p.blockEntropy.max))
    println("bytes     00: %.1f%%  FF: %.1f%%  printable: %.1f%%  trailing fill: %d".format(p.zeroRatio * 100, p.ffRatio * 100, p.printableRatio * 100, p.trailingFillBytes))
    println("text      ${p.text}")
    println("signatures ${p.signatures.joinToString { it.label }}")
    println("strides   ${p.strides.joinToString { "${it.stride} (×%.1f)".format(it.lift) }}")
    p.structureHints.forEach { println("hint      $it") }
    println()
    print(p.headerHexDump)
    println()
    p.strings.take(60).forEach { println("%08x  %-7s %s".format(it.offset, it.encoding, it.text)) }
}

private fun diff(args: List<String>) {
    if (args.size != 2) throw CliException("diff takes two files")
    val (a, b) = args.map { File(it).readBytes() }
    val d = ByteDiff.compare(a, b)
    println("sizes ${d.sizeA} / ${d.sizeB}; common prefix ${d.commonPrefix}; common suffix ${d.commonSuffix}")
    if (d.differingBytes == null) { println("Sizes differ: positional diff not computed."); return }
    println("${d.differingBytes} differing bytes in ${d.regions.size} region(s)")
    for (r in d.regions.take(200)) {
        println("--- region 0x%08x (+%d)".format(r.offset, r.length))
        val from = maxOf(0, r.offset - 8)
        val len = minOf(r.length + 16, 96)
        print("A " + Hashing.hexDump(a, from, len).replace("\n", "\n  "))
        println()
        print("B " + Hashing.hexDump(b, from, len).replace("\n", "\n  "))
        println()
    }
}
