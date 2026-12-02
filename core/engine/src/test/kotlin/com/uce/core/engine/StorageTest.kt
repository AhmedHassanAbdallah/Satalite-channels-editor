package com.uce.core.engine

import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.SourceFile
import com.uce.core.engine.storage.BlobStore
import com.uce.core.engine.storage.BundleManifest
import com.uce.core.engine.storage.IntegrityException
import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class StorageTest {
    @Test
    fun `bundles round trip through the blob store and corruption is detected`() {
        val dir = Files.createTempDirectory("blobs").toFile()
        val store = BlobStore(dir)
        val bundle = SourceBundle(listOf(SourceFile("etc/lamedb", "abc".toByteArray()), SourceFile("x.bin", byteArrayOf(1, 2))), "set")
        val manifest = store.storeBundle(bundle)
        val decoded = BundleManifest.decode(manifest.encode())
        assertEquals(manifest, decoded)
        val loaded = store.loadBundle(decoded)
        assertEquals(bundle.files.map { it.sha256 }, loaded.files.map { it.sha256 })

        val blob = File(dir, manifest.entries[0].sha256)
        assertFalse(java.nio.file.attribute.PosixFilePermission.OWNER_WRITE in Files.getPosixFilePermissions(blob.toPath())) // read-only even for root-owned checks
        blob.setWritable(true); blob.writeText("tampered")
        assertFailsWith<IntegrityException> { store.loadBundle(decoded) }

        assertEquals(1, store.collectGarbage(setOf(manifest.entries[0].sha256)))
        assertTrue(store.contains(manifest.entries[0].sha256))
        assertFalse(store.contains(manifest.entries[1].sha256))
    }
}
