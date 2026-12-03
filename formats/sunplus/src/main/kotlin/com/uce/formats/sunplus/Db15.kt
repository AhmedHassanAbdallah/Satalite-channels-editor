package com.uce.formats.sunplus

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * "db15" channel databases written by Sunplus-based receivers (folders in the reference archive:
 * Vanilla HSP V1–V3, Sun Plus Dakki, Multistream 1–3, NET-1TN-LED, BlueMenu, Royal 999 / Star Net X5 …).
 *
 * Layout, little-endian, established from 124 sample files (see docs/formats/sunplus-db15.md):
 *
 *   0x00  "db15" + u16 variant (0x0153 / 0x0053) + u16 0
 *   0x08  u32 transponders, u32 TV channels, u32 radio channels, u32 satellites
 *   0x18  satellites   × satSize   (32 or 36 bytes)
 *         transponders × tpSize    (16, 20, 32, 36 or 52 bytes)
 *         channels     × chSize    (88–112 or 148 bytes), TV first, then radio
 *
 * Two record families exist:
 *  - STANDARD: channel = [flag][kind][42-byte name][body], transponder core = freq, SR, sat, id, pol.
 *  - COMBO (Combo 4M/8M/16M Multistream, Combo2517): channel = [40- or 80-byte name][flag][kind][u16 number][body],
 *    transponder core = id, ?, ?, pol, freq, SR, sat. The channel body (transponder, SID, PIDs) is the same.
 *
 * Record sizes differ between firmware builds and are not stored in the file; they are solved from the
 * file size and then validated against the content. Only the size combinations seen in real files are
 * accepted, so an unknown build is reported instead of being misread.
 */
internal object Db15 {
    val MAGIC = byteArrayOf(0x64, 0x62, 0x31, 0x35) // "db15"
    const val HEADER = 24
    const val NAME_FIELD = 44
    const val FLAG_SKIP = 0x02
    const val FLAG_LOCK = 0x08
    const val FLAG_SCRAMBLED = 0x10
    const val NAME_FLAG_EDITED = 0x20
    const val FAVORITE_GROUPS = 8

    enum class Family { STANDARD, COMBO }

    data class Layout(val satSize: Int, val tpSize: Int, val chSize: Int, val family: Family = Family.STANDARD) {
        val satNameOffset = 4
        val satPosOffset = satSize - 12

        /** Start of the transponder fields after the optional 16-byte name. */
        val tpCoreOffset = when (family) {
            Family.STANDARD -> when (tpSize) { 36, 32 -> 16; 20 -> 4; else -> 0 }
            Family.COMBO -> tpSize - 36
        }
        val tpHasName = tpCoreOffset == 16
        val tpFreq = if (family == Family.STANDARD) 0 else 4
        val tpSymbolRate = if (family == Family.STANDARD) 2 else 8
        val tpSat = if (family == Family.STANDARD) 4 else 10
        val tpId = if (family == Family.STANDARD) 6 else 0
        val tpPol = if (family == Family.STANDARD) 8 else 3

        /** Offset of the channel body (transponder index, SID, PIDs …), identical in both families. */
        val chBody = if (family == Family.COMBO && chSize >= 148) 84 else NAME_FIELD
        val chNameOffset = if (family == Family.STANDARD) 2 else 0
        val chNameLength = if (family == Family.STANDARD) NAME_FIELD - 2 else chBody - 4
        val chFlagOffset = if (family == Family.STANDARD) 0 else chNameLength
        val chKindOffset = chFlagOffset + 1

        /** Body offsets (same in every layout): favourite mask, flags (lock 0x08, skip 0x02, scrambled 0x10). */
        val chFavMask = chBody + 8
        val chFlags = chBody + 9
        val chNameFlags = chBody + 10

        /**
         * The "Daki" builds (sat 36 / tp 36 / channel 92 or 104) are the ones the SatPro web editor writes; its exports
         * were used to confirm the field map. Other layouts use the same body fields but have no external confirmation.
         */
        val externallyConfirmed = family == Family.STANDARD && satSize == 36 && tpSize == 36 && (chSize == 92 || chSize == 104)

        override fun toString() = "${if (family == Family.COMBO) "combo, " else ""}sat $satSize / tp $tpSize / channel $chSize bytes"
    }

    /** Combinations observed in the analysed samples. */
    val KNOWN_LAYOUTS: List<Layout> = buildList {
        for (s in listOf(36, 32)) for (t in listOf(36, 32, 20, 16)) for (c in listOf(92, 88, 96, 100, 104)) add(Layout(s, t, c))
        add(Layout(32, 52, 108, Family.COMBO)) // Combo 4M
        add(Layout(32, 52, 112, Family.COMBO)) // Combo 8M
        add(Layout(32, 36, 112, Family.COMBO)) // Combo 16M Multistream
        add(Layout(36, 52, 148, Family.COMBO)) // Combo2517 (Star Net Karaoke HSP)
    }

    data class Header(val variant: Int, val transponders: Int, val tv: Int, val radio: Int, val satellites: Int) {
        val channels get() = tv + radio
    }

    class Sat(val index: Int, val raw: ByteArray, val name: DvbText.Decoded, val west: Boolean, val tenths: Int, val lofLow: Int, val lofHigh: Int)
    class Tp(val index: Int, val raw: ByteArray, val name: DvbText.Decoded?, val freqMHz: Int, val symbolRateKs: Int, val satIndex: Int, val tpId: Int, val horizontal: Boolean, val systemByte: Int)
    class Ch(
        val index: Int,
        val raw: ByteArray,
        val flag: Int,
        val kind: Int,
        val nameBytes: ByteArray,
        val name: DvbText.Decoded,
        val tpIndex: Int,
        val sid: Int,
        val flags8: Int,
        val flags10: Int,
        val videoPid: Int,
        val videoType: Int,
        val audio: List<Pair<Int, Int>>,
        val pcr: Int,
        val pmt: Int,
    )

    class Parsed(val header: Header, val layout: Layout, val sats: List<Sat>, val tps: List<Tp>, val channels: List<Ch>)

    fun isDb15(head: ByteArray) = head.size >= 4 && MAGIC.indices.all { head[it] == MAGIC[it] }

    private fun le(b: ByteArray) = ByteBuffer.wrap(b).order(ByteOrder.LITTLE_ENDIAN)
    private fun u16(b: ByteArray, o: Int) = (b[o].toInt() and 0xFF) or ((b[o + 1].toInt() and 0xFF) shl 8)

    fun header(b: ByteArray): Header? {
        if (b.size < HEADER || !isDb15(b)) return null
        val bb = le(b)
        val h = Header(u16(b, 4), bb.getInt(8), bb.getInt(12), bb.getInt(16), bb.getInt(20))
        val sane = h.transponders in 0..20_000 && h.tv in 0..50_000 && h.radio in 0..50_000 && h.satellites in 0..1_000
        return h.takeIf { sane }
    }

    data class Candidate(val layout: Layout, val score: Double)

    /** All known layouts whose sizes add up exactly to the file size, scored by content plausibility (0..1). */
    fun candidates(b: ByteArray, h: Header): List<Candidate> = KNOWN_LAYOUTS.mapNotNull { l ->
        val total = HEADER.toLong() + l.satSize.toLong() * h.satellites + l.tpSize.toLong() * h.transponders + l.chSize.toLong() * h.channels
        if (total != b.size.toLong()) return@mapNotNull null
        Candidate(l, score(b, h, l))
    }.sortedByDescending { it.score }

    private fun score(b: ByteArray, h: Header, l: Layout): Double {
        var ok = 0
        var n = 0
        val tpBase = HEADER + l.satSize * h.satellites
        for (i in 0 until h.transponders) {
            val o = tpBase + l.tpSize * i + l.tpCoreOffset
            val f = u16(b, o + l.tpFreq)
            n++
            if ((f in 10_000..13_000 || f in 3_000..4_300) && u16(b, o + l.tpSat) < maxOf(h.satellites, 1)) ok++
        }
        val chBase = tpBase + l.tpSize * h.transponders
        for (k in 0 until h.channels) {
            val o = chBase + l.chSize * k
            n++
            val kind = b[o + l.chKindOffset].toInt() and 0xFF
            val expected = if (k < h.tv) 1 else 2
            if (kind == expected && u16(b, o + l.chBody) < maxOf(h.transponders, 1)) ok++
        }
        return if (n == 0) 0.0 else ok.toDouble() / n
    }

    fun parse(b: ByteArray, h: Header, l: Layout): Parsed {
        val sats = (0 until h.satellites).map { i ->
            val o = HEADER + l.satSize * i
            val r = b.copyOfRange(o, o + l.satSize)
            Sat(i, r, DvbText.decode(cstr(r, l.satNameOffset, 16)), (r[0].toInt() and 0x10) != 0, u16(r, l.satPosOffset), u16(r, l.satPosOffset + 4), u16(r, l.satPosOffset + 6))
        }
        val tpBase = HEADER + l.satSize * h.satellites
        val tps = (0 until h.transponders).map { i ->
            val o = tpBase + l.tpSize * i
            val r = b.copyOfRange(o, o + l.tpSize)
            val c = l.tpCoreOffset
            Tp(
                i, r, if (l.tpHasName) DvbText.decode(cstr(r, 0, 16)) else null,
                u16(r, c + l.tpFreq), u16(r, c + l.tpSymbolRate), u16(r, c + l.tpSat), u16(r, c + l.tpId),
                (r[c + l.tpPol].toInt() and 0xFF) == 1, if (l.family == Family.STANDARD) r[c + 11].toInt() and 0xFF else -1,
            )
        }
        val chBase = tpBase + l.tpSize * h.transponders
        val chs = (0 until h.channels).map { k ->
            val o = chBase + l.chSize * k
            val r = b.copyOfRange(o, o + l.chSize)
            val nameBytes = nameBytes(r, l.chNameOffset, l.chNameLength)
            val body = l.chBody
            fun pid(off: Int) = u16(r, body + off).takeIf { it in 1..0x1FFE }
            val audio = listOf(20, 28).mapNotNull { off ->
                val p = pid(off) ?: return@mapNotNull null
                p to le(r).getInt(body + off + 4)
            }
            Ch(
                k, r, r[l.chFlagOffset].toInt() and 0xFF, r[l.chKindOffset].toInt() and 0xFF, nameBytes, DvbText.decode(nameBytes),
                u16(r, body), u16(r, body + 2), u16(r, body + 8), u16(r, body + 10),
                pid(12) ?: 0, le(r).getInt(body + 16), audio, pid(36) ?: 0, pid(38) ?: 0,
            )
        }
        return Parsed(h, l, sats, tps, chs)
    }

    /** Channel name bytes: [length] bytes from [start], up to the terminator (two NULs for UCS-2 text). */
    private fun nameBytes(r: ByteArray, start: Int, length: Int): ByteArray {
        val end = start + length
        if ((r[start].toInt() and 0xFF) == 0x11) {
            var e = start + 1
            while (e + 1 < end && !(r[e].toInt() == 0 && r[e + 1].toInt() == 0)) e += 2
            return r.copyOfRange(start, minOf(e, end))
        }
        return cstr(r, start, length)
    }

    private fun cstr(r: ByteArray, off: Int, max: Int): ByteArray {
        var e = off
        while (e < off + max && e < r.size && r[e].toInt() != 0) e++
        return r.copyOfRange(off, e)
    }
}
