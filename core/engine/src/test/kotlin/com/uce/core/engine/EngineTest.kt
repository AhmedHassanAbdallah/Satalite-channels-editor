package com.uce.core.engine

import com.uce.core.engine.edit.AddToList
import com.uce.core.engine.edit.DeleteServices
import com.uce.core.engine.edit.EditSession
import com.uce.core.engine.edit.MoveEntries
import com.uce.core.engine.edit.RenameService
import com.uce.core.engine.edit.SortKey
import com.uce.core.engine.edit.SortList
import com.uce.core.engine.io.ArchiveReader
import com.uce.core.engine.io.ArchiveKind
import com.uce.core.engine.io.ImportLimitException
import com.uce.core.engine.io.ImportLimits
import com.uce.core.engine.io.SafePaths
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.UnsupportedArchiveException
import com.uce.core.engine.probe.BinaryFingerprint
import com.uce.core.engine.probe.ByteDiff
import com.uce.core.engine.probe.FileProbe
import com.uce.core.engine.probe.Similarity
import com.uce.core.engine.util.Hashing
import com.uce.core.engine.validate.Severity
import com.uce.core.engine.validate.Validator
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ChannelList
import com.uce.core.model.ListContent
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.Satellite
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import com.uce.core.model.Transponder
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SafeImportTest {
    private fun zip(vararg entries: Pair<String, ByteArray>): ByteArray = ByteArrayOutputStream().also { bos ->
        ZipOutputStream(bos).use { z -> entries.forEach { (n, b) -> z.putNextEntry(ZipEntry(n)); z.write(b); z.closeEntry() } }
    }.toByteArray()

    @Test
    fun `path normalisation rejects traversal and absolute paths`() {
        assertEquals("etc/enigma2/lamedb", SafePaths.normalize("etc\\enigma2\\.\\lamedb"))
        listOf("../evil", "a/../../evil", "/etc/passwd", "C:/x", "a\u0000b").forEach { p ->
            assertFailsWith<IllegalArgumentException>(p) { SafePaths.normalize(p) }
        }
    }

    @Test
    fun `zip slip entries are rejected`() {
        assertFailsWith<IllegalArgumentException> { ArchiveReader.open("x.zip", zip("../../evil.sh" to "x".toByteArray())) }
    }

    @Test
    fun `zip bombs are rejected by expansion limits`() {
        val big = ByteArray(4 * 1024 * 1024) // compresses extremely well
        assertFailsWith<ImportLimitException> {
            ArchiveReader.open("bomb.zip", zip("a" to big), ImportLimits(maxTotalBytes = 1024 * 1024))
        }
        assertFailsWith<ImportLimitException> { ArchiveReader.open("ratio.zip", zip("a" to big)) }
    }

    @Test
    fun `zip is expanded into a bundle and other files stay single`() {
        val b = ArchiveReader.open("s.zip", zip("dir/a.bin" to byteArrayOf(1, 2), "b.txt" to "hi".toByteArray()))
        assertEquals(listOf("b.txt", "dir/a.bin"), b.files.map { it.path })
        assertEquals(1, ArchiveReader.open("x.bin", byteArrayOf(9, 9, 9)).files.size)
    }

    @Test
    fun `rar archives are recognised and refused with an explanation`() {
        val rar5 = "Rar!\u001A\u0007\u0001\u0000".toByteArray(Charsets.ISO_8859_1) + ByteArray(32)
        assertEquals(ArchiveKind.RAR5, ArchiveReader.kindOf(rar5))
        val e = assertFailsWith<UnsupportedArchiveException> { ArchiveReader.open("a.rar", rar5) }
        assertContains(e.message!!, "Extract")
    }

    @Test
    fun `source files are immutable copies`() {
        val raw = byteArrayOf(1, 2, 3)
        val b = SourceBundle.single("f", raw)
        raw[0] = 9
        b.files[0].bytes()[1] = 9
        assertEquals(listOf<Byte>(1, 2, 3), b.files[0].bytes().toList())
    }
}

class FileProbeTest {
    /** Synthetic "receiver database": 400 records of 48 bytes (id, frequency, name, padding) + 0xFF fill. */
    private fun recordFile(): ByteArray {
        val buf = ByteBuffer.allocate(400 * 48 + 8192).order(ByteOrder.LITTLE_ENDIAN)
        val rnd = Random(42)
        repeat(400) { i ->
            buf.putShort(i.toShort()); buf.putShort(0x1A2B)
            buf.putInt(10_700_000 + rnd.nextInt(2_000_000))
            val name = "CH%04d %s".format(i, listOf("NEWS", "SPORT", "MOVIE").random(rnd)).padEnd(24, '\u0000')
            buf.put(name.toByteArray(Charsets.ISO_8859_1))
            buf.put(ByteArray(16) { 0x55 })
        }
        while (buf.hasRemaining()) buf.put(0xFF.toByte())
        return buf.array()
    }

    @Test
    fun `finds the record length of a fixed-record file`() {
        val p = FileProbe.analyze("db.bin", recordFile())
        assertEquals(48, p.strides.first().stride, "${p.strides}")
        assertTrue(p.ffRatio > 0.2)
        assertEquals(8192, p.trailingFillBytes)
        assertFalse(p.text.isLikelyText)
        assertTrue(p.strings.any { it.text.startsWith("CH0001") })
    }

    @Test
    fun `detects trailing CRC32 and size fields`() {
        val body = ByteBuffer.allocate(260).order(ByteOrder.LITTLE_ENDIAN)
        body.put("HDR1".toByteArray()); body.putInt(264); repeat(252) { body.put((it * 7).toByte()) }
        val data = body.array()
        val crc = Hashing.crc32(data)
        val full = data + ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN).putInt(crc.toInt()).array()
        val hints = FileProbe.analyze("x.bin", full).structureHints
        assertTrue(hints.any { it.contains("CRC32(LE)") }, "$hints")
        assertTrue(hints.any { it.contains("equals file size") }, "$hints")
    }

    @Test
    fun `text and arabic detection`() {
        val utf8 = FileProbe.analyze("a.txt", "قناة الأخبار\nNews\n".toByteArray())
        assertTrue(utf8.text.isLikelyText)
        assertTrue(utf8.text.arabicUtf8Chars >= 10)
        val cp1256 = FileProbe.analyze("b.bin", byteArrayOf(0, 1, 2) + "قناة الجزيرة".toByteArray(charset("windows-1256")) + byteArrayOf(0, 0))
        assertTrue(cp1256.text.cp1256ArabicRuns >= 1)
        assertContains(cp1256.text.cp1256Samples.first(), "قناة")
    }

    @Test
    fun `high entropy data is flagged`() {
        val p = FileProbe.analyze("r.bin", Random(1).nextBytes(64 * 1024))
        assertTrue(p.isLikelyCompressedOrEncrypted)
        assertTrue(p.strides.isEmpty())
    }

    @Test
    fun `similarity ranks related samples above unrelated ones and fingerprints round trip`() {
        val a = recordFile()
        val b = a.copyOf().also { it[100] = 7; it[2000] = 9 } // e.g. language variant
        val c = Random(3).nextBytes(a.size)
        val fa = FileProbe.analyze("a", a).fingerprint
        val fb = FileProbe.analyze("b", b).fingerprint
        val fc = FileProbe.analyze("c", c).fingerprint
        assertTrue(Similarity.score(fa, fb).total > 0.9)
        assertTrue(Similarity.score(fa, fc).total < 0.6)
        assertEquals(fa.histogram.toList(), BinaryFingerprint.decode(fa.encode()).histogram.toList())
        val diff = ByteDiff.compare(a, b)
        assertEquals(2, diff.differingBytes)
        assertEquals(2, diff.regions.size)
    }
}

class EditAndValidationTest {
    private fun db(): ChannelDatabase {
        val sat = Satellite("sat:-70", "Test", OrbitalPosition.parse("7W"))
        val tp = Transponder("t1", sat.id, 1, 1, SatelliteTuning(11_747_000, 27_500_000, Polarization.HORIZONTAL))
        val services = listOf("Zeta", "alpha", "Beta").mapIndexed { i, n -> Service("s$i", "t1", i + 1, 1, n) }
        val list = ChannelList("l", "Fav", ListRole.FAVORITES, ListContent.TV, services.map { ListEntry.ServiceRef(it.id) })
        return ChannelDatabase(listOf(sat), listOf(tp), services, listOf(list))
    }

    @Test
    fun `undo redo and dirty tracking`() {
        val s = EditSession(db())
        assertFalse(s.isDirty)
        s.apply(RenameService("s0", "Renamed"))
        s.apply(DeleteServices(setOf("s1")))
        assertEquals(listOf("Renamed", "Beta"), s.current.services.map { it.name })
        assertEquals(2, s.current.lists[0].entries.size)
        s.undo()
        assertEquals(3, s.current.services.size)
        s.undo()
        assertFalse(s.isDirty)
        s.redo(); s.redo()
        assertEquals(2, s.current.services.size)
        s.undo(); s.apply(SortList("l", SortKey.NAME))
        assertFalse(s.canRedo)
        assertEquals(listOf("s1", "s2", "s0"), s.current.lists[0].entries.map { (it as ListEntry.ServiceRef).serviceId })
    }

    @Test
    fun `move entries`() {
        val moved = MoveEntries("l", listOf(2), 0).applyTo(db())
        assertEquals(listOf("s2", "s0", "s1"), moved.lists[0].entries.map { (it as ListEntry.ServiceRef).serviceId })
        val noDup = AddToList("l", listOf("s0")).applyTo(db())
        assertEquals(3, noDup.lists[0].entries.size)
    }

    @Test
    fun `validator reports structural errors`() {
        assertTrue(Validator.validate(db()).none { it.severity == Severity.ERROR })
        val broken = db().let { d ->
            d.copy(
                services = d.services + Service("s9", "missing", 70000, 1, ""),
                lists = d.lists.map { it.copy(entries = it.entries + ListEntry.ServiceRef("ghost")) },
                transponders = d.transponders + Transponder("t2", "sat:-70", 1, 1, SatelliteTuning(500, 27_500_000, Polarization.VERTICAL)),
            )
        }
        val codes = Validator.validate(broken).map { it.code }.toSet()
        assertTrue(codes.containsAll(setOf("MISSING_TRANSPONDER", "BAD_SID", "DANGLING_REFERENCE", "BAD_FREQUENCY", "EMPTY_NAME")), "$codes")
    }

    @Test
    fun `orbital positions`() {
        assertEquals(-70, OrbitalPosition.parse("7.0W").tenthsEast)
        assertEquals(192, OrbitalPosition.parse("19.2°E").tenthsEast)
        assertEquals(-70, OrbitalPosition.fromUnsignedTenths(3530).tenthsEast)
        assertEquals("7.0°W", OrbitalPosition(-70).label())
    }
}
