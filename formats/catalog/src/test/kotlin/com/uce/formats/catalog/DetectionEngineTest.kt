package com.uce.formats.catalog

import com.uce.core.engine.detect.ReadOutcome
import com.uce.core.engine.detect.ReportFormatter
import com.uce.core.engine.format.SupportLevel
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.SourceFile
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

class DetectionEngineTest {
    @Test
    fun `every registered adapter declares verification for its level`() {
        BuiltInFormats.registry.descriptors.forEach { d ->
            assertTrue(d.level == SupportLevel.DETECT || d.verification.isNotEmpty(), d.id)
            assertTrue(d.level != SupportLevel.DEVICE_VERIFIED, "No adapter has been verified on hardware yet: ${d.id}")
        }
    }

    @Test
    fun `engine selects enigma2 and reads it`() {
        val lamedb = "eDVB services /4/\ntransponders\n00c00000:0441:0001\n\ts 10744000:22000000:0:4:192:2:0\n/\nend\nservices\n" +
            "0005:00c00000:0441:0001:1:0\nDemo\np:Demo\nend\nHave a lot of bugs!\n"
        val report = BuiltInFormats.detectionEngine().analyze(SourceBundle(listOf(SourceFile("lamedb", lamedb.toByteArray()))))
        assertEquals("enigma2.lamedb4", report.selected?.descriptor?.id)
        val ok = assertIs<ReadOutcome.Success>(report.readOutcome)
        assertEquals(1, ok.stats.services)
    }

    @Test
    fun `unknown binary is reported as unknown with observations`() {
        val bytes = ByteArray(70_000) { 0xFF.toByte() }.also { Random(5).nextBytes(it, 0, 20_000) }
        val report = BuiltInFormats.detectionEngine().analyze(SourceBundle.single("Combo 8M.bin", bytes))
        assertTrue(report.isUnknown)
        assertTrue(report.observations.any { it.contains("0xFF") }, "${report.observations}")
    }

    @Test
    fun `file names containing percent signs do not break the analysis`() {
        // Real sample name from the reference archive: "نايل عربى_90%_702.bin".
        val bytes = ByteArray(70_000) { 0xFF.toByte() }.also { Random(7).nextBytes(it, 0, 20_000) }
        val report = BuiltInFormats.detectionEngine().analyze(SourceBundle.single("نايل عربى_90%_702 %s %n %_.bin", bytes))
        assertTrue(report.isUnknown)
        assertTrue(report.observations.any { it.contains("90%_702 %s %n %_") }, "${report.observations}")
        ReportFormatter.render(report)
    }
}
