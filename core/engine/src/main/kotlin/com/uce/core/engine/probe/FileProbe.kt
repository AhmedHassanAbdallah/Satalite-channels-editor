package com.uce.core.engine.probe

import com.uce.core.engine.io.SourceFile
import com.uce.core.engine.util.Hashing
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import kotlin.math.ln

/**
 * Format-independent binary analysis of one file. Produces evidence only — it never decides on
 * a format by itself. Used by the detection engine, the Unknown Format Analysis screen and the
 * `format-lab` research CLI.
 */
data class ProbeReport(
    val path: String,
    val name: String,
    val extension: String,
    val size: Int,
    val sha256: String,
    val crc32: Long,
    val headerHexDump: String,
    val signatures: List<SignatureHit>,
    val entropy: Double,
    val blockEntropy: BlockEntropy,
    val zeroRatio: Double,
    val ffRatio: Double,
    val printableRatio: Double,
    val trailingFillBytes: Int,
    val text: TextProfile,
    val strings: List<FoundString>,
    val strides: List<StrideCandidate>,
    val structureHints: List<String>,
    val fingerprint: BinaryFingerprint,
) {
    val isLikelyCompressedOrEncrypted: Boolean get() = entropy > 7.6 && signatures.none { it.category == SignatureCategory.IMAGE }
}

data class BlockEntropy(val blockSize: Int, val min: Double, val max: Double, val mean: Double, val highEntropyBlocks: Int, val blocks: Int)

data class TextProfile(
    val isLikelyText: Boolean,
    val validUtf8: Boolean,
    val hasUtf8Bom: Boolean,
    val utf16Bom: String?,
    val lineCount: Int,
    val arabicUtf8Chars: Int,
    /** Runs that decode as Arabic letters in windows-1256 — a hint only (binary data produces false positives). */
    val cp1256ArabicRuns: Int,
    val cp1256Samples: List<String>,
)

enum class StringEncoding { ASCII, UTF8, UTF16LE }

data class FoundString(val offset: Int, val text: String, val encoding: StringEncoding)

/** A candidate fixed record length: bytes repeat at distance [stride] [lift]× more often than chance. */
data class StrideCandidate(val stride: Int, val matchRate: Double, val lift: Double)

object FileProbe {
    private const val MAX_STRINGS = 300
    private const val STRIDE_WINDOW = 128 * 1024
    private const val MIN_STRIDE = 4
    private const val MAX_STRIDE = 2048

    fun analyze(file: SourceFile): ProbeReport = analyze(file.path, file.unsafeBytes())

    fun analyze(path: String, bytes: ByteArray): ProbeReport {
        val name = path.substringAfterLast('/')
        val histogram = IntArray(256)
        var printable = 0
        for (b in bytes) {
            val v = b.toInt() and 0xFF
            histogram[v]++
            if (v in 0x20..0x7E || v == 0x09 || v == 0x0A || v == 0x0D) printable++
        }
        val size = bytes.size
        val entropy = entropy(histogram, size)
        val text = textProfile(bytes, printable)
        val strides = if (text.isLikelyText) emptyList() else strideCandidates(bytes, histogram)
        val signatures = Signatures.scan(bytes)
        val fingerprint = BinaryFingerprint.of(bytes, histogram, entropy, strides.firstOrNull()?.stride)
        return ProbeReport(
            path = path,
            name = name,
            extension = name.substringAfterLast('.', "").lowercase(),
            size = size,
            sha256 = Hashing.sha256Hex(bytes),
            crc32 = Hashing.crc32(bytes),
            headerHexDump = Hashing.hexDump(bytes, 0, 128),
            signatures = signatures,
            entropy = entropy,
            blockEntropy = blockEntropy(bytes, 4096),
            zeroRatio = ratio(histogram[0], size),
            ffRatio = ratio(histogram[0xFF], size),
            printableRatio = ratio(printable, size),
            trailingFillBytes = trailingFill(bytes),
            text = text,
            strings = extractStrings(bytes),
            strides = strides,
            structureHints = structureHints(bytes),
            fingerprint = fingerprint,
        )
    }

    private fun ratio(n: Int, d: Int) = if (d == 0) 0.0 else n.toDouble() / d

    fun entropy(histogram: IntArray, total: Int): Double {
        if (total == 0) return 0.0
        var e = 0.0
        for (c in histogram) if (c > 0) {
            val p = c.toDouble() / total
            e -= p * ln(p) / ln(2.0)
        }
        return e
    }

    private fun blockEntropy(bytes: ByteArray, blockSize: Int): BlockEntropy {
        if (bytes.isEmpty()) return BlockEntropy(blockSize, 0.0, 0.0, 0.0, 0, 0)
        val values = ArrayList<Double>()
        var off = 0
        while (off < bytes.size) {
            val end = minOf(bytes.size, off + blockSize)
            val h = IntArray(256)
            for (i in off until end) h[bytes[i].toInt() and 0xFF]++
            values += entropy(h, end - off)
            off = end
        }
        return BlockEntropy(blockSize, values.min(), values.max(), values.average(), values.count { it > 7.5 }, values.size)
    }

    private fun trailingFill(bytes: ByteArray): Int {
        if (bytes.isEmpty()) return 0
        val last = bytes.last()
        if (last != 0x00.toByte() && last != 0xFF.toByte()) return 0
        var i = bytes.size - 1
        while (i >= 0 && bytes[i] == last) i--
        return bytes.size - 1 - i
    }

    private fun textProfile(bytes: ByteArray, printable: Int): TextProfile {
        val hasBom = bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()
        val utf16 = when {
            bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte() -> "UTF-16LE"
            bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte() -> "UTF-16BE"
            else -> null
        }
        val validUtf8 = isValidUtf8(bytes)
        var arabic = 0
        var i = 0
        while (i < bytes.size - 1) {
            val b0 = bytes[i].toInt() and 0xFF
            val b1 = bytes[i + 1].toInt() and 0xFF
            if (b0 in 0xD8..0xDB && b1 in 0x80..0xBF) { arabic++; i += 2 } else i++
        }
        val nonPrintableHigh = bytes.size - printable
        // Text if mostly printable ASCII, or valid UTF-8 without control bytes.
        val controls = bytes.count { val v = it.toInt() and 0xFF; v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D }
        val isText = bytes.isNotEmpty() && controls == 0 && (validUtf8 || nonPrintableHigh < bytes.size / 10)
        val (runs, samples) = cp1256Runs(bytes)
        return TextProfile(
            isLikelyText = isText,
            validUtf8 = validUtf8,
            hasUtf8Bom = hasBom,
            utf16Bom = utf16,
            lineCount = if (isText) bytes.count { it == '\n'.code.toByte() } + 1 else 0,
            arabicUtf8Chars = arabic,
            cp1256ArabicRuns = runs,
            cp1256Samples = samples,
        )
    }

    private fun isValidUtf8(bytes: ByteArray): Boolean = try {
        Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes))
        true
    } catch (_: CharacterCodingException) {
        false
    }

    private val cp1256: Charset? = runCatching { Charset.forName("windows-1256") }.getOrNull()

    /** Arabic letters in windows-1256 occupy 0xC1–0xFE (with gaps for Latin letters). */
    private fun isCp1256ArabicLetter(v: Int): Boolean =
        v in 0xC1..0xD6 || v in 0xD8..0xDF || v == 0xE1 || v in 0xE3..0xE6 || v == 0xEC || v == 0xED

    private fun cp1256Runs(bytes: ByteArray): Pair<Int, List<String>> {
        var runs = 0
        val samples = mutableListOf<String>()
        var start = -1
        var letters = 0
        fun close(end: Int) {
            if (start >= 0 && letters >= 4) {
                runs++
                if (samples.size < 10 && cp1256 != null) samples += String(bytes, start, end - start, cp1256).trim()
            }
            start = -1; letters = 0
        }
        for (i in bytes.indices) {
            val v = bytes[i].toInt() and 0xFF
            val letter = isCp1256ArabicLetter(v)
            if (letter || (start >= 0 && v == 0x20)) {
                if (start < 0) start = i
                if (letter) letters++
            } else close(i)
        }
        close(bytes.size)
        return runs to samples
    }

    fun extractStrings(bytes: ByteArray, minLength: Int = 4): List<FoundString> {
        val out = ArrayList<FoundString>()
        // ASCII / UTF-8 runs (printable ASCII plus well-formed 2-byte UTF-8 sequences).
        var i = 0
        var start = -1
        val sb = java.io.ByteArrayOutputStream()
        var chars = 0
        var hasMultibyte = false
        fun flush() {
            if (start >= 0 && chars >= minLength && out.size < MAX_STRINGS) {
                val raw = sb.toByteArray()
                out += FoundString(start, String(raw, Charsets.UTF_8), if (hasMultibyte) StringEncoding.UTF8 else StringEncoding.ASCII)
            }
            start = -1; chars = 0; hasMultibyte = false; sb.reset()
        }
        while (i < bytes.size) {
            val v = bytes[i].toInt() and 0xFF
            if (v in 0x20..0x7E) {
                if (start < 0) start = i
                sb.write(v); chars++; i++
            } else if (v in 0xC2..0xDF && i + 1 < bytes.size && (bytes[i + 1].toInt() and 0xC0) == 0x80) {
                if (start < 0) start = i
                sb.write(v); sb.write(bytes[i + 1].toInt() and 0xFF); chars++; hasMultibyte = true; i += 2
            } else {
                flush(); i++
            }
        }
        flush()
        // UTF-16LE runs (ASCII range), common in Windows-made tools and some TV exports.
        i = 0
        while (i + 1 < bytes.size && out.size < MAX_STRINGS) {
            var j = i
            val s = StringBuilder()
            while (j + 1 < bytes.size) {
                val lo = bytes[j].toInt() and 0xFF
                val hi = bytes[j + 1].toInt() and 0xFF
                if (hi == 0 && lo in 0x20..0x7E) { s.append(lo.toChar()); j += 2 } else break
            }
            if (s.length >= minLength) { out += FoundString(i, s.toString(), StringEncoding.UTF16LE); i = j } else i += 1
        }
        return out.sortedBy { it.offset }
    }

    /**
     * Fixed-length record detection: for each candidate stride, measure how often byte[i] equals
     * byte[i+stride], ignoring 0x00/0xFF fill. Compared to the chance rate implied by the byte
     * histogram, a strong lift suggests an array of records of that length.
     */
    fun strideCandidates(bytes: ByteArray, histogram: IntArray): List<StrideCandidate> {
        if (bytes.size < 256) return emptyList()
        val window = densestWindow(bytes, STRIDE_WINDOW)
        val start = window.first
        val end = window.last + 1
        val n = end - start
        // chance level from the histogram of non-fill bytes
        var nonFill = 0L
        var sumSq = 0.0
        for (v in 1..0xFE) nonFill += histogram[v]
        if (nonFill == 0L) return emptyList()
        for (v in 1..0xFE) { val p = histogram[v].toDouble() / nonFill; sumSq += p * p }
        val chance = sumSq.coerceAtLeast(1.0 / 256)
        val maxStride = minOf(MAX_STRIDE, n / 4)
        val results = ArrayList<StrideCandidate>()
        val step = if (n > 32 * 1024) 3 else 1
        for (stride in MIN_STRIDE..maxStride) {
            var matches = 0
            var counted = 0
            var i = start
            val limit = end - stride
            while (i < limit) {
                val a = bytes[i]
                if (a != 0.toByte() && a != 0xFF.toByte()) {
                    counted++
                    if (a == bytes[i + stride]) matches++
                }
                i += step
            }
            if (counted < 64) continue
            val rate = matches.toDouble() / counted
            results += StrideCandidate(stride, rate, rate / chance)
        }
        // Keep strong candidates and drop harmonics (multiples of an equally strong smaller stride).
        val strong = results.filter { it.lift >= 3.0 && it.matchRate >= 0.15 }.sortedByDescending { it.lift }
        val kept = ArrayList<StrideCandidate>()
        for (c in strong) {
            if (kept.none { k -> c.stride % k.stride == 0 && k.lift >= c.lift * 0.8 }) kept += c
            if (kept.size >= 5) break
        }
        return kept
    }

    private fun densestWindow(bytes: ByteArray, size: Int): IntRange {
        if (bytes.size <= size) return bytes.indices
        var bestStart = 0
        var bestScore = -1
        var off = 0
        val step = size / 2
        while (off < bytes.size) {
            val end = minOf(bytes.size, off + size)
            var score = 0
            var i = off
            while (i < end) { val b = bytes[i]; if (b != 0.toByte() && b != 0xFF.toByte()) score++; i += 16 }
            if (score > bestScore) { bestScore = score; bestStart = off }
            off += step
        }
        return bestStart until minOf(bytes.size, bestStart + size)
    }

    /** Cheap structural observations: size fields in the header and simple checksum placements. */
    fun structureHints(bytes: ByteArray): List<String> {
        val hints = ArrayList<String>()
        val n = bytes.size
        if (n < 16) return hints
        fun u32le(o: Int) = (bytes[o].toLong() and 0xFF) or ((bytes[o + 1].toLong() and 0xFF) shl 8) or
            ((bytes[o + 2].toLong() and 0xFF) shl 16) or ((bytes[o + 3].toLong() and 0xFF) shl 24)
        fun u32be(o: Int) = ((bytes[o].toLong() and 0xFF) shl 24) or ((bytes[o + 1].toLong() and 0xFF) shl 16) or
            ((bytes[o + 2].toLong() and 0xFF) shl 8) or (bytes[o + 3].toLong() and 0xFF)
        val headerEnd = minOf(64, n - 4)
        for (o in 0..headerEnd step 1) {
            if (o + 4 > n) break
            val le = u32le(o); val be = u32be(o)
            for ((label, v) in listOf("LE" to le, "BE" to be)) {
                if (v == n.toLong()) hints += "u32$label at 0x%02x equals file size ($n)".format(o)
                else if (v > 16 && v == (n - o - 4).toLong()) hints += "u32$label at 0x%02x equals remaining length after it (${v})".format(o)
            }
        }
        val crcBody = Hashing.crc32(bytes, 0, n - 4)
        if (crcBody == u32le(n - 4)) hints += "Last 4 bytes = CRC32(LE) of preceding data"
        if (crcBody == u32be(n - 4)) hints += "Last 4 bytes = CRC32(BE) of preceding data"
        val crcTail = Hashing.crc32(bytes, 4, n)
        if (crcTail == u32le(0)) hints += "First 4 bytes = CRC32(LE) of following data"
        if (crcTail == u32be(0)) hints += "First 4 bytes = CRC32(BE) of following data"
        var sum = 0L
        for (i in 0 until n - 4) sum += bytes[i].toLong() and 0xFF
        if ((sum and 0xFFFFFFFFL) == u32le(n - 4) || (sum and 0xFFFFFFFFL) == u32be(n - 4)) hints += "Last 4 bytes = 32-bit byte sum of preceding data"
        val sum16 = sum and 0xFFFF
        val last16le = (bytes[n - 2].toLong() and 0xFF) or ((bytes[n - 1].toLong() and 0xFF) shl 8)
        val last16be = ((bytes[n - 2].toLong() and 0xFF) shl 8) or (bytes[n - 1].toLong() and 0xFF)
        if (sum16 != 0L && (sum16 == last16le || sum16 == last16be)) hints += "Last 2 bytes may be a 16-bit byte sum (weak evidence)"
        return hints.distinct()
    }
}
