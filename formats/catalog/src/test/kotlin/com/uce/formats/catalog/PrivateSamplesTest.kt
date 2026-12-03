package com.uce.formats.catalog

import com.uce.core.engine.detect.ReadOutcome
import com.uce.core.engine.edit.AddToList
import com.uce.core.engine.edit.AddTransponder
import com.uce.core.engine.edit.DeleteTransponders
import com.uce.core.engine.edit.RemoveEmptyTransponders
import com.uce.core.engine.edit.SetServiceTransponder
import com.uce.core.engine.edit.UpdateSatellite
import com.uce.core.engine.edit.UpdateTransponder
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Transponder
import com.uce.core.engine.edit.RemoveEntries
import com.uce.core.engine.edit.DeleteServices
import com.uce.core.engine.edit.MoveEntries
import com.uce.core.engine.edit.RenameService
import com.uce.core.engine.edit.SetHidden
import com.uce.core.engine.edit.SetLocked
import com.uce.core.engine.export.ExportOutcome
import com.uce.core.engine.export.ExportPipeline
import com.uce.core.engine.io.SourceBundle
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.formats.gx.GxChlAdapter
import com.uce.formats.sunplus.SunplusDb15Adapter
import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.Test
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/**
 * Runs against real receiver files that are NOT part of the repository (their redistribution rights are
 * unknown). Point UCE_PRIVATE_SAMPLES at a folder of extracted samples to run it:
 *
 *     UCE_PRIVATE_SAMPLES=samples/private ./gradlew :formats:catalog:test --tests '*PrivateSamplesTest*'
 *
 * Without the variable every test here is skipped.
 */
class PrivateSamplesTest {
    private val root: File? = System.getenv("UCE_PRIVATE_SAMPLES")?.takeIf { it.isNotBlank() }?.let(::File)?.takeIf { it.isDirectory }

    private fun files(filter: (File) -> Boolean): List<File> {
        assumeTrue(root != null, "UCE_PRIVATE_SAMPLES not set")
        return root!!.walkTopDown().filter { it.isFile && filter(it) }.sortedBy { it.path }.toList()
    }

    private fun bundle(f: File) = SourceBundle.single(f.name, f.readBytes())

    @Test
    fun `every GX chl sample is read, rewritten byte for byte and survives an edit cycle`() {
        val chl = files { it.name.endsWith(".chl", true) }
        assumeTrue(chl.isNotEmpty(), "no .chl samples")
        val adapter = GxChlAdapter()
        for (f in chl) {
            val original = bundle(f)
            val report = BuiltInFormats.detectionEngine().analyze(original)
            assertEquals(GxChlAdapter.ID, report.selected?.descriptor?.id, f.path)
            val db = assertIs<ReadOutcome.Success>(report.readOutcome, f.path).result.database

            val same = adapter.write(db, original)
            assertTrue(same.bundle.files.single().bytes().contentEquals(f.readBytes()), "byte-exact round trip: ${f.path}")
            assertIs<ExportOutcome.Verified>(ExportPipeline.export(adapter, db, original), f.path)

            val tv = db.lists.first { it.id == GxChlAdapter.MAIN_TV }
            val firstTv = (tv.entries[0] as com.uce.core.model.ListEntry.ServiceRef).serviceId
            val secondTv = (tv.entries[1] as com.uce.core.model.ListEntry.ServiceRef).serviceId
            val lastTv = (tv.entries.last() as com.uce.core.model.ListEntry.ServiceRef).serviceId
            var edited = RenameService(firstTv, "اختبار Test").applyTo(db)
            edited = SetHidden(setOf(secondTv), true).applyTo(edited)
            edited = SetLocked(setOf(secondTv), true).applyTo(edited)
            edited = MoveEntries(GxChlAdapter.MAIN_TV, listOf(5, 6, 7), 0).applyTo(edited)
            edited = DeleteServices(setOf(lastTv)).applyTo(edited)
            db.lists.firstOrNull { it.role == ListRole.FAVORITES }?.let { fav ->
                edited = MoveEntries(fav.id, listOf(fav.entries.size - 1), 0).applyTo(edited)
            }
            val outcome = ExportPipeline.export(adapter, edited, original)
            assertIs<ExportOutcome.Verified>(outcome, "${f.path}: $outcome")
            println("CHL ok: ${f.path} (${db.services.size} channels, ${db.lists.count { it.role == ListRole.FAVORITES }} favourite lists)")
        }
    }

    @Test
    fun `db15 samples with a known layout are read completely`() {
        val db15 = files { f -> f.length() >= 24 && f.inputStream().use { s -> s.readNBytes(4).contentEquals("db15".toByteArray()) } }
        assumeTrue(db15.isNotEmpty(), "no db15 samples")
        var read = 0
        val unreadable = ArrayList<String>()
        for (f in db15) {
            val report = BuiltInFormats.detectionEngine().analyze(bundle(f))
            assertEquals(SunplusDb15Adapter.ID, report.selected?.descriptor?.id, f.path)
            when (val r = report.readOutcome) {
                is ReadOutcome.Success -> {
                    val db = r.result.database
                    val tpIds = db.transponders.mapTo(HashSet()) { it.id }
                    assertTrue(db.services.all { it.transponderId in tpIds }, "dangling transponder in ${f.path}")
                    assertTrue(db.services.count { it.name.isNotBlank() } > db.services.size * 0.9, "names missing in ${f.path}")
                    val adapter = SunplusDb15Adapter()
                    val original = bundle(f)
                    assertTrue(adapter.write(db, original).bundle.files.single().bytes().contentEquals(f.readBytes()), "byte-exact rewrite: ${f.path}")
                    val tv = db.lists.first { it.id == SunplusDb15Adapter.MAIN_TV }.entries.map { (it as ListEntry.ServiceRef).serviceId }
                    var edited = RenameService(tv[0], "اختبار Test").applyTo(db)
                    edited = SetLocked(setOf(tv[1]), true).applyTo(edited)
                    edited = SetHidden(setOf(tv[2]), true).applyTo(edited)
                    edited = AddToList(SunplusDb15Adapter.favId(7), listOf(tv[3], tv[0])).applyTo(edited)
                    edited = MoveEntries(SunplusDb15Adapter.MAIN_TV, listOf(5, 6), 0).applyTo(edited)
                    edited = DeleteServices(setOf(tv.last())).applyTo(edited)
                    val outcome = ExportPipeline.export(adapter, edited, original)
                    assertIs<ExportOutcome.Verified>(outcome, "${f.path}: $outcome")
                    read++
                }
                else -> unreadable += "${f.path}: $r"
            }
        }
        println("db15: $read of ${db15.size} files read")
        unreadable.forEach { println("  not readable: $it") }
        assertTrue(unreadable.isEmpty(), "unreadable db15 samples: $unreadable")
    }

    /**
     * Cases recorded from the SatPro web editor (folder satpro/<case>/: original.bin, satpro.bin, ops.json). The same
     * edits made with our operations must give exactly the file SatPro exported.
     */
    @Test
    fun `db15 writer reproduces SatPro exports byte for byte`() {
        val cases = files { it.name == "ops.json" && it.parentFile.parentFile.name == "satpro" }.map { it.parentFile }
        assumeTrue(cases.isNotEmpty(), "no SatPro cases")
        val adapter = SunplusDb15Adapter()
        val failures = ArrayList<String>()
        for (dir in cases) {
            val original = bundle(File(dir, "original.bin"))
            var db = adapter.read(original).database
            val ops = kotlinx.serialization.json.Json.parseToJsonElement(File(dir, "ops.json").readText()).jsonArray
            for (op in ops) {
                val a = op.jsonArray
                val id by lazy { order(db)[a[1].jsonPrimitive.int] }
                val sat by lazy { db.satellites[a[1].jsonPrimitive.int] }
                val tp by lazy { db.transponders[a[1].jsonPrimitive.int] }
                fun int(i: Int) = a[i].jsonPrimitive.int
                fun tuning(i: Int) = SatelliteTuning(int(i) * 1000, int(i + 1) * 1000, if (a[i + 2].jsonPrimitive.content == "H") Polarization.HORIZONTAL else Polarization.VERTICAL)
                db = when (a[0].jsonPrimitive.content) {
                    "sat_diseqc" -> UpdateSatellite(sat.copy(setup = sat.setup!!.copy(diseqcPort = int(2)))).applyTo(db)
                    "sat_lnb" -> UpdateSatellite(sat.copy(setup = sat.setup!!.copy(lnbLowMHz = int(2), lnbHighMHz = int(3)))).applyTo(db)
                    "sat_motor" -> UpdateSatellite(sat.copy(setup = sat.setup!!.copy(motorPosition = int(2)))).applyTo(db)
                    "sat_name" -> UpdateSatellite(sat.copy(name = a[2].jsonPrimitive.content)).applyTo(db)
                    "sat_pos" -> UpdateSatellite(sat.copy(position = OrbitalPosition(int(2)))).applyTo(db)
                    "tp_edit" -> UpdateTransponder(tp.copy(tuning = tuning(2))).applyTo(db)
                    "tp_add" -> AddTransponder(Transponder(AddTransponder.newId(db), db.satellites[int(1)].id, null, null, tuning(2))).applyTo(db)
                    "tp_delete" -> DeleteTransponders(setOf(tp.id)).applyTo(db)
                    "tp_cleanup" -> RemoveEmptyTransponders.applyTo(db)
                    "ch_tp" -> SetServiceTransponder(setOf(id), db.transponders[int(2)].id).applyTo(db)
                    "lock" -> SetLocked(setOf(id), true).applyTo(db)
                    "skip" -> SetHidden(setOf(id), true).applyTo(db)
                    "rename" -> RenameService(id, a[2].jsonPrimitive.content).applyTo(db)
                    "delete" -> DeleteServices(setOf(id)).applyTo(db)
                    "fav" -> (0 until 8).fold(db) { d, g ->
                        val list = d.lists.first { it.id == SunplusDb15Adapter.favId(g) }
                        val at = list.entries.indexOfFirst { (it as? ListEntry.ServiceRef)?.serviceId == id }
                        val want = (a[2].jsonPrimitive.int shr g) and 1 == 1
                        when {
                            want && at < 0 -> AddToList(list.id, listOf(id)).applyTo(d)
                            !want && at >= 0 -> RemoveEntries(list.id, setOf(at)).applyTo(d)
                            else -> d
                        }
                    }
                    "move" -> {
                        val listId = if (id.startsWith("radio:")) SunplusDb15Adapter.MAIN_RADIO else SunplusDb15Adapter.MAIN_TV
                        val list = db.lists.first { it.id == listId }
                        val from = list.entries.indexOfFirst { (it as ListEntry.ServiceRef).serviceId == id }
                        MoveEntries(listId, listOf(from), a[2].jsonPrimitive.int).applyTo(db)
                    }
                    else -> error("unknown op $a")
                }
            }
            val outcome = ExportPipeline.export(adapter, db, original)
            val ours = (outcome as? ExportOutcome.Verified)?.write?.bundle?.files?.single()?.bytes()
            val theirs = File(dir, "satpro.bin").readBytes()
            when {
                ours == null -> failures += "${dir.name}: $outcome"
                !ours.contentEquals(theirs) -> failures += "${dir.name}: differs from SatPro (${ours.size} vs ${theirs.size} bytes, first difference at ${ours.indices.firstOrNull { it >= theirs.size || ours[it] != theirs[it] }})"
                else -> println("SatPro case ok: ${dir.name}")
            }
        }
        assertTrue(failures.isEmpty(), failures.joinToString("\n"))
    }

    private fun order(db: ChannelDatabase) = listOf(SunplusDb15Adapter.MAIN_TV, SunplusDb15Adapter.MAIN_RADIO)
        .flatMap { id -> db.lists.first { it.id == id }.entries.map { (it as ListEntry.ServiceRef).serviceId } }
}
