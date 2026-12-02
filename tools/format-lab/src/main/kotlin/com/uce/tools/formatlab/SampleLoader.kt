package com.uce.tools.formatlab

import com.uce.core.engine.io.ArchiveKind
import com.uce.core.engine.io.ArchiveReader
import com.uce.core.engine.io.ImportLimits
import java.io.File
import java.nio.file.Files

/** A sample with its path relative to the input root (folder structure kept for the report). */
class Sample(val path: String, val bytes: ByteArray)

object SampleLoader {
    private val limits = ImportLimits(maxFileBytes = 256L * 1024 * 1024, maxTotalBytes = 2L * 1024 * 1024 * 1024, maxEntries = 20_000)

    fun load(input: File): List<Sample> = when {
        input.isDirectory -> walk(input, input.name)
        input.isFile -> {
            val head = input.inputStream().use { it.readNBytes(512) }
            when (ArchiveReader.kindOf(head)) {
                ArchiveKind.ZIP -> ArchiveReader.readZip(input.name, input.readBytes(), limits).files.map { Sample("${input.name}/${it.path}", it.bytes()) }
                ArchiveKind.RAR4, ArchiveKind.RAR5, ArchiveKind.SEVEN_ZIP -> extractExternally(input)
                else -> listOf(Sample(input.name, input.readBytes()))
            }
        }
        else -> throw CliException("input not found: $input")
    }

    private fun walk(root: File, prefix: String): List<Sample> =
        root.walkTopDown().onEnter { !Files.isSymbolicLink(it.toPath()) }
            .filter { it.isFile && !Files.isSymbolicLink(it.toPath()) }
            .sortedBy { it.path }
            .map { Sample(prefix + "/" + it.relativeTo(root).invariantSeparatorsPath, it.readBytes()) }
            .toList()

    /**
     * RAR/7z: the JVM has no RAR5 decoder, so an installed 7-Zip (7z / 7zz) or unrar is used to
     * extract into a fresh temporary directory, which is then verified to contain no paths
     * outside it before reading.
     */
    private fun extractExternally(archive: File): List<Sample> {
        val tmp = Files.createTempDirectory("format-lab-").toFile()
        val tool = listOf("7zz", "7z", "unrar").firstOrNull { which(it) }
            ?: throw CliException("${archive.name}: extracting RAR/7z needs 7-Zip (7z/7zz) or unrar on PATH. Alternatively extract it yourself and pass the folder.")
        val cmd = when (tool) {
            "unrar" -> listOf(tool, "x", "-o+", "-y", archive.absolutePath, tmp.absolutePath + File.separator)
            else -> listOf(tool, "x", "-y", "-o" + tmp.absolutePath, archive.absolutePath)
        }
        val proc = ProcessBuilder(cmd).redirectErrorStream(true).start()
        val log = proc.inputStream.bufferedReader().readText()
        if (proc.waitFor() != 0) throw CliException("$tool failed:\n$log")
        val rootPath = tmp.canonicalFile.toPath()
        tmp.walkTopDown().forEach { f ->
            if (!f.canonicalFile.toPath().startsWith(rootPath)) throw CliException("archive tried to write outside the extraction folder: $f")
        }
        return walk(tmp, archive.name)
    }

    private fun which(tool: String): Boolean =
        (System.getenv("PATH") ?: "").split(File.pathSeparator).any { File(it, tool).canExecute() || File(it, "$tool.exe").canExecute() }
}
