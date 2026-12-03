package com.uce.core.engine.format

import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.probe.ProbeReport
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.DeliveryFamily

/**
 * Support levels, as defined in the specification. A level is a *claim backed by tests*:
 * an adapter may only declare [WRITE] if it has round-trip tests, and [DEVICE_VERIFIED] only
 * when an exported file was confirmed on real hardware (recorded in [FormatDescriptor.verification]).
 */
enum class SupportLevel(val number: Int) {
    DETECT(1),
    READ(2),
    WRITE(3),
    DEVICE_VERIFIED(4);

    val canRead: Boolean get() = number >= READ.number
    val canWrite: Boolean get() = number >= WRITE.number
}

/** What a device/format can represent. Used to warn the user before export. */
data class FormatCapabilities(
    val deliveryFamilies: Set<DeliveryFamily>,
    val hiddenFlag: Boolean = false,
    val parentalLock: Boolean = false,
    val favoriteLists: Boolean = false,
    val maxFavoriteLists: Int? = null,
    val markers: Boolean = false,
    val radio: Boolean = true,
    val maxNameBytes: Int? = null,
    val maxServices: Int? = null,
    val multiFile: Boolean = false,
    /** The writer stores changes to satellite name, position and antenna setup. */
    val satelliteEditing: Boolean = false,
    /** The writer stores added, edited and deleted transponders. */
    val transponderEditing: Boolean = false,
)

data class FormatDescriptor(
    val id: String,
    val displayName: String,
    /** Platform / middleware family, e.g. "Enigma2". */
    val family: String,
    val manufacturers: List<String>,
    val models: List<String>,
    val extensions: List<String>,
    val versions: List<String>,
    val level: SupportLevel,
    val capabilities: FormatCapabilities,
    /** What the declared [level] rests on: test classes, fixtures, device reports. */
    val verification: List<String>,
    /** Path of the format documentation inside the repository (docs/formats/...). */
    val documentation: String,
    val notes: List<String> = emptyList(),
)

data class Evidence(val description: String, val weight: Int, val matched: Boolean)

data class DetectionResult(
    val formatId: String,
    /** 0–100. */
    val confidence: Int,
    val evidence: List<Evidence>,
    val version: String? = null,
    val involvedFiles: List<String> = emptyList(),
    val modelHint: String? = null,
) {
    init {
        require(confidence in 0..100)
    }

    companion object {
        /** Confidence = matched weight / total weight. Weights are chosen per adapter. */
        fun fromEvidence(
            formatId: String,
            evidence: List<Evidence>,
            version: String? = null,
            involvedFiles: List<String> = emptyList(),
        ): DetectionResult? {
            val total = evidence.sumOf { it.weight }
            val matched = evidence.filter { it.matched }.sumOf { it.weight }
            if (total == 0 || matched == 0) return null
            return DetectionResult(formatId, (matched * 100 / total).coerceIn(0, 100), evidence, version, involvedFiles)
        }
    }
}

data class ReadResult(
    val database: ChannelDatabase,
    val version: String?,
    val warnings: List<String> = emptyList(),
)

data class WriteResult(
    val bundle: SourceBundle,
    val changedFiles: List<String>,
    val warnings: List<String> = emptyList(),
    /**
     * Ids the writer had to assign (e.g. a file name for a list created in the app): old id → id the
     * adapter will produce when reading the output. Export verification applies only this renaming
     * before comparing, so content must still match exactly.
     */
    val idRemap: Map<String, String> = emptyMap(),
)

class FormatException(message: String, cause: Throwable? = null) : RuntimeException(message, cause)

/**
 * A Format Adapter encapsulates everything about one device file family:
 * identification, parsing/decoding, mapping to the universal model, validation rules,
 * serialisation and checksums. Adapters are independent modules; the engine only knows this interface.
 */
interface FormatAdapter {
    val descriptor: FormatDescriptor

    /** Returns null when the bundle clearly is not this format. Must be fast and must not throw. */
    fun detect(bundle: SourceBundle, probes: Map<String, ProbeReport>): DetectionResult?

    /** Parses the bundle into the universal model. Throws [FormatException] on malformed input. */
    fun read(bundle: SourceBundle): ReadResult

    /**
     * Serialises [database] using [original] as the template, so files and fields the adapter does
     * not manage are carried over unchanged. Only available when `descriptor.level.canWrite`.
     */
    fun write(database: ChannelDatabase, original: SourceBundle): WriteResult =
        throw UnsupportedOperationException("${descriptor.id} does not support writing (level ${descriptor.level})")

    /**
     * Brings [database] into the form this format stores, without changing its meaning — e.g. favourite groups that
     * the device keeps in channel order. Export validates, writes and verifies the normalized database.
     */
    fun normalize(database: ChannelDatabase): ChannelDatabase = database
}
