package com.uce.formats.sunplus

import com.uce.core.engine.edit.AddToList
import com.uce.core.engine.edit.AddTransponder
import com.uce.core.engine.edit.DeleteTransponders
import com.uce.core.engine.edit.RemoveEmptyTransponders
import com.uce.core.engine.edit.SetServiceTransponder
import com.uce.core.engine.edit.UpdateSatellite
import com.uce.core.engine.edit.UpdateTransponder
import com.uce.core.engine.edit.DeleteServices
import com.uce.core.engine.edit.EditOperation
import com.uce.core.engine.edit.MoveEntries
import com.uce.core.engine.edit.RemoveEntries
import com.uce.core.engine.edit.RenameService
import com.uce.core.engine.edit.SetHidden
import com.uce.core.engine.edit.SetLocked
import com.uce.core.engine.export.ExportOutcome
import com.uce.core.engine.export.ExportPipeline
import com.uce.core.engine.format.FormatException
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.probe.FileProbe
import com.uce.core.model.AudioCodec
import com.uce.core.model.ListEntry
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteSetup
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Transponder
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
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
    private class ChSpec(val name: ByteArray, val tp: Int, val sid: Int, val vpid: Int, val vtype: Int, val audio: List<Pair<Int, Int>>, val flags: Int = 0, val fav: Int = 0)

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
        ChSpec(arabic, 0, 101, 0x101, 0x1B, listOf(0x102 to 0x03, 0x103 to 0x81), fav = 0x01),
        ChSpec("Sport HD".toByteArray(), 1, 202, 0x201, 0x24, listOf(0x202 to 0x0F), flags = 0x1000),
        ChSpec("قناة".toByteArray(Charsets.UTF_8), 2, 303, 0x301, 0x02, listOf(0x302 to 0x04), flags = 0x0800),
        // radio
        ChSpec("Radio Misr".toByteArray(), 0, 404, 0, 0, listOf(0x402 to 0x03), flags = 0x0200, fav = 0x85),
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
            b.u16(body, ch.tp); b.u16(body + 2, ch.sid); b.u16(body + 8, ch.flags or ch.fav)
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
            assertEquals(listOf(false, true, false, false, false), db.services.map { it.scrambledFlag }, "$l")
            assertEquals(listOf(false, false, true, false, false), db.services.map { it.locked }, "$l")
            assertEquals(listOf(false, false, false, true, false), db.services.map { it.hidden }, "$l")
            assertEquals(listOf(SunplusDb15Adapter.MAIN_TV, SunplusDb15Adapter.MAIN_RADIO) + (0 until 8).map { "fav:$it" }, db.lists.map { it.id })
            assertEquals(listOf(3, 2, 2, 0, 1, 0, 0, 0, 0, 1), db.lists.map { it.entries.size }, "$l")
            assertEquals(listOf("tv:0", "radio:0"), db.lists[2].entries.map { (it as ListEntry.ServiceRef).serviceId })
            assertEquals(l.externallyConfirmed, r.warnings.none { "no edited file" in it }, "$l")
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


    private fun edit(db: com.uce.core.model.ChannelDatabase, vararg ops: EditOperation) = ops.fold(db) { d, op -> op.applyTo(d) }

    @Test
    fun `an unchanged database is written back byte for byte in every layout`() {
        for (l in Db15.KNOWN_LAYOUTS) {
            val bytes = build(l)
            val b = bundle(bytes)
            val w = adapter.write(adapter.read(b).database, b)
            assertTrue(w.bundle.files.single().bytes().contentEquals(bytes), "$l")
            assertTrue(w.changedFiles.isEmpty(), "$l")
        }
    }

    @Test
    fun `channel edits are written and verified in every layout`() {
        for (l in Db15.KNOWN_LAYOUTS) {
            val bytes = build(l)
            val b = bundle(bytes)
            val db = adapter.read(b).database
            val edited = edit(
                db,
                RenameService("tv:2", "بي إن سبورت"),
                RenameService("radio:1", "Radio Two"),
                SetLocked(setOf("tv:0"), true),
                SetHidden(setOf("radio:0"), false),
                SetHidden(setOf("tv:2"), true),
                AddToList("fav:3", listOf("tv:2", "tv:0")), // added out of order: normalised to main-list order
                RemoveEntries("fav:7", setOf(0)),
                MoveEntries(SunplusDb15Adapter.MAIN_TV, listOf(2), 0),
                DeleteServices(setOf("tv:1")),
            )
            val outcome = ExportPipeline.export(adapter, edited, b)
            val v = assertIs<ExportOutcome.Verified>(outcome, "$l: $outcome")
            val out = adapter.read(v.write.bundle).database
            assertEquals(listOf("بي إن سبورت", "الجزيرة", "Radio Misr", "Radio Two"), out.services.map { it.name }, "$l")
            assertEquals(listOf(true, true, false, false), out.services.map { it.locked }, "$l") // tv:2 was already locked
            assertEquals(listOf(true, false, false, false), out.services.map { it.hidden }, "$l")
            assertEquals(listOf("tv:0", "tv:1"), out.lists.single { it.id == "fav:3" }.entries.map { (it as ListEntry.ServiceRef).serviceId }, "$l")
            assertTrue(out.lists.single { it.id == "fav:7" }.entries.isEmpty(), "$l")
            assertEquals(listOf("tv:1", "radio:0"), out.lists.single { it.id == "fav:0" }.entries.map { (it as ListEntry.ServiceRef).serviceId }, "$l")
            assertEquals(mapOf("tv:2" to "tv:0", "tv:0" to "tv:1"), v.write.idRemap, "$l")

            val written = v.write.bundle.files.single().bytes()
            val bb = ByteBuffer.wrap(written).order(ByteOrder.LITTLE_ENDIAN)
            assertEquals(2, bb.getInt(12)); assertEquals(2, bb.getInt(16))
            assertEquals(bytes.size - l.chSize, written.size)
            val tables = Db15.HEADER + l.satSize * sats.size + l.tpSize * tps.size
            assertTrue(written.copyOfRange(Db15.HEADER, tables).contentEquals(bytes.copyOfRange(Db15.HEADER, tables)), "satellites/transponders untouched ($l)")
            // Arabic is stored as 0x02 + ISO-8859-6; Latin keeps plain bytes.
            val radioTwo = tables + 3 * l.chSize + l.chNameOffset
            assertEquals('R'.code, written[radioTwo].toInt(), "a Latin name does not keep the UCS-2 marker ($l)")
            assertEquals(0x02, written[tables + l.chNameOffset].toInt(), "Arabic names use the ISO-8859-6 marker ($l)")
        }
    }

    @Test
    fun `a rename keeps the bytes after the name field`() {
        val l = Db15.KNOWN_LAYOUTS.first { it.family == Db15.Family.STANDARD && it.chSize == 92 }
        val bytes = build(l)
        val tables = Db15.HEADER + l.satSize * sats.size + l.tpSize * tps.size
        bytes[tables + 42] = 0x34; bytes[tables + 43] = 0x12 // channel number stored by some builds after a 40-byte name
        val b = bundle(bytes)
        val v = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, edit(adapter.read(b).database, RenameService("tv:0", "Al Jazeera")), b))
        val out = v.write.bundle.files.single().bytes()
        assertEquals(0x34, out[tables + 42].toInt()); assertEquals(0x12, out[tables + 43].toInt())
        assertEquals(0x02, out[tables + 2].toInt(), "an existing single-byte table marker is kept")
        assertEquals("Al Jazeera", String(out, tables + 3, 10, Charsets.US_ASCII))
        assertEquals(0, out[tables + 13].toInt())
        assertEquals(Db15.NAME_FLAG_EDITED, out[tables + l.chNameFlags].toInt() and Db15.NAME_FLAG_EDITED)
    }

    @Test
    fun `changes the format cannot store are refused`() {
        val l = Db15.KNOWN_LAYOUTS.first()
        val b = bundle(build(l))
        val db = adapter.read(b).database
        fun refused(d: com.uce.core.model.ChannelDatabase) = assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, d, b)).reason
        assertContains(refused(db.copy(satellites = db.satellites.reversed())), "reordered")
        assertContains(refused(db.copy(transponders = db.transponders.reversed())), "reordered")
        assertContains(refused(edit(db, UpdateTransponder(db.transponders[0].copy(tuning = (db.transponders[0].tuning as SatelliteTuning).copy(fec = com.uce.core.model.CodeRate.R3_4))))), "Only frequency")
        assertContains(refused(edit(db, RenameService("tv:0", "x".repeat(40)))), "too long")
        assertContains(refused(edit(db, RenameService("tv:0", "Канал"))), "cannot store")
        assertContains(refused(db.copy(lists = db.lists.filterNot { it.id == "fav:5" })), "removed")
        assertContains(refused(db.copy(lists = db.lists.map { if (it.id == "fav:0") it.copy(name = "Sport") else it })), "renamed")
        assertContains(refused(db.copy(services = db.services.map { if (it.id == "tv:0") it.copy(serviceId = 9) else it })), "Only name")
        assertContains(refused(edit(db, RemoveEntries(SunplusDb15Adapter.MAIN_TV, setOf(0)))), "Delete")
    }


    @Test
    fun `satellite name, position, LNB, DiSEqC and motor are written`() {
        val l = Db15.Layout(36, 36, 92)
        val bytes = build(l)
        val b = bundle(bytes)
        val db = adapter.read(b).database
        val nile = db.satellites[0]
        assertEquals(SatelliteSetup(9750, 10600, null, null), nile.setup)
        val edited = edit(
            db,
            UpdateSatellite(nile.copy(name = "النايل سات", position = OrbitalPosition(-80), setup = SatelliteSetup(5150, 5750, diseqcPort = 2, motorPosition = 5))),
            UpdateSatellite(db.satellites[1].copy(name = "Badr", position = OrbitalPosition(-30))),
        )
        val v = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, edited, b))
        val out = adapter.read(v.write.bundle).database
        assertEquals(edited.satellites, out.satellites)
        val rec = v.write.bundle.files.single().bytes().copyOfRange(Db15.HEADER, Db15.HEADER + 36)
        assertEquals(0x80 or 0x10, rec[0].toInt() and 0x90, "motor + west")
        assertEquals(4, rec[3].toInt(), "motor position is stored minus one")
        assertEquals(0x04, rec[1].toInt() and 0x04, "DiSEqC on")
        assertEquals(0x10, rec[2].toInt() and 0xF0, "port B")
        assertEquals(0x02, rec[4].toInt(), "Arabic satellite name marker")
        // Turning DiSEqC and the motor off again.
        val off = edit(out, UpdateSatellite(out.satellites[0].copy(setup = SatelliteSetup(5150, 5750))))
        val v2 = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, off, v.write.bundle))
        val rec2 = v2.write.bundle.files.single().bytes().copyOfRange(Db15.HEADER, Db15.HEADER + 36)
        assertEquals(0, rec2[0].toInt() and 0x80); assertEquals(0, rec2[1].toInt() and 0x04); assertEquals(0xF0, rec2[2].toInt() and 0xF0)

        // Layouts without the confirmed antenna bytes: name/position/LNB only.
        val l32 = Db15.Layout(32, 36, 92)
        val b32 = bundle(build(l32))
        val db32 = adapter.read(b32).database
        assertNull(db32.satellites[0].setup!!.diseqcPort)
        assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, edit(db32, UpdateSatellite(db32.satellites[0].copy(name = "Nile", setup = SatelliteSetup(9750, 10700)))), b32))
        val refused = assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, edit(db32, UpdateSatellite(db32.satellites[0].copy(setup = SatelliteSetup(9750, 10600, diseqcPort = 1)))), b32))
        assertContains(refused.reason, "not mapped")
    }

    @Test
    fun `transponders are edited, added and deleted with channel references remapped`() {
        for (l in Db15.KNOWN_LAYOUTS) {
            val b = bundle(build(l))
            val db = adapter.read(b).database
            val tp1 = db.transponders[1]
            val newTp = Transponder(AddTransponder.newId(db), "sat:1", null, null, SatelliteTuning(11_111_000, 22_000_000, Polarization.HORIZONTAL))
            val ops = mutableListOf<EditOperation>(
                UpdateTransponder(tp1.copy(satelliteId = "sat:1", tuning = (tp1.tuning as SatelliteTuning).copy(frequencyKHz = 12_150_000, polarization = Polarization.HORIZONTAL))),
                DeleteTransponders(setOf("tp:0")), // deletes tv:0 and radio:0 with it
            )
            if (l.externallyConfirmed) ops += listOf(AddTransponder(newTp), SetServiceTransponder(setOf("tv:2"), newTp.id))
            val edited = edit(db, *ops.toTypedArray())
            assertEquals(3, edited.services.size)
            val outcome = ExportPipeline.export(adapter, edited, b)
            val v = assertIs<ExportOutcome.Verified>(outcome, "$l: $outcome")
            val out = adapter.read(v.write.bundle).database
            val t = out.transponders.map { it.tuning as SatelliteTuning }
            if (l.externallyConfirmed) {
                assertEquals(listOf(12_150_000, 11_996_000, 11_111_000), t.map { it.frequencyKHz }, "$l")
                assertEquals(listOf("tp:0", "tp:2", "tp:1"), out.services.map { it.transponderId }, "$l")
                assertEquals(listOf("tp:1" to "tp:0", "tp:2" to "tp:1", newTp.id to "tp:2"), v.write.idRemap.filterKeys { it.startsWith("tp") || it.startsWith("new") }.toList().sortedBy { it.second })
            } else {
                assertEquals(listOf(12_150_000, 11_996_000), t.map { it.frequencyKHz }, "$l")
                assertEquals(listOf("tp:0", "tp:1", "tp:1"), out.services.map { it.transponderId }, "$l")
                val refused = assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, edit(db, AddTransponder(newTp)), b))
                assertContains(refused.reason, "Adding transponders")
            }
            assertEquals(listOf("sat:1", "sat:1"), out.transponders.take(2).map { it.satelliteId }, "$l")
            assertEquals(Polarization.HORIZONTAL, t[0].polarization)
            assertEquals(t.size, ByteBuffer.wrap(v.write.bundle.files.single().bytes()).order(ByteOrder.LITTLE_ENDIAN).getInt(8))

            // Removing empty transponders: tp:0 only carries channels that are deleted first.
            val cleaned = edit(db, DeleteServices(setOf("tv:0", "radio:0")), RemoveEmptyTransponders)
            assertEquals(listOf("tp:1", "tp:2"), cleaned.transponders.map { it.id })
            assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, cleaned, b), "$l")
        }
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
