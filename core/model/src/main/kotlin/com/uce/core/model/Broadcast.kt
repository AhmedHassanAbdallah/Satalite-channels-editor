package com.uce.core.model

/**
 * Broadcast-level enumerations shared by every format.
 *
 * Satellite, terrestrial, cable and IP delivery are modelled as separate tuning types
 * ([SatelliteTuning], [TerrestrialTuning], [CableTuning], [IpTuning]) so that frequency
 * fields of different systems are never mixed.
 */
enum class DeliveryFamily { SATELLITE, TERRESTRIAL, CABLE, IP, OTHER }

enum class DeliverySystem(val family: DeliveryFamily, val label: String) {
    DVB_S(DeliveryFamily.SATELLITE, "DVB-S"),
    DVB_S2(DeliveryFamily.SATELLITE, "DVB-S2"),
    DVB_S2X(DeliveryFamily.SATELLITE, "DVB-S2X"),
    DVB_T(DeliveryFamily.TERRESTRIAL, "DVB-T"),
    DVB_T2(DeliveryFamily.TERRESTRIAL, "DVB-T2"),
    ISDB_T(DeliveryFamily.TERRESTRIAL, "ISDB-T"),
    DVB_C(DeliveryFamily.CABLE, "DVB-C"),
    DVB_C2(DeliveryFamily.CABLE, "DVB-C2"),
    IPTV(DeliveryFamily.IP, "IPTV"),
    /** A delivery system the app does not model (e.g. ATSC); its data is kept verbatim. */
    OTHER(DeliveryFamily.OTHER, "Other"),
}

enum class Polarization(val shortLabel: String) {
    HORIZONTAL("H"), VERTICAL("V"), CIRCULAR_LEFT("L"), CIRCULAR_RIGHT("R")
}

enum class CodeRate(val label: String) {
    AUTO("Auto"), R1_2("1/2"), R2_3("2/3"), R3_4("3/4"), R5_6("5/6"), R7_8("7/8"),
    R8_9("8/9"), R3_5("3/5"), R4_5("4/5"), R9_10("9/10"), R6_7("6/7"), NONE("None")
}

enum class Modulation(val label: String) {
    AUTO("Auto"), QPSK("QPSK"), PSK8("8PSK"), APSK16("16APSK"), APSK32("32APSK"),
    QAM16("QAM16"), QAM32("QAM32"), QAM64("QAM64"), QAM128("QAM128"), QAM256("QAM256"),
    QAM4096("QAM4096")
}

enum class RollOff(val label: String) { R0_35("0.35"), R0_25("0.25"), R0_20("0.20"), AUTO("Auto") }

enum class Pilot { OFF, ON, AUTO }

enum class Inversion { OFF, ON, AUTO }

/** DVB-S2 Physical Layer Scrambling mode. */
enum class PlsMode { ROOT, GOLD, COMBO }

/**
 * Orbital position in tenths of a degree, East positive, West negative
 * (19.2°E = 192, 7.0°W = -70). Range −180.0° … +180.0°.
 */
@JvmInline
value class OrbitalPosition(val tenthsEast: Int) : Comparable<OrbitalPosition> {
    init {
        require(tenthsEast in -1800..1800) { "Orbital position out of range: $tenthsEast" }
    }

    val degreesEast: Double get() = tenthsEast / 10.0

    fun label(): String {
        val abs = kotlin.math.abs(tenthsEast)
        val text = "${abs / 10}.${abs % 10}°"
        return if (tenthsEast >= 0) "${text}E" else "${text}W"
    }

    override fun compareTo(other: OrbitalPosition): Int = tenthsEast.compareTo(other.tenthsEast)

    override fun toString(): String = label()

    companion object {
        /** Parses "7W", "7.0W", "19.2E", "26°E", "-70" (tenths) or "192" (tenths). */
        fun parse(text: String): OrbitalPosition {
            val t = text.trim().uppercase().replace("°", "").replace(" ", "")
            val dir = t.lastOrNull()
            return when (dir) {
                'E', 'W' -> {
                    val value = t.dropLast(1).toBigDecimal()
                    val tenths = value.movePointRight(1).toInt()
                    OrbitalPosition(if (dir == 'W') -tenths else tenths)
                }
                else -> OrbitalPosition(t.toInt())
            }
        }

        /** Some receivers store West positions as 3600 - x (e.g. 3530 for 7.0°W). */
        fun fromUnsignedTenths(value: Int): OrbitalPosition =
            OrbitalPosition(if (value > 1800) value - 3600 else value)
    }
}

/** DVB identity of a service: original_network_id / transport_stream_id / service_id. */
data class DvbTriplet(val onid: Int, val tsid: Int, val sid: Int) {
    init {
        require(onid in 0..0xFFFF && tsid in 0..0xFFFF && sid in 0..0xFFFF) { "DVB ids must be 16-bit: $this" }
    }

    override fun toString(): String = "%04X:%04X:%04X".format(onid, tsid, sid)
}
