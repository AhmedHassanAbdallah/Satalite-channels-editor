package com.uce.core.engine.probe

/** What a byte signature tells us about a file. A container hit is NOT a channel-format identification. */
enum class SignatureCategory { ARCHIVE, DATABASE, TEXT_MARKUP, CHANNEL_TEXT, IMAGE, EXECUTABLE, COMPRESSED }

data class SignatureHit(val id: String, val label: String, val offset: Int, val category: SignatureCategory)

internal data class Signature(
    val id: String,
    val label: String,
    val category: SignatureCategory,
    val offset: Int,
    val bytes: ByteArray,
)

/** Well-known, publicly documented magic numbers. Used only as evidence, never as a verdict on its own. */
object Signatures {
    private fun ascii(s: String) = s.toByteArray(Charsets.ISO_8859_1)
    private fun hex(vararg b: Int) = ByteArray(b.size) { b[it].toByte() }

    internal val all: List<Signature> = listOf(
        Signature("zip", "ZIP archive", SignatureCategory.ARCHIVE, 0, hex(0x50, 0x4B, 0x03, 0x04)),
        Signature("zip-empty", "ZIP archive (empty)", SignatureCategory.ARCHIVE, 0, hex(0x50, 0x4B, 0x05, 0x06)),
        Signature("rar5", "RAR 5 archive", SignatureCategory.ARCHIVE, 0, ascii("Rar!\u001A\u0007\u0001\u0000")),
        Signature("rar4", "RAR 4 archive", SignatureCategory.ARCHIVE, 0, ascii("Rar!\u001A\u0007\u0000")),
        Signature("7z", "7-Zip archive", SignatureCategory.ARCHIVE, 0, hex(0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C)),
        Signature("tar", "TAR archive", SignatureCategory.ARCHIVE, 257, ascii("ustar")),
        Signature("gzip", "GZIP stream", SignatureCategory.COMPRESSED, 0, hex(0x1F, 0x8B)),
        Signature("bzip2", "BZIP2 stream", SignatureCategory.COMPRESSED, 0, ascii("BZh")),
        Signature("xz", "XZ stream", SignatureCategory.COMPRESSED, 0, hex(0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00)),
        Signature("lzma-alone", "LZMA (alone) stream?", SignatureCategory.COMPRESSED, 0, hex(0x5D, 0x00, 0x00)),
        Signature("sqlite3", "SQLite 3 database", SignatureCategory.DATABASE, 0, ascii("SQLite format 3\u0000")),
        Signature("xml", "XML document", SignatureCategory.TEXT_MARKUP, 0, ascii("<?xml")),
        Signature("xml-bom", "XML document (UTF-8 BOM)", SignatureCategory.TEXT_MARKUP, 0, hex(0xEF, 0xBB, 0xBF, 0x3C, 0x3F, 0x78, 0x6D, 0x6C)),
        Signature("enigma2-lamedb", "Enigma2 lamedb header", SignatureCategory.CHANNEL_TEXT, 0, ascii("eDVB services /")),
        Signature("enigma2-bouquet", "Enigma2 bouquet (#NAME)", SignatureCategory.CHANNEL_TEXT, 0, ascii("#NAME ")),
        Signature("m3u", "M3U playlist", SignatureCategory.CHANNEL_TEXT, 0, ascii("#EXTM3U")),
        Signature("jpeg", "JPEG image", SignatureCategory.IMAGE, 0, hex(0xFF, 0xD8, 0xFF)),
        Signature("png", "PNG image", SignatureCategory.IMAGE, 0, hex(0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)),
        Signature("bmp", "BMP image", SignatureCategory.IMAGE, 0, ascii("BM")),
        Signature("elf", "ELF executable (never executed)", SignatureCategory.EXECUTABLE, 0, hex(0x7F, 0x45, 0x4C, 0x46)),
        Signature("pe", "Windows executable (never executed)", SignatureCategory.EXECUTABLE, 0, ascii("MZ")),
        Signature("uimage", "U-Boot uImage header", SignatureCategory.EXECUTABLE, 0, hex(0x27, 0x05, 0x19, 0x56)),
    )

    fun scan(bytes: ByteArray): List<SignatureHit> = all.filter { sig ->
        sig.offset + sig.bytes.size <= bytes.size &&
            sig.bytes.indices.all { bytes[sig.offset + it] == sig.bytes[it] }
    }.filterNot { sig ->
        // "BM" and "MZ" are only two bytes; avoid reporting them for obviously textual data.
        (sig.id == "bmp" || sig.id == "pe") && bytes.size < 64
    }.map { SignatureHit(it.id, it.label, it.offset, it.category) }
        .let { hits -> if (hits.any { it.id == "zip" || it.id == "rar5" }) hits.filterNot { it.id == "rar4" } else hits }
}
