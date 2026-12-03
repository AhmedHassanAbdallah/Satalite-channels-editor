package com.uce.core.model

/**
 * Universal Channel Model.
 *
 * Every Format Adapter maps its device file into this model and back. The model is immutable:
 * edits produce new instances, which gives cheap undo/redo and makes it safe to share snapshots
 * between UI and background work.
 *
 * Identifiers (`id` fields) are opaque strings assigned by the adapter that read the file; they
 * are only guaranteed to be unique inside one [ChannelDatabase]. Cross-file matching must use
 * broadcast identity ([DvbTriplet], orbital position, frequency), never these ids.
 *
 * `extras` maps carry adapter-private data (raw tokens, unknown flags, original line text) so
 * that writing a file back never drops information the app did not understand.
 */
data class ChannelDatabase(
    val satellites: List<Satellite> = emptyList(),
    val transponders: List<Transponder> = emptyList(),
    val services: List<Service> = emptyList(),
    val lists: List<ChannelList> = emptyList(),
    /** File-level data such as header/trailer lines that the adapter must reproduce. */
    val extras: Map<String, String> = emptyMap(),
) {
    val satelliteById: Map<String, Satellite> by lazy { satellites.associateBy { it.id } }
    val transponderById: Map<String, Transponder> by lazy { transponders.associateBy { it.id } }
    val serviceById: Map<String, Service> by lazy { services.associateBy { it.id } }

    fun transponderOf(service: Service): Transponder? = transponderById[service.transponderId]

    fun satelliteOf(transponder: Transponder): Satellite? = transponder.satelliteId?.let { satelliteById[it] }

    fun satelliteOf(service: Service): Satellite? = transponderOf(service)?.let { satelliteOf(it) }

    fun servicesOn(transponderId: String): List<Service> = services.filter { it.transponderId == transponderId }

    fun stats(): DatabaseStats {
        var tv = 0; var radio = 0; var data = 0; var scrambled = 0; var hd = 0; var uhd = 0; var hidden = 0
        for (s in services) {
            when (s.kind) {
                ServiceKind.TV -> tv++
                ServiceKind.RADIO -> radio++
                ServiceKind.DATA, ServiceKind.OTHER -> data++
            }
            if (s.isScrambled) scrambled++
            if (s.quality == VideoQuality.HD) hd++
            if (s.quality == VideoQuality.UHD) uhd++
            if (s.hidden) hidden++
        }
        return DatabaseStats(
            satellites = satellites.size,
            transponders = transponders.size,
            services = services.size,
            tv = tv,
            radio = radio,
            dataOrOther = data,
            scrambled = scrambled,
            freeToAir = services.size - scrambled,
            hd = hd,
            uhd = uhd,
            hidden = hidden,
            lists = lists.size,
        )
    }
}

data class DatabaseStats(
    val satellites: Int,
    val transponders: Int,
    val services: Int,
    val tv: Int,
    val radio: Int,
    val dataOrOther: Int,
    val scrambled: Int,
    val freeToAir: Int,
    val hd: Int,
    val uhd: Int,
    val hidden: Int,
    val lists: Int,
)

data class Satellite(
    val id: String,
    val name: String,
    val position: OrbitalPosition,
    val extras: Map<String, String> = emptyMap(),
    /** Antenna settings stored with the satellite by receivers that keep them in the channel file. */
    val setup: SatelliteSetup? = null,
) {
    val displayName: String get() = if (name.isBlank()) position.label() else name
}

/**
 * Receiver-side antenna settings of a satellite.
 * [diseqcPort]: DiSEqC 1.0 committed port 1–4 (A–D), null = no DiSEqC (or a value the format adapter could not map).
 * [motorPosition]: stored position of a DiSEqC 1.2 motor (1–255), null = no motor.
 */
data class SatelliteSetup(
    val lnbLowMHz: Int,
    val lnbHighMHz: Int,
    val diseqcPort: Int? = null,
    val motorPosition: Int? = null,
) {
    companion object {
        /** Universal Ku-band LNB. */
        val KU_UNIVERSAL = SatelliteSetup(9750, 10600)
        /** C-band single LNB. */
        val C_BAND = SatelliteSetup(5150, 5150)
    }
}

data class Transponder(
    val id: String,
    /** Null for terrestrial / cable / IP transponders. */
    val satelliteId: String?,
    val transportStreamId: Int?,
    val originalNetworkId: Int?,
    val tuning: TuningParams,
    val extras: Map<String, String> = emptyMap(),
)

enum class ServiceKind { TV, RADIO, DATA, OTHER }

enum class VideoQuality { SD, HD, UHD, UNKNOWN }

enum class AudioCodec { MPEG, AC3, EAC3, AAC, HEAAC, DRA, OTHER }

data class AudioStream(val pid: Int, val codec: AudioCodec, val language: String? = null)

data class ServicePids(
    val video: Int? = null,
    val videoType: Int? = null,
    val pcr: Int? = null,
    val pmt: Int? = null,
    val audio: List<AudioStream> = emptyList(),
    val subtitle: Int? = null,
    val teletext: Int? = null,
)

data class Service(
    val id: String,
    val transponderId: String,
    /** DVB service_id (program number). */
    val serviceId: Int,
    /** Raw DVB service_type as stored by the device (1 = TV, 2 = radio, 0x19 = H.264 HD, …). */
    val serviceType: Int,
    val name: String,
    val provider: String? = null,
    val pids: ServicePids = ServicePids(),
    /** Conditional access system ids (CAIDs). */
    val caSystemIds: List<Int> = emptyList(),
    /** Explicit scrambled flag when the file stores one; otherwise inferred from [caSystemIds]. */
    val scrambledFlag: Boolean? = null,
    val hidden: Boolean = false,
    val locked: Boolean = false,
    val extras: Map<String, String> = emptyMap(),
) {
    val kind: ServiceKind get() = ServiceTypes.kindOf(serviceType)
    val quality: VideoQuality get() = ServiceTypes.qualityOf(serviceType)
    val isScrambled: Boolean get() = scrambledFlag ?: caSystemIds.isNotEmpty()
}

/** DVB service_type table (ETSI EN 300 468, table 87). */
object ServiceTypes {
    fun kindOf(type: Int): ServiceKind = when (type) {
        0x01, 0x04, 0x05, 0x11, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E, 0x1F, 0x20 -> ServiceKind.TV
        0x02, 0x07, 0x0A -> ServiceKind.RADIO
        0x0C, 0x10 -> ServiceKind.DATA
        else -> ServiceKind.OTHER
    }

    fun qualityOf(type: Int): VideoQuality = when (type) {
        0x01, 0x04, 0x05, 0x16, 0x17, 0x18 -> VideoQuality.SD
        0x11, 0x19, 0x1A, 0x1B, 0x1C, 0x1D, 0x1E -> VideoQuality.HD
        0x1F, 0x20 -> VideoQuality.UHD
        else -> VideoQuality.UNKNOWN
    }
}

enum class ListRole { MAIN, FAVORITES, BOUQUET }

enum class ListContent { TV, RADIO, MIXED }

data class ChannelList(
    val id: String,
    val name: String,
    val role: ListRole,
    val content: ListContent,
    val entries: List<ListEntry>,
    val extras: Map<String, String> = emptyMap(),
)

sealed interface ListEntry {
    /** A reference to a [Service] of the same database. [rawRef] is the device's own reference text, if any. */
    data class ServiceRef(val serviceId: String, val rawRef: String? = null, val customName: String? = null) : ListEntry

    /** A separator / label line (Enigma2 "marker"). */
    data class Marker(val text: String, val rawRef: String? = null) : ListEntry

    /** An entry the adapter keeps verbatim (sub-bouquets, streams, dangling references…). */
    data class Opaque(val label: String, val rawLines: List<String>) : ListEntry
}
