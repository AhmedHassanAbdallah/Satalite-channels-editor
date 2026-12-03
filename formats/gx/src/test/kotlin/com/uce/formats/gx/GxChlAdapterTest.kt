package com.uce.formats.gx

import com.uce.core.engine.edit.AddToList
import com.uce.core.engine.edit.DeleteServices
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
import com.uce.core.model.DeliverySystem
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteTuning
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Synthetic CHL files written in the structure observed in real GX "chmax_0.chl" exports. */
class GxChlAdapterTest {
    private val adapter = GxChlAdapter()

    private val chl = listOf(
        """{"Type":"index","Ver":3,"Sat":2,"TP":2,"ChTV":3,"CHRadio":1,"FAV":2}""",
        """{"Type":"fav","Index":0,"Name":"FAV1","TVChs":["0-102","9-999"],"RadioChs":["0-200"]}""",
        """{"Type":"fav","Index":1,"Name":"News","TVChs":["1-300"],"RadioChs":[]}""",
        """{"Type":"sat","Index":0,"Name":"Nilesat 7W  ","Angle":3530,"LNBType":"Universal"}""",
        """{"Type":"sat","Index":1,"Name":"Astra 19.2E","Angle":192,"LNBType":"Universal"}""",
        """{"Type":"tp","Index":0,"SatIndex":0,"Freq":11747,"SR":27500,"Pol":"H","FEC":"3/4"}""",
        """{"Type":"tp","Index":1,"SatIndex":1,"Freq":12345,"SR":30000,"Pol":"V","FEC":"AUTO","msIsid":3,"plsNumber":262140}""",
        """{"Type":"ch","TVType":"TV","Index":0,"Name":"قناة الأولى","TPIndex":0,"SID":101,"VideoPID":101,"VideoType":"H264","PcrPID":101,"PmtPID":1000,"Audio":[{"PID":102,"Type":"MPEG-1","Lang":"ara"}],"CA":0,"Hide":0,"Lock":0,"Extra":{"x":[1,2.5e3,true,null]}}""",
        """{"Type":"ch","TVType":"TV","Index":1,"Name":"Second \"HD\"","TPIndex":0,"SID":102,"VideoPID":201,"VideoType":"H265","PcrPID":201,"PmtPID":1001,"Audio":[{"PID":202,"Type":"AC3","Lang":"Undef"}],"CA":1,"Hide":0,"Lock":0}""",
        """{"Type":"ch","TVType":"TV","Index":2,"Name":"News 24","TPIndex":1,"SID":300,"VideoPID":301,"VideoType":"MPEG-2","PcrPID":301,"PmtPID":1002,"Audio":[{"PID":302,"Type":"AACP"}],"CA":0,"Hide":1,"Lock":0}""",
        """{"Type":"ch","TVType":"Radio","Index":0,"Name":"Radio 1","TPIndex":0,"SID":200,"VideoPID":0,"PcrPID":401,"PmtPID":1003,"Audio":[{"PID":401,"Type":"MPEG-2"}],"CA":0,"Hide":0,"Lock":1}""",
    ).joinToString("")

    private fun bundle(text: String = chl) = SourceBundle.single("chmax_0.chl", text.toByteArray(Charsets.UTF_8))
    private fun probes(b: SourceBundle) = b.files.associate { it.path to FileProbe.analyze(it) }
    private fun SourceBundle.text() = String(files.single().bytes(), Charsets.UTF_8)

    @Test
    fun `detects chl files and ignores other JSON`() {
        val b = bundle()
        assertEquals(100, assertNotNull(adapter.detect(b, probes(b))).confidence)
        val other = SourceBundle.single("x.json", """{"Type":"other"}""".toByteArray())
        assertNull(adapter.detect(other, probes(other)))
    }

    @Test
    fun `reads satellites, transponders, channels and favourite lists`() {
        val r = adapter.read(bundle())
        val db = r.database
        assertEquals("Ver 3", r.version)
        assertEquals(listOf("Nilesat 7W", "Astra 19.2E"), db.satellites.map { it.name })
        assertEquals(OrbitalPosition(-70), db.satellites[0].position)
        assertEquals(OrbitalPosition(192), db.satellites[1].position)

        val t0 = db.transponders[0].tuning as SatelliteTuning
        assertEquals(11_747_000, t0.frequencyKHz)
        assertEquals(Polarization.HORIZONTAL, t0.polarization)
        assertEquals(DeliverySystem.DVB_S, t0.system)
        val t1 = db.transponders[1].tuning as SatelliteTuning
        assertEquals(DeliverySystem.DVB_S2, t1.system)
        assertEquals(3, t1.streamId)
        assertEquals(262140, t1.plsCode)
        assertEquals("sat:1", db.transponders[1].satelliteId)

        assertEquals(4, db.services.size)
        val first = db.serviceById.getValue("tv:0")
        assertEquals("قناة الأولى", first.name)
        assertEquals(101, first.pids.video)
        assertEquals(0x1B, first.pids.videoType)
        assertEquals(AudioCodec.MPEG, first.pids.audio.single().codec)
        assertEquals("ara", first.pids.audio.single().language)
        assertEquals(false, first.scrambledFlag)
        val second = db.serviceById.getValue("tv:1")
        assertEquals("Second \"HD\"", second.name)
        assertTrue(second.isScrambled)
        assertNull(second.pids.audio.single().language)
        assertTrue(db.serviceById.getValue("tv:2").hidden)
        val radio = db.serviceById.getValue("radio:0")
        assertEquals(0x02, radio.serviceType)
        assertTrue(radio.locked)
        assertNull(radio.pids.video)

        val fav = db.lists.filter { it.role == ListRole.FAVORITES }
        assertEquals(listOf("FAV1", "News"), fav.map { it.name })
        val e = fav[0].entries
        assertEquals("tv:1", (e[0] as ListEntry.ServiceRef).serviceId)
        assertIs<ListEntry.Opaque>(e[1]) // "9-999" points to a channel that is not in the file
        assertEquals("radio:0", (e[2] as ListEntry.ServiceRef).serviceId)
        assertTrue(r.warnings.any { "favourite reference" in it })
    }

    @Test
    fun `unchanged database is written back byte for byte and verifies`() {
        val b = bundle()
        val db = adapter.read(b).database
        val w = adapter.write(db, b)
        assertEquals(chl, w.bundle.text())
        assertTrue(w.changedFiles.isEmpty())
        assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, db, b))
    }

    @Test
    fun `edits are written and verified, untouched objects keep their exact text`() {
        val b = bundle()
        var db = adapter.read(b).database
        db = RenameService("tv:2", "أخبار 24").applyTo(db)
        db = SetHidden(setOf("tv:2"), false).applyTo(db)
        db = SetLocked(setOf("tv:0"), true).applyTo(db)
        db = MoveEntries(GxChlAdapter.MAIN_TV, listOf(2), 0).applyTo(db)
        db = MoveEntries("fav:0", listOf(1), 0).applyTo(db)
        db = AddToList("fav:1", listOf("tv:0")).applyTo(db)

        val result = ExportPipeline.export(adapter, db, b)
        val outcome = assertIs<ExportOutcome.Verified>(result, result.toString())
        val text = outcome.write.bundle.text()
        assertContains(text, """{"Type":"ch","TVType":"TV","Index":0,"Name":"أخبار 24","TPIndex":1,"SID":300""")
        assertContains(text, """"Hide":0""")
        // The moved channel object still carries its unknown fields, verbatim.
        assertContains(text, """"Extra":{"x":[1,2.5e3,true,null]}""")
        assertContains(text, """"Index":1,"Name":"قناة الأولى"""")
        // Favourites: the reference that could not be resolved is kept as it was.
        assertContains(text, """"TVChs":["9-999","0-102"],"RadioChs":["0-200"]""")
        assertContains(text, """{"Type":"fav","Index":1,"Name":"News","TVChs":["1-300","0-101"],"RadioChs":[]}""")
        // Satellites and transponders are copied unchanged, including trailing spaces in names.
        assertContains(text, """{"Type":"sat","Index":0,"Name":"Nilesat 7W  ","Angle":3530,"LNBType":"Universal"}""")
        assertEquals(mapOf("tv:2" to "tv:0", "tv:0" to "tv:1", "tv:1" to "tv:2"), outcome.write.idRemap)
    }

    @Test
    fun `deleting a channel renumbers the rest and updates the index counts`() {
        val b = bundle()
        val db = DeleteServices(setOf("tv:0")).applyTo(adapter.read(b).database)
        val outcome = assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, db, b))
        val text = outcome.write.bundle.text()
        assertTrue(text.startsWith("""{"Type":"index","Ver":3,"Sat":2,"TP":2,"ChTV":2,"CHRadio":1,"FAV":2}"""))
        assertFalse("قناة الأولى" in text)
        assertEquals(2, adapter.read(outcome.write.bundle).database.services.count { it.serviceType == 0x01 })
    }

    @Test
    fun `unsupported changes are refused instead of written`() {
        val b = bundle()
        val db = adapter.read(b).database
        val changedSid = db.copy(services = db.services.map { if (it.id == "tv:0") it.copy(serviceId = 999) else it })
        assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, changedSid, b))
        val movedSat = db.copy(satellites = db.satellites.map { it.copy(name = "Other") })
        assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, movedSat, b))
        val removedFromMain = RemoveEntries(GxChlAdapter.MAIN_TV, setOf(0)).applyTo(db)
        assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, removedFromMain, b))
        // Favourite lists store TV entries, then radio entries: a radio channel before TV cannot be represented.
        val radioFirst = MoveEntries("fav:0", listOf(2), 0).applyTo(db)
        val refused = assertIs<ExportOutcome.Refused>(ExportPipeline.export(adapter, radioFirst, b))
        assertContains(refused.reason, "radio")
    }

    @Test
    fun `unexpected object order can be read but not exported`() {
        val objects = Json.parseConcatenated(chl).map { it.raw }
        val shuffled = (listOf(objects[0]) + objects.drop(7) + objects.subList(1, 7)).joinToString("")
        val b = bundle(shuffled)
        val r = adapter.read(b)
        assertEquals(4, r.database.services.size)
        assertTrue(r.warnings.any { "not exported" in it })
        assertFailsWith<FormatException> { adapter.write(r.database, b) }
    }

    @Test
    fun `malformed files are rejected with a clear error`() {
        assertFailsWith<FormatException> { adapter.read(bundle("""{"Type":"index","Sat":0""")) }
        assertFailsWith<FormatException> { adapter.read(bundle("""{"Type":"index"}{"Type":"ch","Name":"x"}""")) }
    }

    @Test
    fun `json parser keeps raw text, escapes on write and enforces limits`() {
        val objs = Json.parseConcatenated("""{"a":"é\n","b":[1,-2.5E+3]} {"c":{}}""")
        assertEquals(2, objs.size)
        assertEquals("""{"a":"é\n","b":[1,-2.5E+3]}""", objs[0].raw)
        assertEquals("é\n", (objs[0].value.fields["a"] as JString).value)
        assertEquals("""{"q":"a\"b\\c\n","n":null,"t":true}""", Json.write(JObject(linkedMapOf("q" to JString("a\"b\\c\n"), "n" to JNull, "t" to JBool(true)))))
        assertFailsWith<JsonException> { Json.parse("""{"a":1,"a":2}""") }
        assertFailsWith<JsonException> { Json.parse("[".repeat(100) + "]".repeat(100)) }
        assertFailsWith<JsonException> { Json.parse("""{"a":1} x""") }
    }
}
