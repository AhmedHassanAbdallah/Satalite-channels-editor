package com.uce.formats.enigma2

import com.uce.core.model.AudioCodec
import com.uce.core.model.AudioStream
import com.uce.core.model.Service
import com.uce.core.model.ServicePids
import com.uce.formats.enigma2.Enigma2Codes as C

/**
 * The third line of a lamedb service: "p:Provider,c:000100,c:010101,C:0b00,f:01".
 *  - p: provider name
 *  - c: cached PID, two decimal digits of cache type followed by 4 hex digits of value
 *  - C: CA system id (hex)
 *  - f: service flags (hex); bit 0x02 = hidden (dxDontshow)
 * Unknown keys and unmapped cache types are kept verbatim.
 */
internal data class ParsedServiceData(
    val provider: String?,
    val pids: ServicePids,
    val caids: List<Int>,
    val flags: Int?,
    /** Cache tokens of types the model does not map ("c:060001" …), kept as written. */
    val otherCache: List<String>,
    /** Tokens with unknown keys, kept as written and in order. */
    val unknown: List<String>,
) {
    val hidden: Boolean get() = flags != null && (flags and C.FLAG_HIDDEN) != 0
}

internal object ServiceData {

    private fun cacheType(digits: String): Int? =
        digits.toIntOrNull() ?: digits.toIntOrNull(16) // Enigma2 writes %02d; some editors write hex

    fun parse(line: String): ParsedServiceData {
        var provider: String? = null
        var video: Int? = null; var vtype: Int? = null; var pcr: Int? = null; var tpid: Int? = null; var sub: Int? = null
        val audio = ArrayList<AudioStream>()
        val caids = ArrayList<Int>()
        var flags: Int? = null
        val otherCache = ArrayList<String>()
        val unknown = ArrayList<String>()
        if (line.isNotEmpty()) for (token in line.split(',')) {
            if (token.length < 2 || token[1] != ':') { unknown += token; continue }
            val value = token.substring(2)
            when (token[0]) {
                'p' -> provider = value
                'c' -> {
                    val type = if (value.length == 6) cacheType(value.substring(0, 2)) else null
                    val v = if (value.length == 6) value.substring(2).toIntOrNull(16) else null
                    if (type == null || v == null) { otherCache += token; continue }
                    when (type) {
                        C.C_VPID -> video = v
                        C.C_VTYPE -> vtype = v
                        C.C_PCRPID -> pcr = v
                        C.C_TPID -> tpid = v
                        C.C_SUBTITLE -> sub = v
                        C.C_MPEG_APID -> audio += AudioStream(v, AudioCodec.MPEG)
                        C.C_AC3PID -> audio += AudioStream(v, AudioCodec.AC3)
                        C.C_DDP_PID -> audio += AudioStream(v, AudioCodec.EAC3)
                        C.C_AACHE_APID -> audio += AudioStream(v, AudioCodec.HEAAC)
                        C.C_AAC_APID -> audio += AudioStream(v, AudioCodec.AAC)
                        else -> otherCache += token
                    }
                }
                'C' -> value.toIntOrNull(16)?.let { caids += it } ?: run { unknown += token }
                'f' -> value.toIntOrNull(16)?.let { flags = it } ?: run { unknown += token }
                else -> unknown += token
            }
        }
        return ParsedServiceData(provider, ServicePids(video, vtype, pcr, null, audio, sub, tpid), caids, flags, otherCache, unknown)
    }

    private fun audioType(codec: AudioCodec): Int? = when (codec) {
        AudioCodec.MPEG -> C.C_MPEG_APID
        AudioCodec.AC3 -> C.C_AC3PID
        AudioCodec.EAC3 -> C.C_DDP_PID
        AudioCodec.HEAAC -> C.C_AACHE_APID
        AudioCodec.AAC -> C.C_AAC_APID
        else -> null
    }

    /**
     * Encodes the data line for [service]. When the original line ([raw]) decodes to exactly the
     * same content, it is returned unchanged (byte-exact round trip).
     */
    fun encode(service: Service, raw: String?): String {
        val original = raw?.let { parse(it) }
        if (original != null && raw != null &&
            original.provider == service.provider &&
            original.pids == service.pids.copy(pmt = null) &&
            original.caids == service.caSystemIds &&
            original.hidden == service.hidden
        ) return raw

        val tokens = ArrayList<String>()
        service.provider?.let { tokens += "p:" + it.replace(",", " ").replace("\n", " ") }
        val cache = sortedMapOf<Int, Int>()
        service.pids.video?.let { cache[C.C_VPID] = it }
        service.pids.videoType?.let { cache[C.C_VTYPE] = it }
        service.pids.pcr?.let { cache[C.C_PCRPID] = it }
        service.pids.teletext?.let { cache[C.C_TPID] = it }
        service.pids.subtitle?.let { cache[C.C_SUBTITLE] = it }
        service.pids.audio.forEach { a -> audioType(a.codec)?.let { t -> cache.putIfAbsent(t, a.pid) } }
        cache.forEach { (type, value) -> tokens += "c:%02d%04x".format(type, value) }
        original?.otherCache?.let { tokens += it }
        service.caSystemIds.forEach { tokens += "C:%04x".format(it) }
        val baseFlags = (original?.flags ?: 0) and C.FLAG_HIDDEN.inv()
        val flags = baseFlags or (if (service.hidden) C.FLAG_HIDDEN else 0)
        if (flags != 0 || original?.flags != null) tokens += "f:%02x".format(flags)
        original?.unknown?.let { tokens += it }
        return tokens.joinToString(",")
    }
}
