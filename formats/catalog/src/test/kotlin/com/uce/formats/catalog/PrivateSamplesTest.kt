package com.uce.formats.catalog

import com.uce.core.engine.detect.ReadOutcome
import com.uce.core.engine.edit.DeleteServices
import com.uce.core.engine.edit.MoveEntries
import com.uce.core.engine.edit.RenameService
import com.uce.core.engine.edit.SetHidden
import com.uce.core.engine.edit.SetLocked
import com.uce.core.engine.export.ExportOutcome
import com.uce.core.engine.export.ExportPipeline
import com.uce.core.engine.io.SourceBundle
import com.uce.core.model.ListRole
import com.uce.formats.gx.GxChlAdapter
import com.uce.formats.sunplus.SunplusDb15Adapter
import org.junit.jupiter.api.Assumptions.assumeTrue
import org.junit.jupiter.api.Test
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
                    read++
                }
                else -> unreadable += "${f.path}: $r"
            }
        }
        println("db15: $read of ${db15.size} files read")
        unreadable.forEach { println("  not readable: $it") }
        assertTrue(unreadable.isEmpty(), "unreadable db15 samples: $unreadable")
    }
}
