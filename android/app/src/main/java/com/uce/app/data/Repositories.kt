package com.uce.app.data

import android.content.Context
import com.uce.core.engine.detect.AnalysisReport
import com.uce.core.engine.detect.ReportFormatter
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.probe.BinaryFingerprint
import com.uce.core.engine.probe.Similarity
import com.uce.core.engine.storage.BlobStore
import com.uce.core.engine.storage.BundleManifest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext

/** Projects and their file versions. Originals are stored once and never rewritten. */
class ProjectRepository(private val db: UceDatabase, private val blobs: BlobStore) {

    fun observeProjects(): Flow<List<ProjectEntity>> = db.projects().observeAll()
    fun observeProject(id: Long): Flow<ProjectEntity?> = db.projects().observe(id)
    fun observeVersions(projectId: Long): Flow<List<FileVersionEntity>> = db.versions().observeForProject(projectId)

    suspend fun createProject(name: String, bundle: SourceBundle, formatId: String?): Long = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        val id = db.projects().insert(ProjectEntity(name = name, formatId = formatId, createdAt = now, updatedAt = now))
        storeVersion(id, bundle, VersionKind.ORIGINAL, formatId, null, "")
        id
    }

    suspend fun addEditedVersion(projectId: Long, bundle: SourceBundle, formatId: String?, parent: Long, summary: String): Long =
        withContext(Dispatchers.IO) {
            val v = storeVersion(projectId, bundle, VersionKind.EDITED, formatId, parent, summary)
            db.projects().get(projectId)?.let { db.projects().update(it.copy(updatedAt = System.currentTimeMillis())) }
            v
        }

    private suspend fun storeVersion(projectId: Long, bundle: SourceBundle, kind: String, formatId: String?, parent: Long?, summary: String): Long {
        val manifest = blobs.storeBundle(bundle)
        return db.versions().insert(
            FileVersionEntity(
                projectId = projectId,
                kind = kind,
                manifest = manifest.encode(),
                totalBytes = manifest.totalBytes,
                fileCount = manifest.entries.size,
                formatId = formatId,
                parentVersionId = parent,
                summary = summary,
                createdAt = System.currentTimeMillis(),
            ),
        )
    }

    suspend fun version(id: Long): FileVersionEntity? = withContext(Dispatchers.IO) { db.versions().get(id) }

    /** Loads a version's files; every blob is integrity-checked against its SHA-256. */
    suspend fun loadBundle(version: FileVersionEntity): SourceBundle = withContext(Dispatchers.IO) {
        blobs.loadBundle(BundleManifest.decode(version.manifest))
    }

    suspend fun update(project: ProjectEntity) = withContext(Dispatchers.IO) {
        db.projects().update(project.copy(updatedAt = System.currentTimeMillis()))
    }

    suspend fun duplicate(projectId: Long, newName: String): Long = withContext(Dispatchers.IO) {
        val p = db.projects().get(projectId) ?: error("Project not found")
        val now = System.currentTimeMillis()
        val copyId = db.projects().insert(p.copy(id = 0, name = newName, createdAt = now, updatedAt = now))
        // Versions point at shared, immutable blobs: copying the manifest is enough.
        db.versions().forProject(projectId).forEach { v -> db.versions().insert(v.copy(id = 0, projectId = copyId, parentVersionId = null)) }
        copyId
    }

    suspend fun delete(projectId: Long) = withContext(Dispatchers.IO) {
        db.projects().delete(projectId)
        collectGarbage()
    }

    private suspend fun collectGarbage() {
        val referenced = db.versions().allManifests().flatMap { BundleManifest.decode(it).entries.map { e -> e.sha256 } }.toSet() +
            db.samples().allHashes().toSet()
        blobs.collectGarbage(referenced)
    }
}

/** Library of unidentified files kept for format research. */
class SampleRepository(private val db: UceDatabase, private val blobs: BlobStore) {
    fun observeAll(): Flow<List<SampleFileEntity>> = db.samples().observeAll()

    /** Saves every file of an unknown import. Returns how many new samples were stored. */
    suspend fun saveFromAnalysis(bundle: SourceBundle, report: AnalysisReport): Int = withContext(Dispatchers.IO) {
        val text = ReportFormatter.render(report)
        var added = 0
        for (file in bundle.files) {
            val probe = report.probes.firstOrNull { it.path == file.path } ?: continue
            blobs.put(file.bytes())
            val id = db.samples().insert(
                SampleFileEntity(
                    fileName = file.path,
                    sha256 = file.sha256,
                    size = file.size.toLong(),
                    fingerprint = probe.fingerprint.encode(),
                    detectedFormat = report.selected?.descriptor?.id,
                    report = text,
                    addedAt = System.currentTimeMillis(),
                ),
            )
            if (id > 0) added++
        }
        added
    }

    suspend fun update(sample: SampleFileEntity) = withContext(Dispatchers.IO) { db.samples().update(sample) }

    suspend fun delete(id: Long) = withContext(Dispatchers.IO) { db.samples().delete(id) }

    /** Ranks the other stored samples by the explainable binary similarity score. */
    suspend fun similarTo(sample: SampleFileEntity, limit: Int = 5): List<Pair<SampleFileEntity, Double>> = withContext(Dispatchers.Default) {
        val fp = BinaryFingerprint.decode(sample.fingerprint)
        db.samples().all().filter { it.id != sample.id }
            .map { it to Similarity.score(fp, BinaryFingerprint.decode(it.fingerprint)).total }
            .sortedByDescending { it.second }
            .take(limit)
    }
}

enum class ThemeMode { SYSTEM, LIGHT, DARK }

/** Small UI preferences (theme). Language is stored by AppCompat's per-app locale support. */
class SettingsRepository(context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val _theme = MutableStateFlow(
        runCatching { ThemeMode.valueOf(prefs.getString("theme", ThemeMode.SYSTEM.name)!!) }.getOrDefault(ThemeMode.SYSTEM),
    )
    val theme: StateFlow<ThemeMode> = _theme.asStateFlow()

    fun setTheme(mode: ThemeMode) {
        prefs.edit().putString("theme", mode.name).apply()
        _theme.value = mode
    }
}
