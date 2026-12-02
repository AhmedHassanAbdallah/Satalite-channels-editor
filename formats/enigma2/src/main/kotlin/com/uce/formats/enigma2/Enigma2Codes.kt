package com.uce.formats.enigma2

import com.uce.core.model.CodeRate
import com.uce.core.model.DeliverySystem
import com.uce.core.model.Inversion
import com.uce.core.model.Modulation
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Pilot
import com.uce.core.model.PlsMode
import com.uce.core.model.Polarization
import com.uce.core.model.RollOff

/**
 * Integer codes used by Enigma2 in lamedb (enum values of eDVBFrontendParametersSatellite /
 * Terrestrial / Cable). Unknown codes decode to a neutral value; the original token is kept by
 * [TokenPatcher] so it is written back unchanged.
 */
internal object Enigma2Codes {
    class Table<T>(vararg pairs: Pair<Int, T>, private val fallback: T) {
        private val byCode = pairs.toMap()
        private val byValue = pairs.associate { it.second to it.first }
        fun decode(code: Int): T = byCode[code] ?: fallback
        fun encode(value: T): Int = byValue[value] ?: byValue[fallback] ?: 0
        fun isKnown(code: Int) = code in byCode
    }

    val polarization = Table(0 to Polarization.HORIZONTAL, 1 to Polarization.VERTICAL, 2 to Polarization.CIRCULAR_LEFT, 3 to Polarization.CIRCULAR_RIGHT, fallback = Polarization.HORIZONTAL)

    val satFec = Table(
        0 to CodeRate.AUTO, 1 to CodeRate.R1_2, 2 to CodeRate.R2_3, 3 to CodeRate.R3_4, 4 to CodeRate.R5_6,
        5 to CodeRate.R7_8, 6 to CodeRate.R8_9, 7 to CodeRate.R3_5, 8 to CodeRate.R4_5, 9 to CodeRate.R9_10,
        10 to CodeRate.R6_7, 15 to CodeRate.NONE, fallback = CodeRate.AUTO,
    )

    val inversion = Table(0 to Inversion.OFF, 1 to Inversion.ON, 2 to Inversion.AUTO, fallback = Inversion.AUTO)

    val satSystem = Table(0 to DeliverySystem.DVB_S, 1 to DeliverySystem.DVB_S2, fallback = DeliverySystem.DVB_S)

    val satModulation = Table(
        0 to Modulation.AUTO, 1 to Modulation.QPSK, 2 to Modulation.PSK8, 3 to Modulation.QAM16,
        4 to Modulation.APSK16, 5 to Modulation.APSK32, fallback = Modulation.AUTO,
    )

    val rollOff = Table(0 to RollOff.R0_35, 1 to RollOff.R0_25, 2 to RollOff.R0_20, 3 to RollOff.AUTO, fallback = RollOff.AUTO)

    val pilot = Table(0 to Pilot.OFF, 1 to Pilot.ON, 2 to Pilot.AUTO, fallback = Pilot.AUTO)

    val plsMode = Table(0 to PlsMode.ROOT, 1 to PlsMode.GOLD, 2 to PlsMode.COMBO, fallback = PlsMode.ROOT)

    val terFec = Table(
        0 to CodeRate.R1_2, 1 to CodeRate.R2_3, 2 to CodeRate.R3_4, 3 to CodeRate.R5_6, 4 to CodeRate.R7_8,
        5 to CodeRate.AUTO, 6 to CodeRate.R6_7, 7 to CodeRate.R8_9, fallback = CodeRate.AUTO,
    )

    val terModulation = Table(0 to Modulation.QPSK, 1 to Modulation.QAM16, 2 to Modulation.QAM64, 3 to Modulation.AUTO, 4 to Modulation.QAM256, fallback = Modulation.AUTO)

    /** Legacy bandwidth enum; newer images store the bandwidth directly in Hz. */
    val terBandwidthHz = mapOf(0 to 8_000_000, 1 to 7_000_000, 2 to 6_000_000, 4 to 5_000_000, 5 to 1_712_000, 6 to 10_000_000)

    val cabModulation = Table(0 to Modulation.AUTO, 1 to Modulation.QAM16, 2 to Modulation.QAM32, 3 to Modulation.QAM64, 4 to Modulation.QAM128, 5 to Modulation.QAM256, fallback = Modulation.AUTO)

    val cabFec = Table(
        0 to CodeRate.AUTO, 1 to CodeRate.R1_2, 2 to CodeRate.R2_3, 3 to CodeRate.R3_4, 4 to CodeRate.R5_6,
        5 to CodeRate.R7_8, 6 to CodeRate.R8_9, 7 to CodeRate.R3_5, 8 to CodeRate.R4_5, 9 to CodeRate.R9_10,
        15 to CodeRate.NONE, fallback = CodeRate.AUTO,
    )

    /** lamedb stores West as negative tenths; some tools write 3600 − x instead. */
    fun orbital(token: String): OrbitalPosition = OrbitalPosition.fromUnsignedTenths(token.trim().toInt())

    /** Input stream id: -1 (or its unsigned form) means "no stream id filter". */
    fun streamId(token: String): Int? {
        val v = token.trim().toLong()
        return if (v < 0 || v == 0xFFFFFFFFL || v > 255) null else v.toInt()
    }

    /** Enigma2 cached PID types (eDVBService::cacheID). Only the ones mapped into the model are listed. */
    const val C_VPID = 0x00
    const val C_MPEG_APID = 0x01
    const val C_TPID = 0x02
    const val C_PCRPID = 0x03
    const val C_AC3PID = 0x04
    const val C_VTYPE = 0x05
    const val C_SUBTITLE = 0x09
    const val C_AACHE_APID = 0x0A
    const val C_DDP_PID = 0x0B
    const val C_AAC_APID = 0x0C

    /** dxDontshow flag in the "f:" field. */
    const val FLAG_HIDDEN = 0x02
}
