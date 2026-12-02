package com.uce.core.engine.probe

import com.uce.core.engine.util.Hashing
import com.uce.core.engine.util.Hashing.toHex
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Compact, storable description of a file used to compare an unknown file with known samples.
 * It is deliberately simple and explainable: every component of the similarity score is reported.
 */
data class BinaryFingerprint(
    val size: Int,
    val sha256: String,
    /** First 32 bytes, hex. */
    val headPrefixHex: String,
    /** Byte histogram normalised to parts-per-10 000 (256 entries). */
    val histogram: IntArray,
    val entropy: Double,
    val dominantStride: Int?,
) {
    override fun equals(other: Any?): Boolean =
        other is BinaryFingerprint && sha256 == other.sha256 && size == other.size

    override fun hashCode(): Int = sha256.hashCode()

    /** Serialises to a single line (stored in the sample library database). */
    fun encode(): String = listOf(
        size.toString(), sha256, headPrefixHex, histogram.joinToString(","),
        "%.4f".format(java.util.Locale.ROOT, entropy), dominantStride?.toString() ?: "",
    ).joinToString("|")

    companion object {
        fun of(bytes: ByteArray): BinaryFingerprint {
            val h = IntArray(256)
            for (b in bytes) h[b.toInt() and 0xFF]++
            return of(bytes, h, FileProbe.entropy(h, bytes.size), null)
        }

        internal fun of(bytes: ByteArray, histogram: IntArray, entropy: Double, stride: Int?): BinaryFingerprint {
            val total = max(1, bytes.size)
            val norm = IntArray(256) { ((histogram[it].toLong() * 10_000) / total).toInt() }
            return BinaryFingerprint(
                size = bytes.size,
                sha256 = Hashing.sha256Hex(bytes),
                headPrefixHex = bytes.copyOfRange(0, min(32, bytes.size)).toHex(),
                histogram = norm,
                entropy = entropy,
                dominantStride = stride,
            )
        }

        fun decode(text: String): BinaryFingerprint {
            val p = text.split("|")
            require(p.size == 6) { "Bad fingerprint encoding" }
            return BinaryFingerprint(
                size = p[0].toInt(),
                sha256 = p[1],
                headPrefixHex = p[2],
                histogram = p[3].split(",").map { it.toInt() }.toIntArray().also { require(it.size == 256) },
                entropy = p[4].toDouble(),
                dominantStride = p[5].takeIf { it.isNotEmpty() }?.toInt(),
            )
        }
    }
}

data class SimilarityScore(
    val total: Double,
    val histogramCosine: Double,
    val headerPrefixMatch: Double,
    val sizeRatio: Double,
    val strideMatch: Double,
) {
    fun explain(): String = "total=%.2f (histogram=%.2f, header=%.2f, size=%.2f, stride=%.2f)"
        .format(java.util.Locale.ROOT, total, histogramCosine, headerPrefixMatch, sizeRatio, strideMatch)
}

object Similarity {
    fun score(a: BinaryFingerprint, b: BinaryFingerprint): SimilarityScore {
        if (a.sha256 == b.sha256) return SimilarityScore(1.0, 1.0, 1.0, 1.0, 1.0)
        var dot = 0.0; var na = 0.0; var nb = 0.0
        for (i in 0 until 256) {
            val x = a.histogram[i].toDouble(); val y = b.histogram[i].toDouble()
            dot += x * y; na += x * x; nb += y * y
        }
        val cosine = if (na == 0.0 || nb == 0.0) 0.0 else dot / (sqrt(na) * sqrt(nb))
        val prefixBytes = commonPrefixBytes(a.headPrefixHex, b.headPrefixHex)
        val maxPrefix = min(a.headPrefixHex.length, b.headPrefixHex.length) / 2
        val header = if (maxPrefix == 0) 0.0 else prefixBytes.toDouble() / maxPrefix
        val sizeRatio = if (max(a.size, b.size) == 0) 1.0 else min(a.size, b.size).toDouble() / max(a.size, b.size)
        val stride = when {
            a.dominantStride == null && b.dominantStride == null -> 0.5
            a.dominantStride == b.dominantStride -> 1.0
            a.dominantStride != null && b.dominantStride != null &&
                (a.dominantStride % b.dominantStride == 0 || b.dominantStride % a.dominantStride == 0) -> 0.6
            else -> 0.0
        }
        val total = 0.40 * cosine + 0.30 * header + 0.20 * sizeRatio + 0.10 * stride
        return SimilarityScore(total, cosine, header, sizeRatio, stride)
    }

    private fun commonPrefixBytes(a: String, b: String): Int {
        var i = 0
        while (i + 1 < a.length && i + 1 < b.length && a[i] == b[i] && a[i + 1] == b[i + 1]) i += 2
        return i / 2
    }

    /** Absolute entropy difference, handy for reports. */
    fun entropyDelta(a: BinaryFingerprint, b: BinaryFingerprint) = abs(a.entropy - b.entropy)
}
