package com.uce.formats.enigma2

import com.uce.core.engine.format.FormatException
import com.uce.core.model.CableTuning
import com.uce.core.model.DeliverySystem
import com.uce.core.model.Modulation
import com.uce.core.model.OpaqueTuning
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.PlsMode
import com.uce.core.model.RollOff
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.T2miParams
import com.uce.core.model.TerrestrialTuning
import com.uce.core.model.TuningParams
import com.uce.formats.enigma2.Enigma2Codes as C

/** Decoded front-end line of one lamedb transponder. */
internal data class DecodedTuning(val tuning: TuningParams, val orbital: OrbitalPosition?)

/**
 * Converts the colon-separated front-end parameters of lamedb ("s 11766000:27500000:1:4:192:2:0")
 * to and from the universal tuning model.
 *
 * Writing is *patch based*: starting from the original tokens, a token is replaced only when the
 * value it decodes to differs from the model. Unknown codes, extra trailing tokens and
 * non-canonical spellings (e.g. 3530 instead of -70) therefore survive unchanged.
 */
internal object TuningCodec {

    fun decode(type: Char, params: String): DecodedTuning {
        val t = params.split(':').map { it.trim() }
        try {
            return when (type) {
                's' -> decodeSat(t)
                't' -> decodeTer(t)
                'c' -> decodeCab(t)
                else -> DecodedTuning(OpaqueTuning("$type $params"), null)
            }
        } catch (e: NumberFormatException) {
            throw FormatException("Malformed '$type' parameters: $params", e)
        } catch (e: IndexOutOfBoundsException) {
            throw FormatException("Too few '$type' parameters: $params", e)
        }
    }

    private fun decodeSat(t: List<String>): DecodedTuning {
        if (t.size < 7) throw FormatException("Satellite transponder needs at least 7 parameters, got ${t.size}")
        val system = if (t.size > 7) C.satSystem.decode(t[7].toInt()) else DeliverySystem.DVB_S
        val t2mi = if (t.size > 15) {
            val plp = t[14].toLong()
            if (plp in 0..255) T2miParams(plp.toInt(), t[15].toInt()) else null
        } else null
        val tuning = SatelliteTuning(
            frequencyKHz = t[0].toInt(),
            symbolRate = t[1].toInt(),
            polarization = C.polarization.decode(t[2].toInt()),
            fec = C.satFec.decode(t[3].toInt()),
            system = system,
            modulation = if (t.size > 8) C.satModulation.decode(t[8].toInt()) else Modulation.QPSK,
            rollOff = if (t.size > 9) C.rollOff.decode(t[9].toInt()) else null,
            pilot = if (t.size > 10) C.pilot.decode(t[10].toInt()) else null,
            inversion = C.inversion.decode(t[5].toInt()),
            streamId = if (t.size > 11) C.streamId(t[11]) else null,
            plsCode = if (t.size > 12) t[12].toInt() else null,
            plsMode = if (t.size > 13) C.plsMode.decode(t[13].toInt()) else null,
            t2mi = t2mi,
        )
        return DecodedTuning(tuning, C.orbital(t[4]))
    }

    private fun terBandwidth(token: String): Int? {
        val v = token.toInt()
        return if (v > 1000) v else C.terBandwidthHz[v]
    }

    private fun decodeTer(t: List<String>): DecodedTuning {
        if (t.size < 9) throw FormatException("Terrestrial transponder needs at least 9 parameters, got ${t.size}")
        val tuning = TerrestrialTuning(
            frequencyHz = t[0].toLong(),
            bandwidthHz = terBandwidth(t[1]),
            system = if (t.size > 10 && t[10].toInt() == 1) DeliverySystem.DVB_T2 else DeliverySystem.DVB_T,
            modulation = C.terModulation.decode(t[4].toInt()),
            codeRateHp = C.terFec.decode(t[2].toInt()),
            codeRateLp = C.terFec.decode(t[3].toInt()),
            plpId = if (t.size > 11) t[11].toLong().takeIf { it in 0..255 }?.toInt() else null,
        )
        return DecodedTuning(tuning, null)
    }

    private fun decodeCab(t: List<String>): DecodedTuning {
        if (t.size < 5) throw FormatException("Cable transponder needs at least 5 parameters, got ${t.size}")
        val tuning = CableTuning(
            frequencyKHz = t[0].toInt(),
            symbolRate = t[1].toInt(),
            inversion = C.inversion.decode(t[2].toInt()),
            modulation = C.cabModulation.decode(t[3].toInt()),
            fecInner = C.cabFec.decode(t[4].toInt()),
            system = DeliverySystem.DVB_C,
        )
        return DecodedTuning(tuning, null)
    }

    /** Normalised value of token [i] of a [type] line, used to decide whether a raw token can be kept. */
    private fun norm(type: Char, i: Int, token: String): Any = runCatching<Any> {
        when (type) {
            's' -> when (i) {
                2 -> C.polarization.decode(token.toInt())
                3 -> C.satFec.decode(token.toInt())
                4 -> C.orbital(token)
                5 -> C.inversion.decode(token.toInt())
                7 -> C.satSystem.decode(token.toInt())
                8 -> C.satModulation.decode(token.toInt())
                9 -> C.rollOff.decode(token.toInt())
                10 -> C.pilot.decode(token.toInt())
                11 -> C.streamId(token) ?: "none"
                13 -> C.plsMode.decode(token.toInt())
                14 -> token.toLong().takeIf { it in 0..255 } ?: "none"
                else -> token.trim().toLong()
            }
            't' -> when (i) {
                1 -> terBandwidth(token) ?: "auto"
                2, 3 -> C.terFec.decode(token.toInt())
                4 -> C.terModulation.decode(token.toInt())
                8 -> C.inversion.decode(token.toInt())
                10 -> if (token.toInt() == 1) DeliverySystem.DVB_T2 else DeliverySystem.DVB_T
                11 -> token.toLong().takeIf { it in 0..255 } ?: "none"
                else -> token.trim().toLong()
            }
            'c' -> when (i) {
                2 -> C.inversion.decode(token.toInt())
                3 -> C.cabModulation.decode(token.toInt())
                4 -> C.cabFec.decode(token.toInt())
                else -> token.trim().toLong()
            }
            else -> token
        }
    }.getOrElse { token }

    /** Encodes [tuning] for a lamedb line of [type], patching [rawParams] (null for new transponders). */
    fun encode(type: Char, tuning: TuningParams, orbital: OrbitalPosition?, rawParams: String?): String {
        val raw = rawParams?.split(':') ?: emptyList()
        if (tuning is OpaqueTuning) return rawParams ?: throw FormatException("Cannot write an uninterpreted transponder without its original data")
        val canonical: List<String> = when (tuning) {
            is SatelliteTuning -> encodeSat(tuning, orbital ?: throw FormatException("Satellite transponder without orbital position"), raw)
            is TerrestrialTuning -> encodeTer(tuning, raw)
            is CableTuning -> encodeCab(tuning, raw)
            else -> throw FormatException("Enigma2 lamedb cannot store ${tuning.system.label} transponders")
        }
        val out = ArrayList<String>(maxOf(canonical.size, raw.size))
        for (i in canonical.indices) {
            out += if (i < raw.size && norm(type, i, raw[i]) == norm(type, i, canonical[i])) raw[i] else canonical[i]
        }
        for (i in canonical.size until raw.size) out += raw[i]
        return out.joinToString(":")
    }

    private fun encodeSat(s: SatelliteTuning, orbital: OrbitalPosition, raw: List<String>): List<String> {
        val needT2mi = s.t2mi != null || raw.size > 14
        val needPls = needT2mi || s.streamId != null || s.plsCode != null || s.plsMode != null || raw.size > 11
        val needS2 = needPls || s.system != DeliverySystem.DVB_S || s.rollOff != null || s.pilot != null ||
            s.modulation != Modulation.QPSK || raw.size > 7
        val t = mutableListOf(
            s.frequencyKHz.toString(),
            s.symbolRate.toString(),
            C.polarization.encode(s.polarization).toString(),
            C.satFec.encode(s.fec).toString(),
            orbital.tenthsEast.toString(),
            C.inversion.encode(s.inversion).toString(),
            raw.getOrNull(6) ?: "0",
        )
        if (needS2) {
            val system = if (s.system == DeliverySystem.DVB_S) DeliverySystem.DVB_S else DeliverySystem.DVB_S2
            t += C.satSystem.encode(system).toString()
            t += C.satModulation.encode(s.modulation).toString()
            t += C.rollOff.encode(s.rollOff ?: RollOff.R0_35).toString()
            t += C.pilot.encode(s.pilot ?: com.uce.core.model.Pilot.AUTO).toString()
        }
        if (needPls) {
            t += (s.streamId ?: -1).toString()
            t += (s.plsCode ?: 0).toString()
            t += C.plsMode.encode(s.plsMode ?: PlsMode.GOLD).toString()
        }
        if (needT2mi) {
            t += (s.t2mi?.plpId ?: -1).toString()
            t += (s.t2mi?.pid ?: raw.getOrNull(15)?.toIntOrNull() ?: 4096).toString()
        }
        return t
    }

    private fun encodeTer(s: TerrestrialTuning, raw: List<String>): List<String> {
        val defaults = listOf("0", "3", "5", "5", "3", "2", "4", "4", "2", "0", "0", "-1")
        val t = MutableList(maxOf(12, raw.size)) { raw.getOrNull(it) ?: defaults.getOrElse(it) { "0" } }
        t[0] = s.frequencyHz.toString()
        val rawBw = raw.getOrNull(1)?.toIntOrNull()
        t[1] = when {
            s.bandwidthHz == null -> "3"
            rawBw != null && rawBw > 1000 -> s.bandwidthHz.toString()
            else -> C.terBandwidthHz.entries.firstOrNull { it.value == s.bandwidthHz }?.key?.toString() ?: s.bandwidthHz.toString()
        }
        t[2] = C.terFec.encode(s.codeRateHp).toString()
        t[3] = C.terFec.encode(s.codeRateLp).toString()
        t[4] = C.terModulation.encode(s.modulation).toString()
        t[10] = if (s.system == DeliverySystem.DVB_T2) "1" else "0"
        t[11] = (s.plpId ?: -1).toString()
        val needed = if (s.system == DeliverySystem.DVB_T2 || s.plpId != null) 12 else 9
        val length = if (raw.isEmpty()) 12 else maxOf(raw.size, needed)
        return t.subList(0, length)
    }

    private fun encodeCab(s: CableTuning, raw: List<String>): List<String> {
        val defaults = listOf("0", "0", "2", "0", "0", "0", "0")
        val t = MutableList(maxOf(7, raw.size)) { raw.getOrNull(it) ?: defaults.getOrElse(it) { "0" } }
        t[0] = s.frequencyKHz.toString()
        t[1] = s.symbolRate.toString()
        t[2] = C.inversion.encode(s.inversion).toString()
        t[3] = C.cabModulation.encode(s.modulation).toString()
        t[4] = C.cabFec.encode(s.fecInner).toString()
        return if (raw.isNotEmpty()) t.subList(0, maxOf(raw.size, 5)) else t
    }
}
