package com.uce.formats.gx

import com.uce.core.engine.format.DetectionResult
import com.uce.core.engine.format.Evidence
import com.uce.core.engine.format.FormatAdapter
import com.uce.core.engine.format.FormatCapabilities
import com.uce.core.engine.format.FormatDescriptor
import com.uce.core.engine.format.FormatException
import com.uce.core.engine.format.ReadResult
import com.uce.core.engine.format.SupportLevel
import com.uce.core.engine.format.WriteResult
import com.uce.core.engine.io.SourceBundle
import com.uce.core.engine.io.SourceFile
import com.uce.core.engine.probe.ProbeReport
import com.uce.core.model.AudioCodec
import com.uce.core.model.AudioStream
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ChannelList
import com.uce.core.model.CodeRate
import com.uce.core.model.DeliveryFamily
import com.uce.core.model.DeliverySystem
import com.uce.core.model.ListContent
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.Satellite
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import com.uce.core.model.ServicePids
import com.uce.core.model.Transponder
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

/**
 * GX-based receivers that export their channel list as "chmax_0.chl": a UTF-8 text file made of
 * JSON objects written back to back — one "index" object, then "fav", "sat", "tp" and "ch" objects.
 *
 * Structure analysed on 4 real files (2 receivers × Arabic/English lists, 4 280–4 898 channels each);
 * every one of them is reproduced byte for byte by this adapter. See docs/formats/gx-chl.md.
 *
 * Writing changes channel names, order, hidden/locked flags, deletions and favourite lists. Satellites
 * and transponders are copied unchanged (editing them is refused).
 */
class GxChlAdapter : FormatAdapter {

    companion object {
        const val ID = "gx.chl"
        private val CAPABILITIES = FormatCapabilities(
            deliveryFamilies = setOf(DeliveryFamily.SATELLITE),
            hiddenFlag = true,
            parentalLock = true,
            favoriteLists = true,
            markers = false,
            radio = true,
            // Longest name in the analysed samples is exactly 44 UTF-8 bytes; the receiver's real limit is unconfirmed.
            maxNameBytes = 44,
        )
        private val KNOWN_TYPES = setOf("index", "fav", "sat", "tp", "ch")
        private const val MAX_BYTES = 32 * 1024 * 1024

        fun serviceId(type: String, index: Int) = if (type == "Radio") "radio:$index" else "tv:$index"
        fun favId(index: Int) = "fav:$index"
        const val MAIN_TV = "main:tv"
        const val MAIN_RADIO = "main:radio"
    }

    override val descriptor = FormatDescriptor(
        id = ID,
        displayName = "GX channel list (chmax_0.chl, JSON)",
        family = "GX (NationalChip) receivers",
        manufacturers = listOf("Receivers on GX chipsets that export 'chmax_0.chl' (sample folder: Chmax)"),
        models = listOf("Chmax (exact models unconfirmed — please report yours)"),
        extensions = listOf("chl"),
        versions = listOf("index Ver 1"),
        level = SupportLevel.WRITE,
        capabilities = CAPABILITIES,
        verification = listOf(
            "formats/gx GxChlAdapterTest: detection, read, byte-exact round trip, edit → export → re-read (synthetic fixture)",
            "Real samples (4 files from the reference archive, kept private): byte-exact round trip and edit cycle, run locally",
            "Not yet loaded back onto a physical receiver (level 4 pending)",
        ),
        documentation = "docs/formats/gx-chl.md",
        notes = listOf(
            "The file does not store the delivery system: transponders show DVB-S unless they carry multistream fields (DVB-S2).",
            "CA is a bit mask; 0 means free-to-air. Individual CA system ids are not stored.",
            "Satellites and transponders are read-only in this version.",
        ),
    )

    // ------------------------------------------------------------------ detection

    private fun candidate(bundle: SourceBundle): SourceFile? =
        bundle.files.firstOrNull { it.name.endsWith(".chl", true) && looksLikeChl(it) } ?: bundle.files.firstOrNull { looksLikeChl(it) }

    private fun looksLikeChl(f: SourceFile): Boolean {
        val head = String(f.head(64), Charsets.UTF_8)
        return head.startsWith("{\"Type\":\"index\"")
    }

    override fun detect(bundle: SourceBundle, probes: Map<String, ProbeReport>): DetectionResult? {
        val f = candidate(bundle) ?: return null
        val head = String(f.head(512), Charsets.UTF_8)
        val evidence = listOf(
            Evidence("Starts with {\"Type\":\"index\"", 60, true),
            Evidence("Index object lists Sat / TP / ChTV / CHRadio / FAV counts", 25, listOf("\"Sat\":", "\"TP\":", "\"ChTV\":", "\"CHRadio\":").all { it in head }),
            Evidence("File extension .chl", 15, f.name.endsWith(".chl", true)),
        )
        val ver = Regex("\"Ver\":(\\d+)").find(head)?.groupValues?.get(1)
        return DetectionResult.fromEvidence(ID, evidence, ver?.let { "Ver $it" }, listOf(f.path))
    }

    // ------------------------------------------------------------------ parsing

    internal class Doc(
        val file: SourceFile,
        val objects: List<RawObject>,
        val index: RawObject,
        val favs: List<RawObject>,
        val sats: List<RawObject>,
        val tps: List<RawObject>,
        val tv: List<RawObject>,
        val radio: List<RawObject>,
        /** True when the object order is index, fav*, sat*, tp*, ch(TV)*, ch(Radio)* with nothing else. */
        val canonical: Boolean,
    )

    private fun decodeUtf8(bytes: ByteArray): String = try {
        Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString()
    } catch (e: CharacterCodingException) {
        throw FormatException("The file is not valid UTF-8 text", e)
    }

    internal fun parse(bundle: SourceBundle): Doc {
        val f = candidate(bundle) ?: throw FormatException("No GX .chl channel file found")
        val bytes = f.bytes()
        if (bytes.size > MAX_BYTES) throw FormatException("File too large")
        val objects = try {
            Json.parseConcatenated(decodeUtf8(bytes))
        } catch (e: JsonException) {
            throw FormatException("Malformed JSON: ${e.message}", e)
        }
        if (objects.isEmpty()) throw FormatException("Empty file")
        val types = objects.map { it.value.string("Type") ?: throw FormatException("Object without Type at offset ${it.offset}") }
        val index = objects.first().takeIf { types[0] == "index" } ?: throw FormatException("First object is not the index")
        val favs = objects.filterIndexed { i, _ -> types[i] == "fav" }
        val sats = objects.filterIndexed { i, _ -> types[i] == "sat" }
        val tps = objects.filterIndexed { i, _ -> types[i] == "tp" }
        val chs = objects.filterIndexed { i, _ -> types[i] == "ch" }
        val tv = chs.filter { it.value.string("TVType") != "Radio" }
        val radio = chs.filter { it.value.string("TVType") == "Radio" }
        val order = types.map { listOf("index", "fav", "sat", "tp", "ch").indexOf(it) }
        val canonical = types.all { it in KNOWN_TYPES } && types.count { it == "index" } == 1 &&
            order.zipWithNext().all { (a, b) -> a <= b } && chs == tv + radio
        return Doc(f, objects, index, favs, sats, tps, tv, radio, canonical)
    }

    // ------------------------------------------------------------------ reading

    override fun read(bundle: SourceBundle): ReadResult {
        val doc = parse(bundle)
        val warnings = ArrayList<String>()
        if (!doc.canonical) warnings += "Unexpected object order or object types; the file can be viewed but not exported."
        val idx = doc.index.value
        listOf("Sat" to doc.sats.size, "TP" to doc.tps.size, "ChTV" to doc.tv.size, "CHRadio" to doc.radio.size, "FAV" to doc.favs.size).forEach { (k, n) ->
            val declared = idx.int(k)
            if (declared != null && declared != n) warnings += "Index says $k=$declared but the file contains $n"
        }

        val satellites = doc.sats.map { r ->
            val o = r.value
            val i = o.int("Index") ?: throw FormatException("Satellite without Index")
            val angle = o.int("Angle") ?: 0
            Satellite(
                id = "sat:$i",
                name = (o.string("Name") ?: "").trimEnd(),
                position = if (angle in 0..3599) OrbitalPosition.fromUnsignedTenths(angle) else OrbitalPosition(0).also { warnings += "Satellite $i has an invalid angle $angle" },
            )
        }
        val transponders = doc.tps.map { r ->
            val o = r.value
            val i = o.int("Index") ?: throw FormatException("Transponder without Index")
            Transponder(
                id = "tp:$i",
                satelliteId = o.int("SatIndex")?.let { "sat:$it" },
                transportStreamId = null,
                originalNetworkId = null,
                tuning = tuningOf(o),
            )
        }
        val services = (doc.tv + doc.radio).map { r -> serviceOf(r.value) }
        val byKey = HashMap<String, Service>()
        services.forEach { s -> byKey.putIfAbsent("${s.serviceType}:${s.transponderId}:${s.serviceId}", s) }

        val lists = ArrayList<ChannelList>()
        lists += ChannelList(MAIN_TV, "TV", ListRole.MAIN, ListContent.TV, doc.tv.map { ListEntry.ServiceRef(serviceId("TV", it.value.int("Index")!!)) })
        lists += ChannelList(MAIN_RADIO, "Radio", ListRole.MAIN, ListContent.RADIO, doc.radio.map { ListEntry.ServiceRef(serviceId("Radio", it.value.int("Index")!!)) })
        for (r in doc.favs) {
            val o = r.value
            val i = o.int("Index") ?: throw FormatException("Favourite list without Index")
            val entries = ArrayList<ListEntry>()
            for ((field, type) in listOf("TVChs" to 1, "RadioChs" to 2)) {
                (o.array(field) ?: emptyList()).forEach { v ->
                    val ref = (v as? JString)?.value ?: Json.write(v)
                    val (tp, sid) = ref.split('-').let { it.getOrNull(0)?.toIntOrNull() to it.getOrNull(1)?.toIntOrNull() }
                    val s = if (tp != null && sid != null) byKey["$type:tp:$tp:$sid"] else null
                    entries += if (s != null) ListEntry.ServiceRef(s.id, rawRef = ref) else ListEntry.Opaque(ref, listOf(field, Json.write(v)))
                }
            }
            lists += ChannelList(favId(i), o.string("Name") ?: "", ListRole.FAVORITES, ListContent.MIXED, entries)
        }
        val dangling = lists.sumOf { l -> l.entries.count { it is ListEntry.Opaque } }
        if (dangling > 0) warnings += "$dangling favourite reference(s) point to channels that are not in the file; they are kept unchanged."

        return ReadResult(
            ChannelDatabase(satellites, transponders, services, lists, mapOf("chl.file" to doc.file.path)),
            idx.int("Ver")?.let { "Ver $it" },
            warnings,
        )
    }

    private fun tuningOf(o: JObject): SatelliteTuning {
        val multistream = o.fields.containsKey("msIsid")
        return SatelliteTuning(
            frequencyKHz = (o.int("Freq") ?: 0) * 1000,
            symbolRate = (o.int("SR") ?: 0) * 1000,
            polarization = if (o.string("Pol") == "V") Polarization.VERTICAL else Polarization.HORIZONTAL,
            fec = when (o.string("FEC")) {
                "1/2" -> CodeRate.R1_2; "2/3" -> CodeRate.R2_3; "3/4" -> CodeRate.R3_4; "5/6" -> CodeRate.R5_6
                "7/8" -> CodeRate.R7_8; "8/9" -> CodeRate.R8_9; "3/5" -> CodeRate.R3_5; "4/5" -> CodeRate.R4_5; "9/10" -> CodeRate.R9_10
                else -> CodeRate.AUTO
            },
            system = if (multistream) DeliverySystem.DVB_S2 else DeliverySystem.DVB_S,
            streamId = if (multistream) o.int("msIsid") else null,
            plsCode = if (multistream) o.int("plsNumber")?.takeIf { it != 0 } else null,
        )
    }

    private fun serviceOf(o: JObject): Service {
        val type = o.string("TVType") ?: "TV"
        val index = o.int("Index") ?: throw FormatException("Channel without Index")
        fun pid(key: String) = o.int(key)?.takeIf { it in 1..8190 }
        val audio = (o.array("Audio") ?: emptyList()).mapNotNull { a ->
            val ao = a as? JObject ?: return@mapNotNull null
            val pid = ao.int("PID") ?: return@mapNotNull null
            AudioStream(
                pid,
                when (ao.string("Type")) {
                    "MPEG-1", "MPEG-2" -> AudioCodec.MPEG
                    "AC3" -> AudioCodec.AC3
                    "AC3P" -> AudioCodec.EAC3
                    "AAC" -> AudioCodec.AAC
                    "AACP" -> AudioCodec.HEAAC
                    else -> AudioCodec.OTHER
                },
                ao.string("Lang")?.takeIf { it != "Undef" && it.isNotBlank() },
            )
        }
        return Service(
            id = serviceId(type, index),
            transponderId = "tp:${o.int("TPIndex") ?: -1}",
            serviceId = o.int("SID") ?: 0,
            serviceType = if (type == "Radio") 0x02 else 0x01,
            name = o.string("Name") ?: "",
            provider = o.string("Provider")?.takeIf { it.isNotEmpty() },
            pids = ServicePids(
                video = pid("VideoPID"),
                videoType = when (o.string("VideoType")) { "MPEG-2" -> 0x02; "H264" -> 0x1B; "H265" -> 0x24; else -> null }.takeIf { pid("VideoPID") != null },
                pcr = pid("PcrPID"),
                pmt = pid("PmtPID"),
                audio = audio,
                teletext = pid("TTXPID"),
            ),
            scrambledFlag = (o.int("CA") ?: 0) != 0,
            hidden = (o.int("Hide") ?: 0) != 0,
            locked = (o.int("Lock") ?: 0) != 0,
        )
    }

    // ------------------------------------------------------------------ writing

    override fun write(database: ChannelDatabase, original: SourceBundle): WriteResult {
        val doc = parse(original)
        if (!doc.canonical) throw FormatException("This file has an unexpected structure; exporting it is disabled to avoid damaging it.")
        val before = read(original).database

        if (database.satellites != before.satellites || database.transponders != before.transponders) {
            throw FormatException("Editing satellites or transponders is not supported for this format yet.")
        }
        val origById = (doc.tv + doc.radio).associateBy { serviceId(it.value.string("TVType") ?: "TV", it.value.int("Index")!!) }
        val beforeById = before.serviceById
        for (s in database.services) {
            val o = beforeById[s.id] ?: throw FormatException("Adding new channels is not supported for this format yet ('${s.name}').")
            if (s.serviceId != o.serviceId || s.transponderId != o.transponderId || s.pids != o.pids || s.serviceType != o.serviceType ||
                s.provider != o.provider || s.isScrambled != o.isScrambled
            ) throw FormatException("Only name, order, hidden and locked can be changed for '${o.name}'.")
        }

        val mainTv = database.lists.firstOrNull { it.id == MAIN_TV } ?: throw FormatException("The TV list is missing")
        val mainRadio = database.lists.firstOrNull { it.id == MAIN_RADIO } ?: throw FormatException("The radio list is missing")
        val extraMain = database.lists.filter { it.role == ListRole.MAIN && it.id != MAIN_TV && it.id != MAIN_RADIO }
        if (extraMain.isNotEmpty()) throw FormatException("Only one TV and one radio main list are supported.")
        if (database.lists.any { it.role == ListRole.BOUQUET }) throw FormatException("This format has no bouquets; use favourite lists.")

        fun mainOrder(list: ChannelList, radio: Boolean): List<Service> {
            val out = ArrayList<Service>()
            val seen = HashSet<String>()
            for (e in list.entries) {
                val ref = e as? ListEntry.ServiceRef ?: throw FormatException("The main lists of this format can only contain channels.")
                val s = database.serviceById[ref.serviceId] ?: throw FormatException("List '${list.name}' references a missing channel.")
                if ((s.serviceType == 0x02) != radio) throw FormatException("'${s.name}' is in the wrong main list (TV/radio).")
                if (!seen.add(s.id)) throw FormatException("'${s.name}' appears twice in the main list.")
                if (ref.customName != null && ref.customName != s.name) throw FormatException("Per-list names are not supported by this format.")
                out += s
            }
            return out
        }
        val tvOrder = mainOrder(mainTv, radio = false)
        val radioOrder = mainOrder(mainRadio, radio = true)
        val inMain = (tvOrder + radioOrder).mapTo(HashSet()) { it.id }
        database.services.firstOrNull { it.id !in inMain }?.let {
            throw FormatException("'${it.name}' was removed from the main list but not deleted. In this format the main list is the channel table: use Delete instead.")
        }

        val remap = LinkedHashMap<String, String>()
        val out = StringBuilder(doc.file.size + 1024)
        val chObjects = ArrayList<String>()
        // Position of each service in the new file, for favourite references ("TPIndex-SID") and ids.
        for ((order, radio) in listOf(tvOrder to false, radioOrder to true)) {
            order.forEachIndexed { newIndex, s ->
                val raw = origById.getValue(s.id)
                var o = raw.value.with("Index", JNumber(newIndex))
                if (s.name != (raw.value.string("Name") ?: "")) o = o.with("Name", JString(s.name))
                if (s.hidden != ((raw.value.int("Hide") ?: 0) != 0)) o = o.with("Hide", JNumber(if (s.hidden) 1 else 0))
                if (s.locked != ((raw.value.int("Lock") ?: 0) != 0)) o = o.with("Lock", JNumber(if (s.locked) 1 else 0))
                chObjects += if (o == raw.value) raw.raw else Json.write(o)
                val newId = serviceId(if (radio) "Radio" else "TV", newIndex)
                if (newId != s.id) remap[s.id] = newId
            }
        }

        // Favourite lists in the order they appear in the project.
        val favLists = database.lists.filter { it.role == ListRole.FAVORITES }
        val origFav = doc.favs.associateBy { favId(it.value.int("Index")!!) }
        val favObjects = favLists.mapIndexed { newIndex, list ->
            val tvRefs = ArrayList<JValue>()
            val radioRefs = ArrayList<JValue>()
            for (e in list.entries) {
                val (radio, value) = when (e) {
                    is ListEntry.ServiceRef -> {
                        val s = database.serviceById[e.serviceId] ?: throw FormatException("Favourite list '${list.name}' references a missing channel.")
                        if (e.customName != null && e.customName != s.name) throw FormatException("Per-list names are not supported by this format.")
                        val tp = s.transponderId.removePrefix("tp:")
                        (s.serviceType == 0x02) to JString("$tp-${s.serviceId}")
                    }
                    is ListEntry.Opaque -> {
                        val field = e.rawLines.getOrNull(0)
                        val value = e.rawLines.getOrNull(1)?.let { runCatching { Json.parse(it) }.getOrNull() }
                            ?: throw FormatException("Unreadable favourite entry '${e.label}'")
                        (field == "RadioChs") to value
                    }
                    is ListEntry.Marker -> throw FormatException("This format has no separators (markers).")
                }
                // The file keeps a TV part and a radio part per favourite list: TV entries always come first.
                if (!radio && radioRefs.isNotEmpty()) {
                    throw FormatException("In favourite list '${list.name}' a TV channel comes after a radio channel. This format stores TV channels first, then radio: move the radio channels to the end.")
                }
                (if (radio) radioRefs else tvRefs) += value
            }
            val base = origFav[list.id]
            var o = base?.value ?: JObject(linkedMapOf("Type" to JString("fav"), "Index" to JNumber(newIndex), "Name" to JString(list.name), "TVChs" to JArray(emptyList()), "RadioChs" to JArray(emptyList())))
            o = o.with("Index", JNumber(newIndex))
            if (o.string("Name") != list.name) o = o.with("Name", JString(list.name))
            if (o.array("TVChs") != tvRefs) o = o.with("TVChs", JArray(tvRefs))
            if (o.array("RadioChs") != radioRefs) o = o.with("RadioChs", JArray(radioRefs))
            val newId = favId(newIndex)
            if (newId != list.id) remap[list.id] = newId
            if (base != null && o == base.value) base.raw else Json.write(o)
        }

        var index = doc.index.value
        for ((k, n) in listOf("Sat" to doc.sats.size, "TP" to doc.tps.size, "ChTV" to tvOrder.size, "CHRadio" to radioOrder.size, "FAV" to favObjects.size)) {
            if (index.int(k) != n) index = index.with(k, JNumber(n))
        }
        out.append(if (index == doc.index.value) doc.index.raw else Json.write(index))
        favObjects.forEach { out.append(it) }
        doc.sats.forEach { out.append(it.raw) }
        doc.tps.forEach { out.append(it.raw) }
        chObjects.forEach { out.append(it) }
        // Whatever followed the last object (normally nothing) is kept.
        val text = String(doc.file.bytes(), Charsets.UTF_8)
        val last = doc.objects.last()
        out.append(text, last.offset + last.raw.length, text.length)

        val bytes = out.toString().toByteArray(Charsets.UTF_8)
        val changed = if (bytes.contentEquals(doc.file.bytes())) emptyList() else listOf(doc.file.path)
        return WriteResult(original.replacing(listOf(SourceFile(doc.file.path, bytes))), changed, emptyList(), remap)
    }
}
