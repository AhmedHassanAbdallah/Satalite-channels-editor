package com.uce.core.engine.storage

import com.uce.core.engine.io.SafePaths
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.SourceFile
import com.uce.core.engine.util.Hashing
import java.io.File

class IntegrityException(message: String) : RuntimeException(message)

/**
 * Content-addressed, write-once file storage (one file per SHA-256). Stored files are made
 * read-only and verified on every read, so an original import can never be silently altered.
 * Project versions reference blobs through a [BundleManifest].
 */
class BlobStore(private val root: File) {
    init {
        root.mkdirs()
    }

    fun put(bytes: ByteArray): String {
        val sha = Hashing.sha256Hex(bytes)
        val target = File(root, sha)
        if (!target.exists()) {
            val tmp = File(root, "$sha.tmp-${System.nanoTime()}")
            tmp.writeBytes(bytes)
            if (!tmp.renameTo(target)) {
                tmp.delete()
                if (!target.exists()) throw IntegrityException("Could not store blob $sha")
            }
            target.setReadOnly()
        }
        return sha
    }

    fun get(sha: String): ByteArray {
        require(sha.matches(Regex("[0-9a-f]{64}"))) { "Bad blob id" }
        val f = File(root, sha)
        if (!f.exists()) throw IntegrityException("Missing blob $sha")
        val bytes = f.readBytes()
        val actual = Hashing.sha256Hex(bytes)
        if (actual != sha) throw IntegrityException("Blob $sha is corrupted (found $actual)")
        return bytes
    }

    fun contains(sha: String): Boolean = File(root, sha).exists()

    /** Deletes blobs that no manifest references any more. Returns the number deleted. */
    fun collectGarbage(referenced: Set<String>): Int {
        var n = 0
        root.listFiles()?.forEach { f ->
            if (f.name !in referenced && (f.name.matches(Regex("[0-9a-f]{64}")) || f.name.contains(".tmp-"))) {
                f.setWritable(true)
                if (f.delete()) n++
            }
        }
        return n
    }

    fun storeBundle(bundle: SourceBundle): BundleManifest =
        BundleManifest(bundle.files.map { BundleManifest.Entry(it.path, put(it.bytes()), it.size.toLong()) }, bundle.label)

    fun loadBundle(manifest: BundleManifest): SourceBundle =
        SourceBundle(manifest.entries.map { SourceFile(it.path, get(it.sha256)) }, manifest.label)
}

/** Text form "sha256<TAB>size<TAB>path" per line; first line "#label <name>". */
data class BundleManifest(val entries: List<Entry>, val label: String) {
    data class Entry(val path: String, val sha256: String, val size: Long)

    val totalBytes: Long get() = entries.sumOf { it.size }

    fun encode(): String = buildString {
        append("#label ").append(label.replace("\n", " ")).append('\n')
        entries.forEach { append(it.sha256).append('\t').append(it.size).append('\t').append(it.path).append('\n') }
    }

    companion object {
        fun decode(text: String): BundleManifest {
            var label = "bundle"
            val entries = ArrayList<Entry>()
            text.lines().filter { it.isNotBlank() }.forEach { line ->
                if (line.startsWith("#label ")) label = line.removePrefix("#label ")
                else {
                    val p = line.split('\t', limit = 3)
                    require(p.size == 3) { "Bad manifest line" }
                    entries += Entry(SafePaths.normalize(p[2]), p[0], p[1].toLong())
                }
            }
            return BundleManifest(entries, label)
        }
    }
}
