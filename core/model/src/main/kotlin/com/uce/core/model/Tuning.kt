package com.uce.core.model

/** Tuning parameters. Each delivery family has its own type; fields are never shared across families. */
sealed interface TuningParams {
    val system: DeliverySystem

    /** Human readable one-line summary, e.g. "11766 H 27500 3/4 DVB-S2". */
    fun summary(): String
}

data class T2miParams(val plpId: Int, val pid: Int)

data class SatelliteTuning(
    /** Frequency in kHz (11 766 MHz = 11_766_000). */
    val frequencyKHz: Int,
    /** Symbol rate in symbols per second (27 500 kS/s = 27_500_000). */
    val symbolRate: Int,
    val polarization: Polarization,
    val fec: CodeRate = CodeRate.AUTO,
    override val system: DeliverySystem = DeliverySystem.DVB_S,
    val modulation: Modulation = Modulation.QPSK,
    val rollOff: RollOff? = null,
    val pilot: Pilot? = null,
    val inversion: Inversion = Inversion.AUTO,
    /** DVB-S2 multistream Input Stream Identifier (null = no filter). */
    val streamId: Int? = null,
    val plsMode: PlsMode? = null,
    val plsCode: Int? = null,
    val t2mi: T2miParams? = null,
) : TuningParams {
    init {
        require(system.family == DeliveryFamily.SATELLITE) { "Satellite tuning cannot use $system" }
    }

    val frequencyMHz: Double get() = frequencyKHz / 1000.0
    val symbolRateKs: Int get() = symbolRate / 1000

    override fun summary(): String = buildString {
        append(frequencyKHz / 1000)
        val rest = frequencyKHz % 1000
        if (rest != 0) append('.').append(rest.toString().padStart(3, '0').trimEnd('0'))
        append(' ').append(polarization.shortLabel)
        append(' ').append(symbolRateKs)
        append(' ').append(fec.label)
        append(' ').append(system.label)
        if (system != DeliverySystem.DVB_S) append(' ').append(modulation.label)
        streamId?.let { append(" ISI:").append(it) }
        plsCode?.let { append(" PLS:").append(plsMode?.name ?: "?").append('/').append(it) }
        t2mi?.let { append(" T2MI:").append(it.plpId).append('/').append(it.pid) }
    }
}

data class TerrestrialTuning(
    val frequencyHz: Long,
    val bandwidthHz: Int?,
    override val system: DeliverySystem = DeliverySystem.DVB_T,
    val modulation: Modulation = Modulation.AUTO,
    val codeRateHp: CodeRate = CodeRate.AUTO,
    val codeRateLp: CodeRate = CodeRate.AUTO,
    val plpId: Int? = null,
) : TuningParams {
    init {
        require(system.family == DeliveryFamily.TERRESTRIAL) { "Terrestrial tuning cannot use $system" }
    }

    override fun summary(): String =
        "${frequencyHz / 1_000_000.0} MHz ${bandwidthHz?.let { "${it / 1_000_000.0} MHz BW " } ?: ""}${system.label}" +
            (plpId?.let { " PLP:$it" } ?: "")
}

data class CableTuning(
    val frequencyKHz: Int,
    val symbolRate: Int,
    val modulation: Modulation = Modulation.AUTO,
    val fecInner: CodeRate = CodeRate.AUTO,
    override val system: DeliverySystem = DeliverySystem.DVB_C,
    val inversion: Inversion = Inversion.AUTO,
) : TuningParams {
    init {
        require(system.family == DeliveryFamily.CABLE) { "Cable tuning cannot use $system" }
    }

    override fun summary(): String = "${frequencyKHz / 1000.0} MHz ${symbolRate / 1000} ${modulation.label} ${system.label}"
}

data class IpTuning(val url: String) : TuningParams {
    override val system: DeliverySystem get() = DeliverySystem.IPTV
    override fun summary(): String = url
}

/** Tuning data of a delivery system the app cannot interpret. Kept so that writing never loses it. */
data class OpaqueTuning(val description: String) : TuningParams {
    override val system: DeliverySystem get() = DeliverySystem.OTHER
    override fun summary(): String = description
}
