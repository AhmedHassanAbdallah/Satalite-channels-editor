package com.uce.core.engine.io

import com.uce.core.engine.util.Hashing

/**
 * One imported file, held in memory. Imported bytes are treated purely as data: they are never
 * executed, never used as paths without sanitising, and never interpreted as commands.
 */
class SourceFile(path: String, bytes: ByteArray) {
    /** Normalised relative path ("etc/enigma2/lamedb"), always using '/' separators. */
    val path: String = SafePaths.normalize(path)
    private val data: ByteArray = bytes.copyOf()

    val size: Int get() = data.size
    val name: String get() = path.substringAfterLast('/')
    val extension: String get() = name.substringAfterLast('.', "").lowercase()
    val sha256: String by lazy { Hashing.sha256Hex(data) }

    /** Returns a defensive copy; the original bytes can never be modified through this object. */
    fun bytes(): ByteArray = data.copyOf()

    /** Copy of the first [n] bytes (cheap header checks). */
    fun head(n: Int): ByteArray = data.copyOfRange(0, minOf(n, data.size))

    /** Read-only view for analysis code that promises not to mutate. */
    internal fun unsafeBytes(): ByteArray = data

    fun text(charset: java.nio.charset.Charset = Charsets.UTF_8): String = String(data, charset)

    override fun toString(): String = "SourceFile($path, $size bytes)"
}

/** A set of related files (a single channel file, or e.g. an Enigma2 settings folder). */
class SourceBundle(files: List<SourceFile>, val label: String = files.firstOrNull()?.name ?: "bundle") {
    val files: List<SourceFile> = files.sortedBy { it.path }

    init {
        val dup = this.files.groupBy { it.path }.filterValues { it.size > 1 }.keys
        require(dup.isEmpty()) { "Duplicate paths in bundle: $dup" }
    }

    val totalSize: Long get() = files.sumOf { it.size.toLong() }

    /** Finds a file by name (case-insensitive), ignoring directories. */
    fun findByName(name: String): SourceFile? = files.firstOrNull { it.name.equals(name, ignoreCase = true) }

    fun filesMatching(predicate: (SourceFile) -> Boolean): List<SourceFile> = files.filter(predicate)

    fun replacing(replacements: List<SourceFile>, removedPaths: Set<String> = emptySet()): SourceBundle {
        val byPath = files.associateBy { it.path }.toMutableMap()
        removedPaths.forEach { byPath.remove(SafePaths.normalize(it)) }
        replacements.forEach { byPath[it.path] = it }
        return SourceBundle(byPath.values.toList(), label)
    }

    companion object {
        fun single(name: String, bytes: ByteArray): SourceBundle = SourceBundle(listOf(SourceFile(name, bytes)), name)
    }
}

/** Raised when an imported path could escape its root. */
class UnsafePathException(message: String) : IllegalArgumentException(message)

object SafePaths {
    /**
     * Normalises an archive/user supplied path and rejects anything that could escape the
     * extraction root (zip-slip): absolute paths, drive letters, ".." segments, NUL bytes.
     */
    fun normalize(raw: String): String {
        fun check(ok: Boolean, msg: () -> String) { if (!ok) throw UnsafePathException(msg()) }
        check(!raw.contains('\u0000')) { "Path contains NUL" }
        val unified = raw.replace('\\', '/')
        check(!unified.startsWith("/")) { "Absolute paths are not allowed: $raw" }
        check(!Regex("^[A-Za-z]:").containsMatchIn(unified)) { "Drive paths are not allowed: $raw" }
        val parts = unified.split('/').filter { it.isNotEmpty() && it != "." }
        check(parts.none { it == ".." }) { "Parent traversal is not allowed: $raw" }
        check(parts.isNotEmpty()) { "Empty path" }
        return parts.joinToString("/")
    }
}
