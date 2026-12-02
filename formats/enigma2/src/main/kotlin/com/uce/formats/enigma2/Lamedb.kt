package com.uce.formats.enigma2

import com.uce.core.engine.format.FormatException
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import com.uce.core.model.Transponder

/**
 * lamedb ("eDVB services /4/" and "/5/") parser and v4 writer.
 *
 * Identifiers:
 *   transponder id = "t:<namespace>:<tsid>:<onid>" (hex)
 *   service id     = "s:<sid>:<namespace>:<tsid>:<onid>" (hex)
 * These mirror Enigma2's own keys, so bouquet references resolve exactly like on the receiver.
 */
internal object Lamedb {
    const val X_NAMESPACE = "e2.ns"
    const val X_TYPE = "e2.type"
    const val X_PARAMS = "e2.params"
    const val X_KEY_LINE = "e2.keyLine"
    const val X_PARAM_LINE = "e2.paramLine"
    const val X_ORBITAL = "e2.orbital"
    const val X_LINE1 = "e2.line1"
    const val X_DATA = "e2.data"
    const val X_NUMBER = "e2.number"
    const val X_EXTRA_FIELDS = "e2.extraFields"

    const val F_HEADER = "e2.lamedb.header"
    const val F_TRAILER = "e2.lamedb.trailer"
    const val F_EOL = "e2.lamedb.eol"
    const val F_CHARSET = "e2.lamedb.charset"
    const val F_VERSION = "e2.lamedb.version"
    const val F_COMMENTS = "e2.lamedb.comments"
    const val F_NO_FINAL_EOL = "e2.lamedb.noFinalEol"

    fun transponderId(ns: Long, tsid: Int, onid: Int) = "t:%08x:%04x:%04x".format(ns, tsid, onid)
    fun serviceId(sid: Int, ns: Long, tsid: Int, onid: Int) = "s:%04x:%08x:%04x:%04x".format(sid, ns, tsid, onid)

    class Content(
        val version: Int,
        val transponders: List<Transponder>,
        val orbitals: Map<String, OrbitalPosition>,
        val services: List<Service>,
        val fileExtras: Map<String, String>,
        val warnings: List<String>,
    )

    fun versionOf(text: String): Int? =
        Regex("^﻿?eDVB services /(\\d+)/").find(text)?.groupValues?.get(1)?.toIntOrNull()

    fun parse(text: String): Content = when (val v = versionOf(text)) {
        4 -> parseV4(text)
        5 -> parseV5(text)
        null -> throw FormatException("Not a lamedb file (missing 'eDVB services /N/' header)")
        else -> throw FormatException("lamedb version $v is not supported")
    }

    private fun eolOf(text: String) = if (text.contains("\r\n")) "\r\n" else "\n"

    // ---------------------------------------------------------------- v4

    private fun parseV4(text: String): Content {
        val eol = eolOf(text)
        val lines = text.split(eol)
        val warnings = ArrayList<String>()
        var i = 0
        fun next(what: String): String {
            if (i >= lines.size) throw FormatException("Unexpected end of file while reading $what")
            return lines[i++]
        }
        val header = next("header")
        if (next("transponders section").trim() != "transponders") throw FormatException("Expected 'transponders' on line 2")

        val transponders = ArrayList<Transponder>()
        val orbitals = HashMap<String, OrbitalPosition>()
        val seenT = HashSet<String>()
        while (true) {
            val keyLine = next("transponder")
            if (keyLine.trim() == "end") break
            val key = keyLine.trim().split(':')
            if (key.size < 3) throw FormatException("Bad transponder key at line $i: '$keyLine'")
            val ns = key[0].toLongOrNull(16) ?: throw FormatException("Bad namespace at line $i")
            val tsid = key[1].toIntOrNull(16) ?: throw FormatException("Bad TSID at line $i")
            val onid = key[2].toIntOrNull(16) ?: throw FormatException("Bad ONID at line $i")
            val paramLine = next("transponder parameters")
            val trimmed = paramLine.trimStart()
            if (trimmed.length < 3 || trimmed[1] != ' ') throw FormatException("Bad transponder parameter line ${i}: '$paramLine'")
            val type = trimmed[0]
            val params = trimmed.substring(2).trim()
            if (next("transponder terminator").trim() != "/") throw FormatException("Missing '/' after transponder at line $i")
            var id = transponderId(ns, tsid, onid)
            if (!seenT.add(id)) { warnings += "Duplicate transponder $id; kept both"; id += "#${transponders.size}" ; seenT += id }
            transponders += makeTransponder(id, ns, tsid, onid, type, params, keyLine, paramLine, orbitals)
        }
        if (next("services section").trim() != "services") throw FormatException("Expected 'services' after transponders")

        val services = ArrayList<Service>()
        val seenS = HashSet<String>()
        while (true) {
            val line1 = next("service")
            if (line1.trim() == "end") break
            val name = next("service name")
            val data = next("service data")
            val svc = makeService(line1, name, data, warnings)
            var s = svc
            if (!seenS.add(s.id)) { warnings += "Duplicate service ${s.id} ('${s.name}'); kept both"; s = s.copy(id = s.id + "#${services.size}"); seenS += s.id }
            services += s
        }
        val trailer = lines.drop(i).joinToString(eol)
        val known = transponders.map { it.id }.toSet()
        services.filter { it.transponderId !in known }.forEach { warnings += "Service '${it.name}' references unknown transponder ${it.transponderId}" }
        return Content(
            4, transponders, orbitals, services,
            buildMap {
                put(F_HEADER, header); put(F_TRAILER, trailer); put(F_EOL, eol); put(F_VERSION, "4")
                if (trailer.isEmpty() && !text.endsWith(eol)) put(F_NO_FINAL_EOL, "1")
            },
            warnings,
        )
    }

    private fun makeTransponder(
        id: String, ns: Long, tsid: Int, onid: Int, type: Char, params: String,
        keyLine: String?, paramLine: String?, orbitals: MutableMap<String, OrbitalPosition>,
    ): Transponder {
        val decoded = TuningCodec.decode(type, params)
        val extras = buildMap {
            put(X_NAMESPACE, "%08x".format(ns))
            put(X_TYPE, type.toString())
            put(X_PARAMS, params)
            keyLine?.let { put(X_KEY_LINE, it) }
            paramLine?.let { put(X_PARAM_LINE, it) }
        }
        decoded.orbital?.let { orbitals[id] = it }
        return Transponder(
            id = id,
            satelliteId = decoded.orbital?.let { satelliteId(it) },
            transportStreamId = tsid,
            originalNetworkId = onid,
            tuning = decoded.tuning,
            extras = extras,
        )
    }

    fun satelliteId(p: OrbitalPosition) = "sat:${p.tenthsEast}"

    private fun makeService(line1: String, name: String, data: String, warnings: MutableList<String>): Service {
        val f = line1.trim().split(':')
        if (f.size < 6) throw FormatException("Bad service line: '$line1'")
        val sid = f[0].toIntOrNull(16) ?: throw FormatException("Bad SID in '$line1'")
        val ns = f[1].toLongOrNull(16) ?: throw FormatException("Bad namespace in '$line1'")
        val tsid = f[2].toIntOrNull(16) ?: throw FormatException("Bad TSID in '$line1'")
        val onid = f[3].toIntOrNull(16) ?: throw FormatException("Bad ONID in '$line1'")
        val type = f[4].toIntOrNull() ?: throw FormatException("Bad service type in '$line1'")
        val number = f[5].toIntOrNull() ?: 0
        val parsed = ServiceData.parse(data)
        if (parsed.unknown.isNotEmpty()) warnings += "Service '$name': kept ${parsed.unknown.size} unknown data token(s) verbatim"
        return Service(
            id = serviceId(sid, ns, tsid, onid),
            transponderId = transponderId(ns, tsid, onid),
            serviceId = sid,
            serviceType = type,
            name = name,
            provider = parsed.provider,
            pids = parsed.pids,
            caSystemIds = parsed.caids,
            hidden = parsed.hidden,
            extras = buildMap {
                put(X_LINE1, line1)
                put(X_DATA, data)
                put(X_NUMBER, number.toString())
                if (f.size > 6) put(X_EXTRA_FIELDS, f.drop(6).joinToString(":"))
            },
        )
    }

    // ---------------------------------------------------------------- v5 (read only)

    private fun parseV5(text: String): Content {
        val eol = eolOf(text)
        val lines = text.split(eol)
        val warnings = ArrayList<String>()
        val transponders = ArrayList<Transponder>()
        val orbitals = HashMap<String, OrbitalPosition>()
        val services = ArrayList<Service>()
        val comments = ArrayList<String>()
        for ((index, line) in lines.withIndex()) {
            if (index == 0 || line.isBlank()) continue
            when {
                line.startsWith("#") -> comments += line
                line.startsWith("t:") -> {
                    val comma = line.indexOf(',')
                    if (comma < 0) throw FormatException("Bad v5 transponder line ${index + 1}")
                    val key = line.substring(2, comma).split(':')
                    if (key.size < 3) throw FormatException("Bad v5 transponder key at line ${index + 1}")
                    val ns = key[0].toLong(16); val tsid = key[1].toInt(16); val onid = key[2].toInt(16)
                    val fe = line.substring(comma + 1)
                    if (fe.length < 3 || fe[1] != ':') throw FormatException("Bad v5 front-end data at line ${index + 1}")
                    transponders += makeTransponder(transponderId(ns, tsid, onid), ns, tsid, onid, fe[0], fe.substring(2), null, null, orbitals)
                }
                line.startsWith("s:") -> {
                    val comma = line.indexOf(',')
                    if (comma < 0) throw FormatException("Bad v5 service line ${index + 1}")
                    val head = line.substring(2, comma)
                    val rest = line.substring(comma + 1)
                    if (!rest.startsWith("\"")) throw FormatException("v5 service name must be quoted (line ${index + 1})")
                    val close = rest.indexOf("\",", 1).let { if (it < 0 && rest.endsWith("\"")) rest.length - 1 else it }
                    if (close < 1) throw FormatException("Unterminated v5 service name (line ${index + 1})")
                    val name = rest.substring(1, close)
                    val data = if (close + 2 <= rest.length) rest.substring(minOf(rest.length, close + 2)) else ""
                    services += makeService(head, name, data, warnings)
                }
                else -> warnings += "Ignored unrecognised v5 line ${index + 1}"
            }
        }
        return Content(5, transponders, orbitals, services, mapOf(F_HEADER to lines.first(), F_EOL to eol, F_VERSION to "5", F_COMMENTS to comments.joinToString("\n")), warnings)
    }

    // ---------------------------------------------------------------- v4 writer

    fun writeV4(
        transponders: List<Transponder>,
        orbitalOf: (Transponder) -> OrbitalPosition?,
        services: List<Service>,
        fileExtras: Map<String, String>,
    ): String {
        val eol = fileExtras[F_EOL] ?: "\n"
        val sb = StringBuilder()
        fun line(s: String) { sb.append(s).append(eol) }
        line(fileExtras[F_HEADER]?.takeIf { versionOf(it) == 4 } ?: "eDVB services /4/")
        line("transponders")
        val nsByTransponder = HashMap<String, Long>()
        for (t in transponders) {
            val ns = t.extras[X_NAMESPACE]?.toLong(16) ?: throw FormatException("Transponder ${t.id} has no Enigma2 namespace")
            nsByTransponder[t.id] = ns
            val tsid = t.transportStreamId ?: 0
            val onid = t.originalNetworkId ?: 0
            val canonicalKey = "%08x:%04x:%04x".format(ns, tsid, onid)
            val rawKey = t.extras[X_KEY_LINE]
            line(if (rawKey != null && rawKey.trim().split(':').let { k -> k.size >= 3 && k[0].toLongOrNull(16) == ns && k[1].toIntOrNull(16) == tsid && k[2].toIntOrNull(16) == onid }) rawKey else canonicalKey)
            val type = t.extras[X_TYPE]?.firstOrNull() ?: when (t.tuning) {
                is SatelliteTuning -> 's'
                is com.uce.core.model.TerrestrialTuning -> 't'
                is com.uce.core.model.CableTuning -> 'c'
                else -> throw FormatException("Unsupported transponder type for ${t.id}")
            }
            val rawParams = t.extras[X_PARAMS]
            val params = TuningCodec.encode(type, t.tuning, orbitalOf(t), rawParams)
            val rawParamLine = t.extras[X_PARAM_LINE]
            line(if (rawParamLine != null && params == rawParams) rawParamLine else "\t$type $params")
            line("/")
        }
        line("end")
        line("services")
        val byId = transponders.associateBy { it.id }
        for (s in services) {
            val t = byId[s.transponderId]
            val ns = t?.let { nsByTransponder[it.id] } ?: s.extras[X_LINE1]?.split(':')?.getOrNull(1)?.toLongOrNull(16)
                ?: throw FormatException("Service '${s.name}' has no transponder")
            val tsid = t?.transportStreamId ?: s.extras[X_LINE1]!!.split(':')[2].toInt(16)
            val onid = t?.originalNetworkId ?: s.extras[X_LINE1]!!.split(':')[3].toInt(16)
            val number = s.extras[X_NUMBER]?.toIntOrNull() ?: 0
            val extraFields = s.extras[X_EXTRA_FIELDS]?.let { ":$it" } ?: ""
            val canonical = "%04x:%08x:%04x:%04x:%d:%d".format(s.serviceId, ns, tsid, onid, s.serviceType, number) + extraFields
            val raw = s.extras[X_LINE1]
            val rawMatches = raw != null && raw.trim().split(':').let { f ->
                f.size >= 6 && f[0].toIntOrNull(16) == s.serviceId && f[1].toLongOrNull(16) == ns && f[2].toIntOrNull(16) == tsid &&
                    f[3].toIntOrNull(16) == onid && f[4].toIntOrNull() == s.serviceType
            }
            line(if (rawMatches) raw!! else canonical)
            line(s.name.replace("\r", " ").replace("\n", " "))
            line(ServiceData.encode(s, s.extras[X_DATA]))
        }
        if (fileExtras[F_NO_FINAL_EOL] == "1" && fileExtras[F_TRAILER].isNullOrEmpty()) {
            sb.append("end")
            return sb.toString()
        }
        line("end")
        // The trailer is everything after the services 'end' line, already including its own line breaks.
        val trailer = fileExtras[F_TRAILER]
        if (trailer != null) {
            sb.append(trailer)
        } else {
            sb.append("Have a lot of bugs!").append(eol)
        }
        return sb.toString()
    }
}
