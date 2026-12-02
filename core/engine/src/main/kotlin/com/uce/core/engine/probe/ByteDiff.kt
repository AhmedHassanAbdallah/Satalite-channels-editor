package com.uce.core.engine.probe

/** Byte-level comparison of two samples (e.g. Arabic vs English variant of the same receiver file). */
data class DiffRegion(val offset: Int, val length: Int)

data class ByteDiffResult(
    val sizeA: Int,
    val sizeB: Int,
    val commonPrefix: Int,
    val commonSuffix: Int,
    /** Only computed when sizes are equal (positional diff). */
    val differingBytes: Int?,
    val regions: List<DiffRegion>,
) {
    val identical: Boolean get() = sizeA == sizeB && differingBytes == 0
}

object ByteDiff {
    fun compare(a: ByteArray, b: ByteArray, mergeGap: Int = 16, maxRegions: Int = 500): ByteDiffResult {
        var prefix = 0
        val minLen = minOf(a.size, b.size)
        while (prefix < minLen && a[prefix] == b[prefix]) prefix++
        var suffix = 0
        while (suffix < minLen - prefix && a[a.size - 1 - suffix] == b[b.size - 1 - suffix]) suffix++
        if (a.size != b.size) return ByteDiffResult(a.size, b.size, prefix, suffix, null, emptyList())
        val regions = ArrayList<DiffRegion>()
        var diffs = 0
        var start = -1
        var lastDiff = -1
        for (i in a.indices) {
            if (a[i] != b[i]) {
                diffs++
                if (start < 0) start = i
                else if (i - lastDiff > mergeGap) {
                    if (regions.size < maxRegions) regions += DiffRegion(start, lastDiff - start + 1)
                    start = i
                }
                lastDiff = i
            }
        }
        if (start >= 0 && regions.size < maxRegions) regions += DiffRegion(start, lastDiff - start + 1)
        return ByteDiffResult(a.size, b.size, prefix, suffix, diffs, regions)
    }
}
