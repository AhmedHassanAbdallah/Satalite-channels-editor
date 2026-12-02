package com.uce.core.engine.util

import java.security.MessageDigest
import java.util.zip.CRC32

object Hashing {
    fun sha256Hex(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).toHex()

    fun crc32(bytes: ByteArray, from: Int = 0, to: Int = bytes.size): Long =
        CRC32().apply { update(bytes, from, to - from) }.value

    fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it.toInt() and 0xFF) }

    fun hexDump(bytes: ByteArray, offset: Int = 0, length: Int = 64): String {
        val end = minOf(bytes.size, offset + length)
        val sb = StringBuilder()
        var row = offset
        while (row < end) {
            sb.append("%08x  ".format(row))
            val rowEnd = minOf(end, row + 16)
            for (i in row until row + 16) {
                if (i < rowEnd) sb.append("%02x ".format(bytes[i].toInt() and 0xFF)) else sb.append("   ")
                if (i == row + 7) sb.append(' ')
            }
            sb.append(" |")
            for (i in row until rowEnd) {
                val c = bytes[i].toInt() and 0xFF
                sb.append(if (c in 0x20..0x7E) c.toChar() else '.')
            }
            sb.append("|\n")
            row += 16
        }
        return sb.toString()
    }
}
