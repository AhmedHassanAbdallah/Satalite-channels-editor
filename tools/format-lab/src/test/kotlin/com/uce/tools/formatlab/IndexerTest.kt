package com.uce.tools.formatlab

import java.nio.file.Files
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class IndexerTest {
    @Test
    fun `catalogues folders duplicates variants and known formats`() {
        val root = Files.createTempDirectory("lab").toFile()
        val base = ByteArray(32 * 1024) { 0xFF.toByte() }.also { Random(7).nextBytes(it, 0, 8000) }
        val arabic = base.copyOf().also { it[100] = 1; it[101] = 2 }
        root.resolve("GX/H10/arabic").mkdirs(); root.resolve("GX/H10/english").mkdirs(); root.resolve("enigma2").mkdirs()
        root.resolve("GX/H10/arabic/Combo 8M.bin").writeBytes(arabic)
        root.resolve("GX/H10/english/Combo 8M.bin").writeBytes(base)
        root.resolve("GX/H10/english/copy.bin").writeBytes(base)
        root.resolve("enigma2/lamedb").writeText("eDVB services /4/\ntransponders\nend\nservices\nend\n")

        val samples = SampleLoader.load(root)
        assertEquals(4, samples.size)
        val c = Indexer.build(samples)
        assertEquals(1, c.duplicateGroups.size)
        val group = c.sameSizeGroups.single()
        assertEquals(2, group.pairDiffs.single().differingBytes)
        assertEquals("enigma2.lamedb4", c.files.single { it.name == "lamedb" }.detectedFormat)
        assertTrue(c.folders.any { it.path.endsWith("GX/H10/arabic") && it.files == 1 })
        assertTrue(c.similarityClusters.any { cl -> cl.paths.size == 2 })

        val json = CatalogJson.encode(c)
        assertEquals(c, CatalogJson.decode(json))
        val report = ReportWriter.markdown(c, samples)
        assertContains(report, "Same size, different content")
        assertContains(report, "Combo 8M.bin")
    }
}
