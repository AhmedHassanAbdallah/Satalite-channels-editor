package com.uce.app

import android.app.Application
import android.content.Context
import com.uce.app.data.ProjectRepository
import com.uce.app.data.SampleRepository
import com.uce.app.data.SettingsRepository
import com.uce.app.data.UceDatabase
import com.uce.app.io.ImportReader
import android.net.Uri
import com.uce.core.engine.detect.DetectionEngine
import com.uce.core.engine.format.FormatRegistry
import com.uce.core.engine.storage.BlobStore
import com.uce.formats.catalog.BuiltInFormats
import java.io.File

class UceApplication : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
    }
}

/** Manual dependency container (small app, no DI framework needed). */
class AppContainer(context: Context) {
    private val database = UceDatabase.create(context)
    private val blobs = BlobStore(File(context.filesDir, "blobs"))

    val registry: FormatRegistry = BuiltInFormats.registry
    val detection: DetectionEngine = BuiltInFormats.detectionEngine()
    val projects = ProjectRepository(database, blobs)
    val samples = SampleRepository(database, blobs)
    val settings = SettingsRepository(context)
    val importReader = ImportReader(context.contentResolver)

    /** Documents the user just picked on the home screen, consumed by the analysis screen. */
    @Volatile
    var pendingUris: List<Uri> = emptyList()
}

val Context.container: AppContainer get() = (applicationContext as UceApplication).container
