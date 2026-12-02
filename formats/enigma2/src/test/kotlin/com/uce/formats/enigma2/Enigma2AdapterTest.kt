package com.uce.formats.enigma2

import com.uce.core.engine.edit.EditSession
import com.uce.core.engine.edit.DeleteServices
import com.uce.core.engine.edit.MoveEntries
import com.uce.core.engine.edit.RenameService
import com.uce.core.engine.edit.SetHidden
import com.uce.core.engine.export.ExportOutcome
import com.uce.core.engine.export.ExportPipeline
import com.uce.core.engine.format.FormatException
import com.uce.core.engine.io.ArchiveReader
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.SourceFile
import com.uce.core.engine.probe.FileProbe
import com.uce.core.model.CableTuning
import com.uce.core.model.ChannelList
import com.uce.core.model.CodeRate
import com.uce.core.model.DeliverySystem
import com.uce.core.model.ListContent
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.core.model.Modulation
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.TerrestrialTuning
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class Enigma2AdapterTest {
    private val adapter = Enigma2Adapter.LAMEDB_V4

    private fun fixture(dir: String, prefix: String = ""): SourceBundle {
        val root = File(javaClass.getResource("/enigma2/$dir")!!.toURI())
        return SourceBundle(root.listFiles()!!.filter { it.isFile }.map { SourceFile(prefix + it.name, it.readBytes()) }, dir)
    }

    private fun probes(b: SourceBundle) = b.files.associate { it.path to FileProbe.analyze(it) }

    private fun SourceBundle.text(name: String) = findByName(name)!!.text()

    @Test
    fun `detects lamedb v4 with high confidence and is ignored by the v5 adapter`() {
        val b = fixture("basic")
        val d = assertNotNull(adapter.detect(b, probes(b)))
        assertEquals(100, d.confidence)
        assertEquals("lamedb v4", d.version)
        assertNull(Enigma2Adapter.LAMEDB_V5.detect(b, probes(b)))
    }

    @Test
    fun `detects a renamed lamedb by its header`() {
        val b = SourceBundle.single("channels.bin", fixture("basic").findByName("lamedb")!!.bytes())
        val d = assertNotNull(adapter.detect(b, probes(b)))
        assertTrue(d.confidence >= 70, "confidence ${d.confidence}")
    }

    @Test
    fun `unrelated file is not detected`() {
        val b = SourceBundle.single("lamedb", "hello world".toByteArray())
        val d = adapter.detect(b, probes(b))
        assertTrue(d == null || d.confidence < 70)
    }

    @Test
    fun `reads counts and statistics`() {
        val r = adapter.read(fixture("basic"))
        val s = r.database.stats()
        assertEquals(2, s.satellites)
        assertEquals(6, s.transponders)
        assertEquals(8, s.services)
        assertEquals(7, s.tv)
        assertEquals(1, s.radio)
        assertEquals(2, s.scrambled)
        assertEquals(6, s.freeToAir)
        assertEquals(1, s.hd)
        assertEquals(1, s.uhd)
        assertEquals(1, s.hidden)
        assertEquals(3, s.lists)
        assertEquals("lamedb v4", r.version)
    }

    @Test
    fun `decodes satellite terrestrial and cable tuning`() {
        val db = adapter.read(fixture("basic")).database
        val t1 = db.transponderById["t:0dca0000:0001:0001"]!!
        val s1 = assertIs<SatelliteTuning>(t1.tuning)
        assertEquals(11_747_000, s1.frequencyKHz)
        assertEquals(27_500_000, s1.symbolRate)
        assertEquals(Polarization.HORIZONTAL, s1.polarization)
        assertEquals(CodeRate.R3_4, s1.fec)
        assertEquals(DeliverySystem.DVB_S, s1.system)
        assertEquals("sat:-70", t1.satelliteId)

        val s2 = assertIs<SatelliteTuning>(db.transponderById["t:0dca0000:0002:0001"]!!.tuning)
        assertEquals(DeliverySystem.DVB_S2, s2.system)
        assertEquals(Modulation.PSK8, s2.modulation)
        assertEquals(Polarization.VERTICAL, s2.polarization)

        // 3530 is the unsigned spelling of 7.0°W and must land on the same satellite
        assertEquals("sat:-70", db.transponderById["t:0dca0000:0003:0001"]!!.satelliteId)

        val astra = assertIs<SatelliteTuning>(db.transponderById["t:00c00000:0441:0001"]!!.tuning)
        assertNull(astra.streamId)
        assertEquals(0, astra.plsCode)

        val ter = assertIs<TerrestrialTuning>(db.transponderById["t:eeee0000:0001:2174"]!!.tuning)
        assertEquals(482_000_000L, ter.frequencyHz)
        assertEquals(8_000_000, ter.bandwidthHz)
        assertEquals(Modulation.QAM64, ter.modulation)
        assertNull(db.transponderById["t:eeee0000:0001:2174"]!!.satelliteId)

        val cab = assertIs<CableTuning>(db.transponderById["t:ffff0000:0005:0055"]!!.tuning)
        assertEquals(346_000, cab.frequencyKHz)
        assertEquals(Modulation.QAM256, cab.modulation)
    }

    @Test
    fun `reads names providers pids and satellite names`() {
        val db = adapter.read(fixture("basic")).database
        val ar = db.serviceById["s:0002:0dca0000:0001:0001"]!!
        assertEquals("قناة تجريبية HD", ar.name)
        assertEquals("مزود عربي", ar.provider)
        assertEquals(listOf(0x0B00, 0x0500), ar.caSystemIds)
        assertEquals(0x200, ar.pids.video)
        assertEquals(0x201, ar.pids.audio.single().pid)
        val uhd = db.serviceById["s:0005:00c00000:0441:0001"]!!
        assertEquals(0x501, uhd.pids.audio.single().pid) // "c:12…" = AAC, decimal cache type
        assertTrue(db.serviceById["s:0004:0dca0000:0002:0001"]!!.hidden)
        assertFalse(db.serviceById["s:0001:0dca0000:0001:0001"]!!.hidden)
        assertEquals("Test Sat 7.0W & Friends", db.satelliteById["sat:-70"]!!.name)
        assertEquals(OrbitalPosition(192), db.satelliteById["sat:192"]!!.position)
    }

    @Test
    fun `reads bouquets with markers custom names streams and dangling references`() {
        val db = adapter.read(fixture("basic")).database
        val fav = db.lists.first { it.id == "b:userbouquet.favourites.tv" }
        assertEquals("Favourites (TV)", fav.name)
        assertEquals(ListContent.TV, fav.content)
        assertEquals(6, fav.entries.size)
        assertEquals("--- 4K ---", assertIs<ListEntry.Marker>(fav.entries[1]).text)
        assertEquals("My Cable", assertIs<ListEntry.ServiceRef>(fav.entries[3]).customName)
        assertEquals("IPTV Example", assertIs<ListEntry.Opaque>(fav.entries[4]).label)
        assertIs<ListEntry.Opaque>(fav.entries[5]) // service 0x99 is not in lamedb
        val arabic = db.lists.first { it.id == "b:userbouquet.arabic.tv" }
        assertEquals("عربي", arabic.name)
        assertEquals(3, arabic.entries.filterIsInstance<ListEntry.ServiceRef>().size)
        assertEquals(ListContent.RADIO, db.lists.first { it.id == "b:userbouquet.favourites.radio" }.content)
    }

    @Test
    fun `unmodified round trip reproduces every file byte for byte`() {
        val original = fixture("basic")
        val db = adapter.read(original).database
        val written = adapter.write(db, original)
        assertEquals(emptyList(), written.changedFiles)
        for (f in original.files) assertEquals(f.sha256, written.bundle.findByName(f.name)!!.sha256, f.name)
    }

    @Test
    fun `edit export re-read cycle is verified and keeps unknown data`() {
        val original = fixture("basic")
        val session = EditSession(adapter.read(original).database)
        session.apply(RenameService("s:0001:0dca0000:0001:0001", "أخبار تجريبية"))
        session.apply(SetHidden(setOf("s:0004:0dca0000:0002:0001"), false))
        session.apply(DeleteServices(setOf("s:0006:eeee0000:0001:2174")))
        session.apply(MoveEntries("b:userbouquet.favourites.tv", listOf(2), 0))

        val outcome = ExportPipeline.export(adapter, session.current, original)
        val verified = assertIs<ExportOutcome.Verified>(outcome, "$outcome")
        val out = verified.write.bundle
        assertEquals(setOf("lamedb", "userbouquet.favourites.tv", "userbouquet.arabic.tv"), verified.write.changedFiles.toSet())

        val lamedb = out.text("lamedb")
        assertContains(lamedb, "أخبار تجريبية")
        assertContains(lamedb, "x:unknowntoken")           // unknown service token kept
        assertContains(lamedb, "c:060001")                 // unmapped cache type kept
        assertContains(lamedb, "\ts 12034000:27500000:1:12:3530:2:0") // unknown FEC code + unsigned orbital kept
        assertTrue(lamedb.endsWith("end\nHave a lot of bugs!\n"))
        assertFalse(lamedb.contains("DVB-T Channel"))
        assertContains(lamedb, "Hidden Service\np:Test Provider,c:000400,f:00")

        val fav = out.text("userbouquet.favourites.tv").lines()
        assertEquals("#SERVICE 1:0:1F:5:441:1:C00000:0:0:0:", fav[1]) // moved to the top, raw ref kept
        assertContains(out.text("userbouquet.favourites.tv"), "http%3a//example.com/stream.m3u8:IPTV Example")
        assertContains(out.text("userbouquet.favourites.tv"), "#SERVICE 1:0:1:99:99:99:DCA0000:0:0:0:")
        assertFalse(out.text("userbouquet.arabic.tv").contains(":2174:"))
        // untouched files are identical
        assertEquals(original.findByName("satellites.xml")!!.sha256, out.findByName("satellites.xml")!!.sha256)
        assertEquals(original.findByName("bouquets.tv")!!.sha256, out.findByName("bouquets.tv")!!.sha256)
        // the original bundle object is not modified
        assertContains(original.text("lamedb"), "DVB-T Channel")
    }

    @Test
    fun `tuning edit patches only the changed tokens`() {
        val original = fixture("basic")
        val db = adapter.read(original).database
        val id = "t:0dca0000:0003:0001"
        val t = db.transponderById[id]!!
        val changed = (t.tuning as SatelliteTuning).copy(frequencyKHz = 12_015_000)
        val db2 = db.copy(transponders = db.transponders.map { if (it.id == id) it.copy(tuning = changed) else it })
        val outcome = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, db2, original))
        val lamedb = outcome.write.bundle.text("lamedb")
        assertContains(lamedb, "\ts 12015000:27500000:1:12:3530:2:0")
        assertEquals(listOf("lamedb"), outcome.write.changedFiles)
    }

    @Test
    fun `switching a transponder to DVB-S2 adds the S2 fields`() {
        val original = fixture("basic")
        val db = adapter.read(original).database
        val id = "t:0dca0000:0001:0001"
        val base = db.transponderById[id]!!.tuning as SatelliteTuning
        fun with(t: SatelliteTuning) = db.copy(transponders = db.transponders.map { if (it.id == id) it.copy(tuning = t) else it })

        val explicit = base.copy(system = DeliverySystem.DVB_S2, modulation = Modulation.PSK8, rollOff = com.uce.core.model.RollOff.R0_35, pilot = com.uce.core.model.Pilot.AUTO)
        val outcome = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, with(explicit), original))
        assertContains(outcome.write.bundle.text("lamedb"), "\ts 11747000:27500000:0:3:-70:2:0:1:2:0:2\n")

        // Unspecified roll-off/pilot are filled with defaults by the writer; verification must surface that.
        val implicit = base.copy(system = DeliverySystem.DVB_S2, modulation = Modulation.PSK8)
        val failed = assertIs<ExportOutcome.VerificationFailed>(ExportPipeline.export(adapter, with(implicit), original))
        assertEquals(listOf(id), failed.differences.map { it.id })
    }

    @Test
    fun `new list gets a bouquet file and index entry and deleted list is removed`() {
        val original = fixture("basic")
        val db = adapter.read(original).database
        val newList = ChannelList("new", "My Sports", ListRole.BOUQUET, ListContent.TV,
            listOf(ListEntry.Marker("Sport"), ListEntry.ServiceRef("s:0005:00c00000:0441:0001")))
        val db2 = db.copy(lists = db.lists.filterNot { it.id == "b:userbouquet.arabic.tv" } + newList)
        val outcome = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, db2, original), "${ExportPipeline.export(adapter, db2, original)}")
        assertEquals(mapOf("new" to "b:userbouquet.uce_my_sports.tv"), outcome.write.idRemap)
        val out = outcome.write.bundle
        val index = out.text("bouquets.tv")
        assertFalse(index.contains("userbouquet.arabic.tv"))
        assertContains(index, "FROM BOUQUET \"userbouquet.uce_my_sports.tv\" ORDER BY bouquet")
        assertNull(out.findByName("userbouquet.arabic.tv"))
        val created = out.text("userbouquet.uce_my_sports.tv")
        assertEquals("#NAME My Sports\n#SERVICE 1:64:1:0:0:0:0:0:0:0::Sport\n#DESCRIPTION Sport\n#SERVICE 1:0:1F:5:441:1:C00000:0:0:0:\n", created)
        val reread = adapter.read(out).database
        assertEquals(2, reread.lists.first { it.name == "My Sports" }.entries.size)
    }

    @Test
    fun `malformed lamedb is rejected with a format error`() {
        val text = "eDVB services /4/\ntransponders\n0dca0000:0001:0001\n\ts 11747000:27500000\n/\nend\n"
        assertFailsWith<FormatException> { adapter.read(SourceBundle.single("lamedb", text.toByteArray())) }
        assertFailsWith<FormatException> { adapter.read(SourceBundle.single("lamedb", "eDVB services /4/\ntransponders\n".toByteArray())) }
    }

    @Test
    fun `reads lamedb v5 and refuses to write it`() {
        val b = fixture("v5")
        val v5 = Enigma2Adapter.LAMEDB_V5
        assertEquals(100 - 10, v5.detect(b, probes(b))!!.confidence) // no bouquets in this fixture
        assertNull(adapter.detect(b, probes(b)))
        val db = v5.read(b).database
        assertEquals(2, db.transponders.size)
        assertEquals(listOf("Test News", "UHD, with comma"), db.services.map { it.name })
        assertEquals(listOf(0x1810), db.services[1].caSystemIds)
        assertFailsWith<UnsupportedOperationException> { v5.write(db, b) }
    }

    @Test
    fun `works from a zip with a folder structure`() {
        val zipBytes = ByteArrayOutputStream().also { bos ->
            ZipOutputStream(bos).use { zip ->
                for (f in fixture("basic").files) {
                    zip.putNextEntry(ZipEntry("etc/enigma2/${f.name}")); zip.write(f.bytes()); zip.closeEntry()
                }
            }
        }.toByteArray()
        val bundle = ArchiveReader.open("settings.zip", zipBytes)
        assertTrue(adapter.detect(bundle, probes(bundle))!!.confidence >= 90)
        val db = adapter.read(bundle).database
        assertEquals(3, db.lists.size)
        val written = adapter.write(db, bundle)
        assertEquals(emptyList(), written.changedFiles)
        assertNotNull(written.bundle.files.firstOrNull { it.path == "etc/enigma2/lamedb" })
    }
}
