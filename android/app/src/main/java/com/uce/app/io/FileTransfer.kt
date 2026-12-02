package com.uce.app.io

import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import com.uce.core.engine.io.ArchiveReader
import com.uce.core.engine.io.ImportLimitException
import com.uce.core.engine.io.ImportLimits
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.SourceFile
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.OutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Reads user-picked documents through the Storage Access Framework. This covers internal storage,
 * SD cards and USB OTG drives (exposed by the system file picker) without storage permissions.
 * Bytes are copied into memory with size limits; the source document is never written to.
 */
class ImportReader(private val resolver: ContentResolver, private val limits: ImportLimits = ImportLimits()) {

    fun read(uris: List<Uri>): SourceBundle {
        require(uris.isNotEmpty()) { "No file selected" }
        val files = uris.map { uri -> displayName(uri) to readLimited(uri) }
        if (files.size == 1) {
            val (name, bytes) = files.single()
            return ArchiveReader.open(name, bytes, limits)
        }
        // Several files picked together (e.g. lamedb + bouquets): keep them side by side.
        val out = ArrayList<SourceFile>()
        val used = HashSet<String>()
        var total = 0L
        for ((name, bytes) in files) {
            total += bytes.size
            if (total > limits.maxTotalBytes) throw ImportLimitException("Selection is larger than ${limits.maxTotalBytes} bytes")
            if (ArchiveReader.kindOf(bytes) == com.uce.core.engine.io.ArchiveKind.ZIP) {
                ArchiveReader.readZip(name, bytes, limits).files.forEach { f ->
                    val path = unique("$name/${f.path}", used)
                    out += SourceFile(path, f.bytes())
                }
            } else {
                out += SourceFile(unique(name, used), bytes)
            }
        }
        return SourceBundle(out, files.first().first)
    }

    private fun unique(path: String, used: MutableSet<String>): String {
        var p = path
        var n = 2
        while (!used.add(p)) p = "$path ($n)".also { n++ }
        return p
    }

    private fun displayName(uri: Uri): String {
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val i = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (i >= 0) c.getString(i)?.let { return sanitize(it) }
            }
        }
        return sanitize(uri.lastPathSegment ?: "file")
    }

    /** Display names come from other apps: strip path separators and control characters. */
    private fun sanitize(name: String): String =
        name.substringAfterLast('/').substringAfterLast('\\').filter { it >= ' ' }.trim().ifEmpty { "file" }

    private fun readLimited(uri: Uri): ByteArray {
        val input = resolver.openInputStream(uri) ?: throw ImportLimitException("Cannot open the selected file")
        input.use { stream ->
            val out = ByteArrayOutputStream()
            val buf = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                val n = stream.read(buf)
                if (n < 0) break
                total += n
                if (total > limits.maxFileBytes) throw ImportLimitException("File is larger than ${limits.maxFileBytes / (1024 * 1024)} MB")
                out.write(buf, 0, n)
            }
            return out.toByteArray()
        }
    }
}

/** Writes a version to a user-chosen location (SAF document, including USB drives) or prepares it for sharing. */
object ExportWriter {
    /** Suggested file name: the single file's name, or "<label>.zip" for multi-file bundles. */
    fun suggestedName(bundle: SourceBundle): String =
        if (bundle.files.size == 1) bundle.files.single().name else bundle.label.substringBeforeLast('.') + ".zip"

    fun mimeType(bundle: SourceBundle): String = if (bundle.files.size == 1) "application/octet-stream" else "application/zip"

    fun write(bundle: SourceBundle, out: OutputStream) {
        if (bundle.files.size == 1) {
            out.write(bundle.files.single().bytes())
        } else {
            ZipOutputStream(out).use { zip ->
                bundle.files.forEach { f -> zip.putNextEntry(ZipEntry(f.path)); zip.write(f.bytes()); zip.closeEntry() }
            }
        }
        out.flush()
    }

    fun writeTo(resolver: ContentResolver, uri: Uri, bundle: SourceBundle) {
        // "w" truncates; the user explicitly chose this destination in the system picker.
        resolver.openOutputStream(uri, "wt")?.use { write(bundle, it) } ?: error("Cannot write to the selected location")
    }

    fun shareIntent(context: Context, bundle: SourceBundle): Intent {
        val dir = File(context.cacheDir, "share").apply { mkdirs(); listFiles()?.forEach { it.delete() } }
        val file = File(dir, suggestedName(bundle))
        file.outputStream().use { write(bundle, it) }
        val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
        return Intent(Intent.ACTION_SEND).apply {
            type = mimeType(bundle)
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
    }

    fun shareText(subject: String, text: String): Intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_SUBJECT, subject)
        putExtra(Intent.EXTRA_TEXT, text)
    }
}
