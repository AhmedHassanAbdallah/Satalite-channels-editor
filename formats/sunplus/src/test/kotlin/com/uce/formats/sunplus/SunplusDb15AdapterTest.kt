package com.uce.formats.sunplus

import com.uce.core.engine.format.FormatException
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.probe.FileProbe
import com.uce.core.model.AudioCodec
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteTuning
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Synthetic db15 files in every record layout the adapter accepts. Field positions follow the analysis of
 * the real sample archive (docs/formats/sunplus-db15.md); the real files are checked by PrivateSamplesTest.
 */
class SunplusDb15AdapterTest {
    private val adapter = SunplusDb15Adapter()

    private class SatSpec(val name: ByteArray, val tenths: Int, val west: Boolean, val lof: Pair<Int, Int> = 9750 to 10600)
    private class TpSpec(val freq: Int, val sr: Int, val sat: Int, val horizontal: Boolean)
    private class ChSpec(val name: ByteArray, val tp: Int, val sid: Int, val vpid: Int, val vtype: Int, val audio: List<Pair<Int, Int>>, val flags: Int = 0)

    private val arabic = byteArrayOf(0x02) + byteArrayOf(0xC7.toByte(), 0xE4.toByte(), 0xCC.toByte(), 0xD2.toByte(), 0xEA.toByte(), 0xD1.toByte(), 0xC9.toByte()) // "الجزيرة" in ISO-8859-6

    private val sats = listOf(
        SatSpec("Nilesat".toByteArray(), 70, west = true),
        SatSpec("Badr 26".toByteArray(), 260, west = false),
    )
    private val tps = listOf(
        TpSpec(11747, 27500, 0, horizontal = true),
        TpSpec(12149, 27500, 0, horizontal = false),
        TpSpec(11996, 27500, 1, horizontal = true),
    )
    private val channels = listOf(
        ChSpec(arabic, 0, 101, 0x101, 0x1B, listOf(0x102 to 0x03, 0x103 to 0x81)),
        ChSpec("Sport HD".toByteArray(), 1, 202, 0x201, 0x24, listOf(0x202 to 0x0F), flags = 0x1000),
        ChSpec("قناة".toByteArray(Charsets.UTF_8), 2, 303, 0x301, 0x02, listOf(0x302 to 0x04)),
        // radio
        ChSpec("Radio Misr".toByteArray(), 0, 404, 0, 0, listOf(0x402 to 0x03)),
        ChSpec(byteArrayOf(0x11) + "Ünï".toByteArray(Charsets.UTF_16BE), 2, 505, 0, 0, listOf(0x502 to 0x11)),
    )
    private val tvCount = 3

    private fun ByteBuffer.u16(o: Int, v: Int) = putShort(o, v.toShort())

    private fun build(l: Db15.Layout, satList: List<SatSpec> = sats): ByteArray {
        val size = Db15.HEADER + l.satSize * satList.size + l.tpSize * tps.size + l.chSize * channels.size
        val b = ByteBuffer.allocate(size).order(ByteOrder.LITTLE_ENDIAN)
        b.put(0, Db15.MAGIC)
        b.u16(4, if (l.family == Db15.Family.COMBO && l.chSize == 148) 0x0053 else 0x0153)
        b.putInt(8, tps.size); b.putInt(12, tvCount); b.putInt(16, channels.size - tvCount); b.putInt(20, satList.size)
        var o = Db15.HEADER
        for (s in satList) {
            b.put(o, (if (s.west) 0x1E else 0x0E).toByte())
            b.put(o + l.satNameOffset, s.name)
            b.u16(o + l.satPosOffset, s.tenths); b.u16(o + l.satPosOffset + 4, s.lof.first); b.u16(o + l.satPosOffset + 6, s.lof.second)
            o += l.satSize
        }
        tps.forEachIndexed { i, t ->
            if (l.tpHasName) b.put(o, "TP$i".toByteArray())
            val c = o + l.tpCoreOffset
            b.u16(c + l.tpFreq, t.freq); b.u16(c + l.tpSymbolRate, t.sr); b.u16(c + l.tpSat, t.sat); b.u16(c + l.tpId, i)
            b.put(c + l.tpPol, (if (t.horizontal) 1 else 0).toByte())
            o += l.tpSize
        }
        channels.forEachIndexed { k, ch ->
            b.put(o + l.chFlagOffset, 0x41)
            b.put(o + l.chKindOffset, (if (k < tvCount) 1 else 2).toByte())
            b.put(o + l.chNameOffset, ch.name.copyOf(minOf(ch.name.size, l.chNameLength)))
            val body = o + l.chBody
            b.u16(body, ch.tp); b.u16(body + 2, ch.sid); b.u16(body + 8, ch.flags)
            b.u16(body + 12, ch.vpid); b.putInt(body + 16, ch.vtype)
            ch.audio.forEachIndexed { i, (pid, type) -> b.u16(body + 20 + 8 * i, pid); b.putInt(body + 24 + 8 * i, type) }
            b.u16(body + 36, ch.vpid.takeIf { it != 0 } ?: ch.audio.first().first); b.u16(body + 38, 0x1000 + k)
            o += l.chSize
        }
        return b.array()
    }

    private fun bundle(bytes: ByteArray) = SourceBundle.single("channels.bin", bytes)
    private fun probes(b: SourceBundle) = b.files.associate { it.path to FileProbe.analyze(it) }

    @Test
    fun `every accepted layout is detected and read with all fields`() {
        for (l in Db15.KNOWN_LAYOUTS) {
            val b = bundle(build(l))
            val d = assertNotNull(adapter.detect(b, probes(b)), "$l")
            assertEquals(100, d.confidence, "$l")
            val r = adapter.read(b)
            val db = r.database
            assertEquals(l.toString(), db.extras["db15.layout"], "layout chosen for $l")

            assertEquals(listOf("Nilesat", "Badr 26"), db.satellites.map { it.name }, "$l")
            assertEquals(listOf(OrbitalPosition(-70), OrbitalPosition(260)), db.satellites.map { it.position }, "$l")

            val t = db.transponders.map { it.tuning as SatelliteTuning }
            assertEquals(listOf(11_747_000, 12_149_000, 11_996_000), t.map { it.frequencyKHz }, "$l")
            assertEquals(listOf(27_500_000, 27_500_000, 27_500_000), t.map { it.symbolRate }, "$l")
            assertEquals(listOf(Polarization.HORIZONTAL, Polarization.VERTICAL, Polarization.HORIZONTAL), t.map { it.polarization }, "$l")
            assertEquals(listOf("sat:0", "sat:0", "sat:1"), db.transponders.map { it.satelliteId }, "$l")

            assertEquals(listOf("tv:0", "tv:1", "tv:2", "radio:0", "radio:1"), db.services.map { it.id }, "$l")
            assertEquals(listOf("الجزيرة", "Sport HD", "قناة", "Radio Misr", "Ünï"), db.services.map { it.name }, "$l")
            assertEquals(listOf(101, 202, 303, 404, 505), db.services.map { it.serviceId }, "$l")
            assertEquals(listOf("tp:0", "tp:1", "tp:2", "tp:0", "tp:2"), db.services.map { it.transponderId }, "$l")
            assertEquals(listOf(1, 1, 1, 2, 2), db.services.map { it.serviceType }, "$l")
            val first = db.services[0]
            assertEquals(0x101, first.pids.video)
            assertEquals(0x1B, first.pids.videoType)
            assertEquals(listOf(AudioCodec.MPEG, AudioCodec.AC3), first.pids.audio.map { it.codec })
            assertEquals(0x1000, first.pids.pmt)
            assertEquals(AudioCodec.AAC, db.services[1].pids.audio.single().codec)
            assertNull(db.services[3].pids.video)
            assertEquals(AudioCodec.HEAAC, db.services[4].pids.audio.single().codec)
            if (l.family == Db15.Family.STANDARD) {
                assertEquals(listOf(false, true, false, false, false), db.services.map { it.scrambledFlag }, "$l")
            } else {
                assertTrue(db.services.all { it.scrambledFlag == null }, "scrambled flag is unknown for combo files ($l)")
            }
            assertEquals(listOf(3, 2), db.lists.map { it.entries.size })
            assertTrue(r.warnings.any { "Read-only" in it })
        }
    }

    @Test
    fun `entries in the satellite table that are not satellites are left out`() {
        val l = Db15.KNOWN_LAYOUTS.first { it.family == Db15.Family.COMBO }
        val withCountries = listOf(SatSpec("Germany".toByteArray(), 0, false, 0 to 0), SatSpec("Egypt".toByteArray(), 0, false, 0 to 0)) + sats
        // Shift the transponders' satellite indexes past the two country entries.
        val shifted = build(l, withCountries).also { bytes ->
            val bb = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            val base = Db15.HEADER + l.satSize * withCountries.size
            tps.forEachIndexed { i, t -> bb.u16(base + l.tpSize * i + l.tpCoreOffset + l.tpSat, t.sat + 2) }
        }
        val r = adapter.read(bundle(shifted))
        assertEquals(listOf("Nilesat", "Badr 26"), r.database.satellites.map { it.name })
        assertEquals(listOf("sat:2", "sat:2", "sat:3"), r.database.transponders.map { it.satelliteId })
        assertTrue(r.warnings.any { "Germany" in it })
    }

    @Test
    fun `unknown record layouts are reported instead of misread`() {
        val l = Db15.Layout(32, 36, 120)
        val b = bundle(build(Db15.Layout(32, 36, 120)))
        val d = assertNotNull(adapter.detect(b, probes(b)))
        assertTrue(d.confidence < 100, "an unknown layout must not get full confidence ($l)")
        val e = assertFailsWith<FormatException> { adapter.read(b) }
        assertContains(e.message!!, "not been analysed")
    }

    @Test
    fun `files that are not db15 are not detected and broken headers are rejected`() {
        val other = bundle("db14 not a database".toByteArray())
        assertNull(adapter.detect(other, probes(other)))
        val broken = Db15.MAGIC + ByteArray(20) { 0x7F }
        assertFailsWith<FormatException> { adapter.read(bundle(broken)) }
    }

    @Test
    fun `dvb text decoding`() {
        assertEquals(DvbText.Decoded("الجزيرة", "ISO-8859-6"), DvbText.decode(arabic))
        assertEquals("الجزيرة", DvbText.decode(byteArrayOf(0x10, 0x00, 0x06) + arabic.copyOfRange(1, arabic.size)).text)
        assertEquals("قناة", DvbText.decode(byteArrayOf(0x15) + "قناة".toByteArray()).text)
        assertEquals(DvbText.Decoded("قناة", "UTF-8"), DvbText.decode("قناة".toByteArray()))
        // A fixed-size field can cut the last UTF-8 character in half.
        val cut = "قناة".toByteArray().let { it.copyOf(it.size - 1) }
        assertEquals("قنا", DvbText.decode(cut).text)
        assertEquals("Ünï", DvbText.decode(byteArrayOf(0x11) + "Ünï".toByteArray(Charsets.UTF_16BE)).text)
        assertEquals("Café", DvbText.decode(byteArrayOf(0x43, 0x61, 0x66, 0xE9.toByte())).text) // not UTF-8 → Latin-1
        assertEquals("News 24", DvbText.decode(byteArrayOf(0x86.toByte()) + "News".toByteArray() + byteArrayOf(0x8A.toByte()) + "24".toByteArray() + byteArrayOf(0x87.toByte())).text.trim().replace("  ", " "))
        assertEquals("", DvbText.decode(ByteArray(0)).text)
    }
}
