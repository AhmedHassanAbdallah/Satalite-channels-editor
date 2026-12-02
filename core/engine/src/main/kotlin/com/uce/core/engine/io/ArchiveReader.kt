package com.uce.core.engine.io

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.util.zip.ZipInputStream

/** Resource limits applied to every import. Defaults are generous for channel files (usually < 8 MB). */
data class ImportLimits(
    val maxFileBytes: Long = 64L * 1024 * 1024,
    val maxTotalBytes: Long = 256L * 1024 * 1024,
    val maxEntries: Int = 4000,
    /** Rejects archive entries whose expansion ratio suggests a zip bomb. */
    val maxCompressionRatio: Int = 250,
)

class ImportLimitException(message: String) : RuntimeException(message)

enum class ArchiveKind { ZIP, RAR4, RAR5, SEVEN_ZIP, GZIP, TAR, NONE }

object ArchiveReader {

    fun kindOf(bytes: ByteArray): ArchiveKind = when {
        startsWith(bytes, byteArrayOf(0x50, 0x4B, 0x03, 0x04)) || startsWith(bytes, byteArrayOf(0x50, 0x4B, 0x05, 0x06)) -> ArchiveKind.ZIP
        startsWith(bytes, "Rar!\u001A\u0007\u0001\u0000".toByteArray(Charsets.ISO_8859_1)) -> ArchiveKind.RAR5
        startsWith(bytes, "Rar!\u001A\u0007\u0000".toByteArray(Charsets.ISO_8859_1)) -> ArchiveKind.RAR4
        startsWith(bytes, byteArrayOf(0x37, 0x7A, 0xBC.toByte(), 0xAF.toByte(), 0x27, 0x1C)) -> ArchiveKind.SEVEN_ZIP
        startsWith(bytes, byteArrayOf(0x1F, 0x8B.toByte())) -> ArchiveKind.GZIP
        bytes.size > 262 && String(bytes, 257, 5, Charsets.ISO_8859_1) == "ustar" -> ArchiveKind.TAR
        else -> ArchiveKind.NONE
    }

    /**
     * Turns imported bytes into a [SourceBundle]. ZIP archives are expanded (with zip-slip and
     * zip-bomb protection); any other content becomes a single-file bundle. RAR / 7z are
     * recognised but not expanded: the caller gets [UnsupportedArchiveException] with a clear message.
     */
    fun open(name: String, bytes: ByteArray, limits: ImportLimits = ImportLimits()): SourceBundle {
        if (bytes.size > limits.maxFileBytes) throw ImportLimitException("File is larger than ${limits.maxFileBytes} bytes")
        return when (val kind = kindOf(bytes)) {
            ArchiveKind.ZIP -> readZip(name, bytes, limits)
            ArchiveKind.RAR4, ArchiveKind.RAR5, ArchiveKind.SEVEN_ZIP ->
                throw UnsupportedArchiveException(kind, "$kind archives are recognised but cannot be expanded in-app yet. Extract them first (e.g. with 7-Zip) and import the extracted files or a ZIP.")
            else -> SourceBundle.single(name, bytes)
        }
    }

    /**
     * Entry names are tried as UTF-8 first; archives made by older Windows tools often store
     * names in a legacy code page (e.g. Arabic windows-1256), so those are tried next.
     */
    fun readZip(name: String, bytes: ByteArray, limits: ImportLimits = ImportLimits()): SourceBundle {
        val charsets = listOf("UTF-8", "windows-1256", "IBM437").mapNotNull { runCatching { java.nio.charset.Charset.forName(it) }.getOrNull() }
        var last: IllegalArgumentException? = null
        for (cs in charsets) {
            try {
                return readZip(name, bytes, limits, cs)
            } catch (e: UnsafePathException) {
                throw e
            } catch (e: IllegalArgumentException) {
                last = e // malformed entry name in this charset
            }
        }
        throw last ?: ImportLimitException("Unreadable ZIP")
    }

    private fun readZip(name: String, bytes: ByteArray, limits: ImportLimits, charset: java.nio.charset.Charset): SourceBundle {
        val files = mutableListOf<SourceFile>()
        var total = 0L
        var entries = 0
        ZipInputStream(ByteArrayInputStream(bytes), charset).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                entries++
                if (entries > limits.maxEntries) throw ImportLimitException("Archive has more than ${limits.maxEntries} entries")
                if (entry.isDirectory) continue
                val path = SafePaths.normalize(entry.name) // throws on zip-slip
                val out = ByteArrayOutputStream()
                val buf = ByteArray(64 * 1024)
                var size = 0L
                while (true) {
                    val n = zip.read(buf)
                    if (n < 0) break
                    size += n
                    total += n
                    if (size > limits.maxFileBytes) throw ImportLimitException("Entry $path exceeds ${limits.maxFileBytes} bytes")
                    if (total > limits.maxTotalBytes) throw ImportLimitException("Archive expands beyond ${limits.maxTotalBytes} bytes")
                    out.write(buf, 0, n)
                }
                val compressed = entry.compressedSize
                if (compressed > 0 && size > 1024 * 1024 && size / compressed > limits.maxCompressionRatio) {
                    throw ImportLimitException("Entry $path has a suspicious compression ratio")
                }
                files += SourceFile(path, out.toByteArray())
            }
        }
        if (files.isEmpty()) throw ImportLimitException("Archive contains no files")
        return SourceBundle(files, name)
    }

    private fun startsWith(bytes: ByteArray, prefix: ByteArray): Boolean =
        bytes.size >= prefix.size && prefix.indices.all { bytes[it] == prefix[it] }
}

class UnsupportedArchiveException(val kind: ArchiveKind, message: String) : RuntimeException(message)
