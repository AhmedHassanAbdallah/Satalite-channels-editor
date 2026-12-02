package com.uce.tools.formatlab

import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.probe.BinaryFingerprint
import com.uce.core.engine.probe.ByteDiff
import com.uce.core.engine.probe.FileProbe
import com.uce.core.engine.probe.ProbeReport
import com.uce.core.engine.probe.Similarity
import com.uce.formats.catalog.BuiltInFormats
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.Instant

@Serializable
data class StrideDto(val stride: Int, val matchRate: Double, val lift: Double)

/**
 * One catalogued sample. The fields after `candidates` are curated by a human analyst once the
 * format is understood (they start as "unclassified" / "not analysed").
 */
@Serializable
data class FileEntry(
    val path: String,
    val folder: String,
    val name: String,
    val extension: String,
    val size: Int,
    val sha256: String,
    val crc32: String,
    val entropy: Double,
    val zeroPct: Double,
    val ffPct: Double,
    val printablePct: Double,
    val trailingFill: Int,
    val signatures: List<String>,
    val isText: Boolean,
    val validUtf8: Boolean,
    val arabicUtf8Chars: Int,
    val cp1256ArabicRuns: Int,
    val strides: List<StrideDto>,
    val structureHints: List<String>,
    val topStrings: List<String>,
    val fingerprint: String,
    val detectedFormat: String?,
    val detectedConfidence: Int?,
    val candidates: List<String>,
    val family: String = "unclassified",
    val manufacturer: String = "",
    val models: List<String> = emptyList(),
    val understanding: String = "not analysed",
    val readStatus: String = "none",
    val writeStatus: String = "none",
    val notes: String = "",
)

@Serializable
data class FolderEntry(val path: String, val files: Int, val totalBytes: Long)

@Serializable
data class PairDiff(val a: String, val b: String, val differingBytes: Int, val regionCount: Int, val firstRegions: List<String>)

@Serializable
data class SizeGroup(val size: Int, val paths: List<String>, val pairDiffs: List<PairDiff>)

@Serializable
data class Cluster(val label: String, val paths: List<String>, val note: String = "")

@Serializable
data class Catalog(
    val generatedAt: String,
    val tool: String,
    val totalFiles: Int,
    val totalBytes: Long,
    val extensionCounts: Map<String, Int>,
    val folders: List<FolderEntry>,
    val files: List<FileEntry>,
    val duplicateGroups: List<List<String>>,
    val sameSizeGroups: List<SizeGroup>,
    val headerClusters: List<Cluster>,
    val similarityClusters: List<Cluster>,
)

object CatalogJson {
    private val json = Json { prettyPrint = true; encodeDefaults = true }
    fun encode(c: Catalog): String = json.encodeToString(Catalog.serializer(), c)
    fun decode(s: String): Catalog = json.decodeFromString(Catalog.serializer(), s)
}

object Indexer {
    private const val SIMILARITY_THRESHOLD = 0.90
    private const val MAX_PAIRS_PER_GROUP = 40

    fun build(samples: List<Sample>): Catalog {
        val engine = BuiltInFormats.detectionEngine()
        val probes = samples.associate { it.path to FileProbe.analyze(it.path, it.bytes) }
        val entries = samples.map { s ->
            val p = probes.getValue(s.path)
            val report = engine.analyze(SourceBundle.single(s.path.substringAfterLast('/'), s.bytes), read = false)
            entry(s.path, p, report.selected?.descriptor?.id, report.selected?.detection?.confidence,
                report.candidates.map { "${it.descriptor.id}:${it.detection.confidence}" })
        }
        val byPath = samples.associateBy { it.path }

        val dupes = entries.groupBy { it.sha256 }.values.filter { it.size > 1 }.map { g -> g.map { it.path } }
        val sizeGroups = entries.groupBy { it.size }.filter { (_, g) -> g.map { it.sha256 }.distinct().size > 1 }
            .toSortedMap().map { (size, g) ->
                val unique = g.distinctBy { it.sha256 }
                val pairs = ArrayList<PairDiff>()
                loop@ for (i in unique.indices) for (j in i + 1 until unique.size) {
                    if (pairs.size >= MAX_PAIRS_PER_GROUP) break@loop
                    val d = ByteDiff.compare(byPath.getValue(unique[i].path).bytes, byPath.getValue(unique[j].path).bytes)
                    pairs += PairDiff(unique[i].path, unique[j].path, d.differingBytes ?: -1, d.regions.size,
                        d.regions.take(8).map { "0x%x+%d".format(it.offset, it.length) })
                }
                SizeGroup(size, g.map { it.path }, pairs)
            }

        val headerClusters = entries.filter { it.size >= 16 }
            .groupBy { probes.getValue(it.path).fingerprint.headPrefixHex.take(16) }
            .filter { it.value.size > 1 }
            .map { (prefix, g) -> Cluster("header ${prefix.chunked(2).joinToString(" ")}", g.map { it.path }, "same first 8 bytes") }
            .sortedByDescending { it.paths.size }

        val fps = entries.distinctBy { it.sha256 }.map { it.path to probes.getValue(it.path).fingerprint }
        val similarity = clusters(fps)

        val folders = samples.flatMap { s -> s.path.split('/').dropLast(1).runningReduce { a, b -> "$a/$b" } }.distinct().sorted()
            .map { folder ->
                val inFolder = entries.filter { it.folder == folder }
                FolderEntry(folder, inFolder.size, inFolder.sumOf { it.size.toLong() })
            }

        return Catalog(
            generatedAt = Instant.now().toString(),
            tool = "format-lab 0.1",
            totalFiles = entries.size,
            totalBytes = entries.sumOf { it.size.toLong() },
            extensionCounts = entries.groupingBy { it.extension.ifEmpty { "(none)" } }.eachCount().toSortedMap(),
            folders = folders,
            files = entries,
            duplicateGroups = dupes,
            sameSizeGroups = sizeGroups,
            headerClusters = headerClusters,
            similarityClusters = similarity,
        )
    }

    private fun entry(path: String, p: ProbeReport, detected: String?, confidence: Int?, candidates: List<String>) = FileEntry(
        path = path,
        folder = path.substringBeforeLast('/', ""),
        name = p.name,
        extension = p.extension,
        size = p.size,
        sha256 = p.sha256,
        crc32 = "%08x".format(p.crc32),
        entropy = round(p.entropy),
        zeroPct = round(p.zeroRatio * 100),
        ffPct = round(p.ffRatio * 100),
        printablePct = round(p.printableRatio * 100),
        trailingFill = p.trailingFillBytes,
        signatures = p.signatures.map { it.label },
        isText = p.text.isLikelyText,
        validUtf8 = p.text.validUtf8,
        arabicUtf8Chars = p.text.arabicUtf8Chars,
        cp1256ArabicRuns = p.text.cp1256ArabicRuns,
        strides = p.strides.map { StrideDto(it.stride, round(it.matchRate), round(it.lift)) },
        structureHints = p.structureHints,
        topStrings = p.strings.asSequence().map { it.text.trim() }.filter { it.length >= 5 }.distinct().take(25).toList(),
        fingerprint = p.fingerprint.encode(),
        detectedFormat = detected,
        detectedConfidence = confidence,
        candidates = candidates,
    )

    private fun round(v: Double) = Math.round(v * 1000) / 1000.0

    /** Single-linkage clustering on the explainable similarity score. */
    private fun clusters(fps: List<Pair<String, BinaryFingerprint>>): List<Cluster> {
        val parent = IntArray(fps.size) { it }
        fun find(x: Int): Int { var r = x; while (parent[r] != r) r = parent[r]; return r }
        for (i in fps.indices) for (j in i + 1 until fps.size) {
            if (Similarity.score(fps[i].second, fps[j].second).total >= SIMILARITY_THRESHOLD) parent[find(i)] = find(j)
        }
        return fps.indices.groupBy { find(it) }.values.filter { it.size > 1 }
            .map { idx -> Cluster("similar (≥ $SIMILARITY_THRESHOLD)", idx.map { fps[it].first }) }
            .sortedByDescending { it.paths.size }
    }
}
