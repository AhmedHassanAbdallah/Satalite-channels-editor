package com.uce.formats.sunplus

import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * DVB SI text (ETSI EN 300 468, Annex A): an optional leading byte selects the character table —
 * 0x01–0x0B = ISO/IEC 8859-5…15, 0x10 0x00 nn = ISO/IEC 8859-nn, 0x11 = UCS-2, 0x15 = UTF-8.
 * Receivers that copy names straight from the broadcast store them this way (e.g. 0x02 = Arabic 8859-6).
 * Text without a selector is read as UTF-8 when it is valid UTF-8, otherwise as ISO-8859-1.
 */
object DvbText {
    private fun charset(name: String): Charset? = runCatching { Charset.forName(name) }.getOrNull()

    private val singleByte: Map<Int, String> = mapOf(
        0x01 to "ISO-8859-5", 0x02 to "ISO-8859-6", 0x03 to "ISO-8859-7", 0x04 to "ISO-8859-8",
        0x05 to "ISO-8859-9", 0x06 to "ISO-8859-10", 0x07 to "ISO-8859-11", 0x09 to "ISO-8859-13",
        0x0A to "ISO-8859-14", 0x0B to "ISO-8859-15",
    )

    data class Decoded(val text: String, val encoding: String)

    /** Decodes [bytes] (already cut at the terminating NUL). Never throws. */
    fun decode(bytes: ByteArray): Decoded {
        if (bytes.isEmpty()) return Decoded("", "empty")
        val first = bytes[0].toInt() and 0xFF
        return when {
            first in singleByte -> single(bytes.copyOfRange(1, bytes.size), singleByte.getValue(first))
            first == 0x10 && bytes.size >= 3 -> single(bytes.copyOfRange(3, bytes.size), "ISO-8859-${bytes[2].toInt() and 0xFF}")
            first == 0x11 -> Decoded(String(bytes, 1, bytes.size - 1, Charsets.UTF_16BE).clean(), "UCS-2")
            first == 0x15 -> Decoded(lenientUtf8(bytes.copyOfRange(1, bytes.size)).clean(), "UTF-8")
            first == 0x1F && bytes.size >= 2 -> Decoded(String(bytes, 2, bytes.size - 2, Charsets.ISO_8859_1).clean(), "encoding_type_id")
            first < 0x20 -> Decoded(String(bytes, 1, bytes.size - 1, Charsets.ISO_8859_1).clean(), "table 0x%02X".format(first))
            else -> strictUtf8(bytes)?.let { Decoded(it.clean(), if (bytes.any { b -> b < 0 }) "UTF-8" else "ASCII") }
                ?: Decoded(String(bytes, Charsets.ISO_8859_1).clean(), "ISO-8859-1")
        }
    }

    private fun single(bytes: ByteArray, name: String): Decoded {
        val cs = charset(name) ?: return Decoded(String(bytes, Charsets.ISO_8859_1).clean(), "$name (unavailable, shown as Latin-1)")
        return Decoded(String(bytes, cs).clean(), name)
    }

    private fun strictUtf8(bytes: ByteArray): String? = try {
        Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString()
    } catch (_: CharacterCodingException) {
        // Fixed-size name fields can cut the last multi-byte character: accept a truncated tail.
        val cut = (1..3).firstNotNullOfOrNull { n -> if (bytes.size > n) strictOrNull(bytes.copyOfRange(0, bytes.size - n)) else null }
        cut
    }

    private fun strictOrNull(bytes: ByteArray): String? = try {
        Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString().takeIf { bytes.any { b -> b < 0 } }
    } catch (_: CharacterCodingException) {
        null
    }

    private fun lenientUtf8(bytes: ByteArray) = String(bytes, Charsets.UTF_8)

    /** Removes DVB control codes (0x80–0x9F: emphasis on/off, CR/LF) and other control characters. */
    private fun String.clean(): String = buildString(length) {
        for (c in this@clean) {
            when {
                c == '\u008A' -> append(' ')
                c.code in 0x80..0x9F || c.code < 0x20 -> {}
                else -> append(c)
            }
        }
    }
}
