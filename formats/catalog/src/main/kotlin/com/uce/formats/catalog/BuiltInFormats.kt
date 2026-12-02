package com.uce.formats.catalog

import com.uce.core.engine.detect.DetectionEngine
import com.uce.core.engine.format.FormatRegistry
import com.uce.formats.enigma2.Enigma2Adapter

/**
 * The list of built-in Format Adapters. To add a device family: create a module under formats/,
 * implement FormatAdapter with its own tests and documentation, and register it here.
 *
 * Only adapters whose structure has been understood are listed. Families from the reference
 * archive (GX, Sunplus, …) are added once their samples have been analysed — see docs/ROADMAP.md.
 */
object BuiltInFormats {
    val registry: FormatRegistry by lazy {
        FormatRegistry(
            listOf(
                Enigma2Adapter.LAMEDB_V4,
                Enigma2Adapter.LAMEDB_V5,
            ),
        )
    }

    fun detectionEngine(): DetectionEngine = DetectionEngine(registry)
}
