package com.uce.formats.sunplus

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
import com.uce.core.model.DeliveryFamily
import com.uce.core.model.ListContent
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Polarization
import com.uce.core.model.Satellite
import com.uce.core.model.SatelliteSetup
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import com.uce.core.model.ServicePids
import com.uce.core.model.Transponder
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.CharBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * Sunplus "db15" channel database (.bin files exported by Sunplus-based receivers). See docs/formats/sunplus-db15.md.
 *
 * Writing covers what the receiver's own menu offers for channels: rename, delete, reorder, lock, skip and the
 * eight favourite groups. Records are copied from the original file and only those fields are patched, so an
 * unchanged database is written back byte for byte. The field map was confirmed against files exported by the
 * SatPro web editor for the same edits.
 */
class SunplusDb15Adapter : FormatAdapter {

    companion object {
        const val ID = "sunplus.db15"
        const val MAIN_TV = "main:tv"
        const val MAIN_RADIO = "main:radio"
        private const val MIN_SCORE = 0.97

        /** Same limit as the receiver menu / SatPro: 39 characters after the 1-byte character-table marker. */
        const val MAX_NAME_BYTES = 40
        private const val SAT_NAME_BYTES = 16

        fun favId(group: Int) = "fav:$group"
        fun favName(group: Int) = "Favourite ${group + 1}"
        private val ISO_8859_6: Charset = Charset.forName("ISO-8859-6")
    }

    override val descriptor = FormatDescriptor(
        id = ID,
        displayName = "Sunplus channel database (db15 .bin)",
        family = "Sunplus receivers",
        manufacturers = listOf("Receivers on Sunplus chipsets (sample folders: Vanilla HSP V1–V3, Sun Plus Dakki, Multistream 1–3, Combo 4M/8M/16M/2517, NET-1TN-LED, BlueMenu, Royal 999 / Star Net X5, 90% 702)"),
        models = listOf("Exact models unconfirmed — the folder names come from the sample archive"),
        extensions = listOf("bin"),
        versions = listOf("db15 variant 0x0153", "db15 variant 0x0053", "Combo 4M / 8M / 16M Multistream and Combo2517 record layouts"),
        level = SupportLevel.WRITE,
        capabilities = FormatCapabilities(
            deliveryFamilies = setOf(DeliveryFamily.SATELLITE),
            hiddenFlag = true,
            parentalLock = true,
            favoriteLists = true,
            maxFavoriteLists = Db15.FAVORITE_GROUPS,
            radio = true,
            maxNameBytes = MAX_NAME_BYTES,
            satelliteEditing = true,
            transponderEditing = true,
        ),
        verification = listOf(
            "formats/sunplus SunplusDb15AdapterTest: synthetic files for every accepted record layout, read, byte-exact rewrite, edits, refusals",
            "Real samples (all 124 db15 files of the reference archive, kept private): read, byte-exact rewrite, edit cycle verified",
            "Exports of the SatPro web editor for lock, skip, favourites, rename, delete and move on Daki-layout files are reproduced byte for byte (private test)",
        ),
        documentation = "docs/formats/sunplus-db15.md",
        notes = listOf(
            "Editable: channel name, order, delete, lock, skip (shown as hidden) and favourite groups 1–8.",
            "Satellites: name, position, LNB frequencies, DiSEqC port A–D and motor position can be edited (DiSEqC/motor only in the confirmed 36-byte satellite layout).",
            "Transponders: frequency, symbol rate, polarisation and satellite can be edited; transponders can be added and deleted (empty ones removed in one step).",
            "Names: Latin letters/digits or Arabic (stored as ISO-8859-6), at most 39 characters.",
            "Favourite groups follow the channel order of the main list; they cannot have their own order.",
            "DVB-S/S2 is not decoded yet (shown as DVB-S). Only the first two audio tracks are stored by the receiver.",
            "Not yet tested on a receiver: keep a backup of the original file.",
        ),
    )

    private class Opened(val file: SourceFile, val bytes: ByteArray, val header: Db15.Header, val layout: Db15.Layout, val parsed: Db15.Parsed)

    private fun candidate(bundle: SourceBundle): SourceFile? = bundle.files.firstOrNull { Db15.isDb15(it.head(4)) }

    private fun open(bundle: SourceBundle): Opened {
        val f = candidate(bundle) ?: throw FormatException("No db15 file found")
        val bytes = f.bytes()
        val h = Db15.header(bytes) ?: throw FormatException("Invalid db15 header")
        val cands = Db15.candidates(bytes, h)
        val best = cands.firstOrNull()
            ?: throw FormatException("This db15 variant has a record layout that has not been analysed yet (${h.satellites} satellites, ${h.transponders} transponders, ${h.channels} channels, ${bytes.size} bytes). Please share it as a sample.")
        if (best.score < MIN_SCORE) throw FormatException("The db15 record layout could not be confirmed (best match ${(best.score * 100).toInt()}% for ${best.layout}).")
        if (cands.size > 1 && cands[1].score >= best.score) throw FormatException("Ambiguous db15 record layout (${best.layout} or ${cands[1].layout}).")
        return Opened(f, bytes, h, best.layout, Db15.parse(bytes, h, best.layout))
    }

    override fun detect(bundle: SourceBundle, probes: Map<String, ProbeReport>): DetectionResult? {
        val f = candidate(bundle) ?: return null
        val bytes = f.bytes()
        val h = Db15.header(bytes)
        val layout = h?.let { Db15.candidates(bytes, it).firstOrNull() }
        val evidence = listOf(
            Evidence("Starts with \"db15\"", 50, true),
            Evidence("Plausible satellite / transponder / channel counts", 20, h != null),
            Evidence("Record sizes add up exactly to the file size (known layout)", 20, layout != null),
            Evidence("Content matches the layout (transponder indexes, TV/radio markers)", 10, (layout?.score ?: 0.0) >= MIN_SCORE),
        )
        return DetectionResult.fromEvidence(ID, evidence, h?.let { "variant 0x%04X".format(it.variant) }, listOf(f.path))
    }

    // ------------------------------------------------------------------ reading

    override fun read(bundle: SourceBundle): ReadResult {
        val o = open(bundle)
        val h = o.header
        val p = o.parsed
        val l = o.layout
        val warnings = ArrayList<String>()
        if (!l.externallyConfirmed) {
            warnings += "This record layout ($l) uses the same channel fields as the confirmed Sunplus builds, but no edited file of this build has been tested yet."
        }

        // Some builds keep country / DVB-T2 entries in the satellite table: no LNB data and no transponders.
        val usedSats = p.tps.mapTo(HashSet()) { it.satIndex }
        val (realSats, otherEntries) = p.sats.partition { it.index in usedSats || it.lofLow != 0 || it.lofHigh != 0 || it.tenths != 0 }
        if (otherEntries.isNotEmpty()) {
            warnings += "${otherEntries.size} non-satellite entr${if (otherEntries.size == 1) "y" else "ies"} in the satellite table not shown (e.g. ${otherEntries.take(3).joinToString { "\"${it.name.text.trim()}\"" }})"
        }
        val satIds = realSats.mapTo(HashSet()) { it.index }
        val satellites = realSats.map { s ->
            val tenths = s.tenths.coerceIn(0, 1800)
            Satellite("sat:${s.index}", s.name.text.trim(), OrbitalPosition(if (s.west) -tenths else tenths), setup = setupOf(s, l))
        }
        val transponders = p.tps.map { t ->
            Transponder(
                id = "tp:${t.index}",
                satelliteId = if (t.satIndex in satIds) "sat:${t.satIndex}" else {
                    warnings += "Transponder ${t.index} references satellite ${t.satIndex}, which is not in the file"
                    null
                },
                transportStreamId = null,
                originalNetworkId = null,
                tuning = SatelliteTuning(
                    frequencyKHz = t.freqMHz * 1000,
                    symbolRate = t.symbolRateKs * 1000,
                    polarization = if (t.horizontal) Polarization.HORIZONTAL else Polarization.VERTICAL,
                ),
            )
        }
        val services = p.channels.map { c ->
            val radio = c.index >= h.tv
            val flags = c.raw[l.chFlags].toInt() and 0xFF
            Service(
                id = serviceId(c.index, h.tv),
                transponderId = "tp:${c.tpIndex}",
                serviceId = c.sid,
                serviceType = if (radio) 0x02 else 0x01,
                name = c.name.text,
                pids = ServicePids(
                    video = c.videoPid.takeIf { it != 0 && c.videoType != 0 },
                    videoType = c.videoType.takeIf { it != 0 && c.videoPid != 0 },
                    pcr = c.pcr.takeIf { it != 0 },
                    pmt = c.pmt.takeIf { it != 0 },
                    audio = c.audio.map { (pid, type) -> AudioStream(pid, audioCodec(type)) },
                ),
                scrambledFlag = (flags and Db15.FLAG_SCRAMBLED) != 0,
                hidden = (flags and Db15.FLAG_SKIP) != 0,
                locked = (flags and Db15.FLAG_LOCK) != 0,
            )
        }
        val tpIds = transponders.mapTo(HashSet()) { it.id }
        val bad = services.count { it.transponderId !in tpIds }
        if (bad > 0) warnings += "$bad channel(s) reference a transponder that is not in the file"

        val lists = ArrayList<ChannelList>()
        lists += ChannelList(MAIN_TV, "TV", ListRole.MAIN, ListContent.TV, services.filter { it.serviceType != 0x02 }.map { ListEntry.ServiceRef(it.id) })
        lists += ChannelList(MAIN_RADIO, "Radio", ListRole.MAIN, ListContent.RADIO, services.filter { it.serviceType == 0x02 }.map { ListEntry.ServiceRef(it.id) })
        for (g in 0 until Db15.FAVORITE_GROUPS) {
            val members = p.channels.filter { ((it.raw[l.chFavMask].toInt() and 0xFF) shr g) and 1 == 1 }
            lists += ChannelList(favId(g), favName(g), ListRole.FAVORITES, ListContent.MIXED, members.map { ListEntry.ServiceRef(serviceId(it.index, h.tv)) })
        }
        return ReadResult(
            ChannelDatabase(satellites, transponders, services, lists, mapOf("db15.layout" to l.toString())),
            "db15 variant 0x%04X, %s".format(h.variant, l),
            warnings,
        )
    }

    /** DiSEqC and motor bytes were mapped with SatPro exports of 36-byte satellite records only. */
    private fun antennaBytesKnown(l: Db15.Layout) = l.family == Db15.Family.STANDARD && l.satSize == 36

    private fun setupOf(s: Db15.Sat, l: Db15.Layout): SatelliteSetup {
        val r = s.raw
        fun b(i: Int) = r[i].toInt() and 0xFF
        val known = antennaBytesKnown(l)
        val port = if (known && b(1) and 0x04 != 0) (b(2) shr 4).takeIf { it in 0..3 }?.plus(1) else null
        val motor = if (known && b(0) and 0x80 != 0) b(3) + 1 else null
        return SatelliteSetup(s.lofLow, s.lofHigh, port, motor)
    }

    private fun serviceId(index: Int, tvCount: Int) = if (index >= tvCount) "radio:${index - tvCount}" else "tv:$index"

    private fun audioCodec(streamType: Int) = when (streamType) {
        0x03, 0x04 -> AudioCodec.MPEG
        0x81, 0x06 -> AudioCodec.AC3
        0x87 -> AudioCodec.EAC3
        0x0F -> AudioCodec.AAC
        0x11 -> AudioCodec.HEAAC
        else -> AudioCodec.OTHER
    }

    // ------------------------------------------------------------------ writing

    /** Favourite groups are a mark on each channel, so the receiver shows them in main-list order (TV, then radio). */
    override fun normalize(database: ChannelDatabase): ChannelDatabase {
        val position = HashMap<String, Int>()
        listOf(MAIN_TV, MAIN_RADIO).flatMap { id -> database.lists.firstOrNull { it.id == id }?.entries.orEmpty() }
            .forEach { e -> if (e is ListEntry.ServiceRef) position.putIfAbsent(e.serviceId, position.size) }
        return database.copy(lists = database.lists.map { list ->
            if (list.role != ListRole.FAVORITES) list
            else list.copy(entries = list.entries.withIndex()
                .sortedWith(compareBy({ (it.value as? ListEntry.ServiceRef)?.let { r -> position[r.serviceId] } ?: Int.MAX_VALUE }, { it.index }))
                .map { it.value }
                .distinct())
        })
    }

    override fun write(database: ChannelDatabase, original: SourceBundle): WriteResult {
        val o = open(original)
        val h = o.header
        val l = o.layout
        val before = read(original).database

        val warnings = ArrayList<String>()
        val satRecords = writeSatellites(database, before, o, warnings)
        val tps = writeTransponders(database, before, o)

        val beforeById = before.serviceById
        for (s in database.services) {
            val b = beforeById[s.id] ?: throw FormatException("Adding new channels is not supported for this format ('${s.name}').")
            if (s.transponderId !in tps.index) throw FormatException("'${s.name}' references a transponder that is not in the file.")
            if (s.serviceId != b.serviceId || s.pids != b.pids || s.serviceType != b.serviceType ||
                s.provider != b.provider || s.caSystemIds != b.caSystemIds || s.scrambledFlag != b.scrambledFlag
            ) throw FormatException("Only name, order, lock, skip and favourites can be changed for '${b.name}'.")
        }
        if (database.lists.any { it.role == ListRole.BOUQUET }) throw FormatException("This format has no bouquets; use the favourite groups.")
        database.lists.firstOrNull { it.role == ListRole.MAIN && it.id != MAIN_TV && it.id != MAIN_RADIO }?.let {
            throw FormatException("Only one TV and one radio main list are supported.")
        }

        fun mainOrder(id: String, radio: Boolean): List<Service> {
            val list = database.lists.firstOrNull { it.id == id } ?: throw FormatException("The ${if (radio) "radio" else "TV"} list is missing")
            val seen = HashSet<String>()
            return list.entries.map { e ->
                val ref = e as? ListEntry.ServiceRef ?: throw FormatException("The main lists of this format can only contain channels (no separators).")
                val s = database.serviceById[ref.serviceId] ?: throw FormatException("List '${list.name}' references a missing channel.")
                if ((s.serviceType == 0x02) != radio) throw FormatException("'${s.name}' is in the wrong main list (TV/radio).")
                if (!seen.add(s.id)) throw FormatException("'${s.name}' appears twice in the main list.")
                if (ref.customName != null && ref.customName != s.name) throw FormatException("Per-list names are not supported by this format.")
                s
            }
        }
        val order = mainOrder(MAIN_TV, radio = false) + mainOrder(MAIN_RADIO, radio = true)
        val tvCount = order.count { it.serviceType != 0x02 }
        val position = HashMap<String, Int>()
        order.forEachIndexed { i, s -> position[s.id] = i }
        database.services.firstOrNull { it.id !in position }?.let {
            throw FormatException("'${it.name}' was removed from the main list but not deleted. In this format the main list is the channel table: use Delete instead.")
        }

        // Favourite groups: a bit per group in each channel record, so a group follows the main-list order.
        val masks = HashMap<String, Int>()
        for (list in database.lists.filter { it.role == ListRole.FAVORITES }) {
            val group = (0 until Db15.FAVORITE_GROUPS).firstOrNull { favId(it) == list.id }
                ?: throw FormatException("This receiver has exactly ${Db15.FAVORITE_GROUPS} favourite groups; new favourite lists cannot be added.")
            if (list.name != favName(group)) throw FormatException("Favourite group names are not stored in this file; '${list.name}' cannot be renamed.")
            var last = -1
            for (e in list.entries) {
                val ref = e as? ListEntry.ServiceRef ?: throw FormatException("Favourite groups can only contain channels.")
                val pos = position[ref.serviceId] ?: throw FormatException("Favourite group ${group + 1} references a missing channel.")
                if (pos <= last) throw FormatException("Favourite group ${group + 1} must keep the order of the main channel list (the receiver stores favourites as a mark on each channel). Reorder the main list instead.")
                last = pos
                masks[ref.serviceId] = (masks[ref.serviceId] ?: 0) or (1 shl group)
            }
        }
        (0 until Db15.FAVORITE_GROUPS).firstOrNull { g -> database.lists.none { it.id == favId(g) } }?.let { missing ->
            throw FormatException("Favourite group ${missing + 1} was removed; this receiver always has ${Db15.FAVORITE_GROUPS} groups. Empty it instead.")
        }

        val out = ByteBuffer.allocate(Db15.HEADER + l.satSize * h.satellites + l.tpSize * tps.records.size + l.chSize * order.size)
        val head = o.bytes.copyOfRange(0, Db15.HEADER)
        ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN).putInt(8, tps.records.size).putInt(12, tvCount).putInt(16, order.size - tvCount)
        out.put(head)
        satRecords.forEach { out.put(it) }
        tps.records.forEach { out.put(it) }

        val remap = LinkedHashMap<String, String>(tps.remap)
        order.forEachIndexed { newIndex, s ->
            val b = beforeById.getValue(s.id)
            val oldIndex = s.id.substringAfter(':').toInt() + if (s.id.startsWith("radio:")) h.tv else 0
            val rec = o.parsed.channels[oldIndex].raw.copyOf()
            rec[l.chFavMask] = (masks[s.id] ?: 0).toByte()
            var flags = rec[l.chFlags].toInt() and 0xFF
            flags = if (s.locked) flags or Db15.FLAG_LOCK else flags and Db15.FLAG_LOCK.inv()
            flags = if (s.hidden) flags or Db15.FLAG_SKIP else flags and Db15.FLAG_SKIP.inv()
            rec[l.chFlags] = flags.toByte()
            val tpIndex = tps.index.getValue(s.transponderId)
            if (u16(rec, l.chBody) != tpIndex) putU16(rec, l.chBody, tpIndex)
            if (s.name != b.name) {
                val old = o.parsed.channels[oldIndex].nameBytes
                val nameBytes = encodeName(s.name, old, minOf(MAX_NAME_BYTES, l.chNameLength - 2))
                // Clear only what the old and new names occupy: some builds keep a channel number right after a
                // 40-byte name (bytes 42–43 of the record), which must survive a rename.
                val clear = minOf(l.chNameLength, maxOf(old.size, nameBytes.size))
                java.util.Arrays.fill(rec, l.chNameOffset, l.chNameOffset + clear, 0)
                System.arraycopy(nameBytes, 0, rec, l.chNameOffset, nameBytes.size)
                // Daki builds mark names edited by the user (as the receiver menu and SatPro do).
                if (l.externallyConfirmed) rec[l.chNameFlags] = ((rec[l.chNameFlags].toInt() and 0xFF) or Db15.NAME_FLAG_EDITED).toByte()
            }
            out.put(rec)
            val newId = serviceId(newIndex, tvCount)
            if (newId != s.id) remap[s.id] = newId
        }
        if (!l.externallyConfirmed) warnings += "This record layout ($l) has not been tested on a receiver after editing. Keep the original file as a backup."

        val bytes = out.array()
        val changed = if (bytes.contentEquals(o.bytes)) emptyList() else listOf(o.file.path)
        return WriteResult(original.replacing(listOf(SourceFile(o.file.path, bytes))), changed, warnings, remap)
    }

    private fun u16(r: ByteArray, o: Int) = (r[o].toInt() and 0xFF) or ((r[o + 1].toInt() and 0xFF) shl 8)
    private fun putU16(r: ByteArray, o: Int, v: Int) {
        r[o] = v.toByte(); r[o + 1] = (v shr 8).toByte()
    }

    /** Satellite table: every record copied, only the fields the user changed are patched. */
    private fun writeSatellites(database: ChannelDatabase, before: ChannelDatabase, o: Opened, warnings: MutableList<String>): List<ByteArray> {
        val l = o.layout
        if (database.satellites.map { it.id } != before.satellites.map { it.id }) {
            throw FormatException("Satellites cannot be added, deleted or reordered in this format; edit them instead.")
        }
        val records = o.parsed.sats.map { it.raw.copyOf() }
        for (s in database.satellites) {
            val b = before.satelliteById.getValue(s.id)
            if (s == b) continue
            if (s.extras != b.extras) throw FormatException("Unsupported change to satellite '${b.displayName}'.")
            val rec = records[s.id.removePrefix("sat:").toInt()]
            if (s.name != b.name) {
                val bytes = encodeText(s.name, null, SAT_NAME_BYTES - 1, keepMarker = false)
                java.util.Arrays.fill(rec, l.satNameOffset, l.satNameOffset + SAT_NAME_BYTES, 0)
                System.arraycopy(bytes, 0, rec, l.satNameOffset, bytes.size)
            }
            if (s.position != b.position) {
                putU16(rec, l.satPosOffset, kotlin.math.abs(s.position.tenthsEast))
                rec[0] = (if (s.position.tenthsEast < 0) rec[0].toInt() or 0x10 else rec[0].toInt() and 0x10.inv()).toByte()
            }
            val ns = s.setup ?: throw FormatException("The antenna setup of '${b.displayName}' cannot be removed.")
            val bs = b.setup!!
            if (ns.lnbLowMHz != bs.lnbLowMHz || ns.lnbHighMHz != bs.lnbHighMHz) {
                if (ns.lnbLowMHz !in 1..65535 || ns.lnbHighMHz !in 1..65535) throw FormatException("LNB frequencies must be between 1 and 65535 MHz.")
                putU16(rec, l.satPosOffset + 4, ns.lnbLowMHz)
                putU16(rec, l.satPosOffset + 6, ns.lnbHighMHz)
            }
            if (ns.diseqcPort != bs.diseqcPort || ns.motorPosition != bs.motorPosition) {
                if (!antennaBytesKnown(l)) throw FormatException("DiSEqC and motor settings are not mapped for this record layout ($l) yet.")
                if (ns.diseqcPort != bs.diseqcPort) {
                    val low = rec[2].toInt() and 0x0F
                    when (val p = ns.diseqcPort) {
                        null -> { rec[1] = (rec[1].toInt() and 0x04.inv()).toByte(); rec[2] = (0xF0 or low).toByte() }
                        in 1..4 -> { rec[1] = (rec[1].toInt() or 0x04).toByte(); rec[2] = (((p - 1) shl 4) or low).toByte() }
                        else -> throw FormatException("DiSEqC port must be A–D.")
                    }
                }
                if (ns.motorPosition != bs.motorPosition) {
                    when (val m = ns.motorPosition) {
                        null -> rec[0] = (rec[0].toInt() and 0x80.inv()).toByte()
                        in 1..255 -> { rec[0] = (rec[0].toInt() or 0x80).toByte(); rec[3] = (m - 1).toByte() }
                        else -> throw FormatException("Motor position must be between 1 and 255.")
                    }
                }
            }
        }
        if (!l.externallyConfirmed && database.satellites != before.satellites) warnings += "Satellite changes in this record layout ($l) have not been tested on a receiver."
        return records
    }

    private class TpTable(val records: List<ByteArray>, val index: Map<String, Int>, val remap: Map<String, String>)

    /** Transponder table: kept records in their original order (patched), then new ones; channel references are remapped. */
    private fun writeTransponders(database: ChannelDatabase, before: ChannelDatabase, o: Opened): TpTable {
        val l = o.layout
        val beforeIds = before.transponders.map { it.id }
        val kept = database.transponders.filter { it.id in before.transponderById }
        if (kept.map { it.id } != beforeIds.filter { id -> kept.any { it.id == id } }) {
            throw FormatException("Transponders cannot be reordered in this format.")
        }
        val satIndex = database.satellites.associate { it.id to it.id.removePrefix("sat:").toInt() }
        val records = ArrayList<ByteArray>()
        val index = HashMap<String, Int>()
        val remap = LinkedHashMap<String, String>()

        fun patch(rec: ByteArray, t: com.uce.core.model.Transponder, b: com.uce.core.model.Transponder?) {
            val label = t.tuning.summary()
            val tuning = t.tuning as? SatelliteTuning ?: throw FormatException("Only satellite transponders can be stored ($label).")
            val base = (b?.tuning as? SatelliteTuning) ?: SatelliteTuning(0, 0, Polarization.HORIZONTAL)
            if (tuning != base.copy(frequencyKHz = tuning.frequencyKHz, symbolRate = tuning.symbolRate, polarization = tuning.polarization) ||
                t.transportStreamId != b?.transportStreamId || t.originalNetworkId != b?.originalNetworkId || t.extras != (b?.extras ?: emptyMap<String, String>())
            ) throw FormatException("Only frequency, symbol rate, polarisation and satellite of a transponder can be stored in this format ($label).")
            if (tuning.polarization != Polarization.HORIZONTAL && tuning.polarization != Polarization.VERTICAL) throw FormatException("Polarisation must be H or V ($label).")
            if (tuning.frequencyKHz % 1000 != 0 || tuning.frequencyKHz / 1000 !in 1..65535) throw FormatException("Frequency must be a whole number of MHz ($label).")
            if (tuning.symbolRate % 1000 != 0 || tuning.symbolRate / 1000 !in 1..65535) throw FormatException("Symbol rate must be a whole number of kS/s ($label).")
            val sat = t.satelliteId?.let { satIndex[it] } ?: throw FormatException("Transponder $label needs a satellite.")
            val c = l.tpCoreOffset
            putU16(rec, c + l.tpFreq, tuning.frequencyKHz / 1000)
            putU16(rec, c + l.tpSymbolRate, tuning.symbolRate / 1000)
            putU16(rec, c + l.tpSat, sat)
            rec[c + l.tpPol] = (if (tuning.polarization == Polarization.HORIZONTAL) 1 else 0).toByte()
        }

        for (t in kept) {
            val old = t.id.removePrefix("tp:").toInt()
            val b = before.transponderById.getValue(t.id)
            val rec = o.parsed.tps[old].raw.copyOf()
            if (t != b) patch(rec, t, b)
            index[t.id] = records.size
            if (t.id != "tp:${records.size}") remap[t.id] = "tp:${records.size}"
            records += rec
        }
        for (t in database.transponders.filter { it.id !in before.transponderById }) {
            if (!l.externallyConfirmed) throw FormatException("Adding transponders is only supported for the confirmed Sunplus/Daki layouts, not for $l.")
            // A new record is all zeros apart from the tuning fields, as written by the SatPro editor.
            val rec = ByteArray(l.tpSize)
            patch(rec, t, null)
            index[t.id] = records.size
            remap[t.id] = "tp:${records.size}"
            records += rec
        }
        return TpTable(records, index, remap)
    }

    /**
     * Latin text is stored as plain bytes (keeping an existing single-byte table marker); Arabic text as 0x02 +
     * ISO-8859-6, which is how the receiver and the reference files store it.
     */
    private fun encodeName(name: String, originalBytes: ByteArray, maxBytes: Int) = encodeText(name, originalBytes, maxBytes, keepMarker = true)

    private fun encodeText(name: String, originalBytes: ByteArray?, maxBytes: Int, keepMarker: Boolean): ByteArray {
        if (name.isBlank()) throw FormatException("A name cannot be empty.")
        val ascii = name.all { it.code in 0x20..0x7E }
        val bytes = if (ascii) {
            val marker = originalBytes?.firstOrNull()?.toInt()?.and(0xFF)?.takeIf { keepMarker }
            val prefix = if (marker != null && marker in 0x01..0x0B) byteArrayOf(marker.toByte()) else ByteArray(0)
            prefix + name.toByteArray(Charsets.US_ASCII)
        } else {
            val enc = ISO_8859_6.newEncoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            val body = try {
                enc.encode(CharBuffer.wrap(name)).let { ByteArray(it.remaining()).also { a -> it.get(a) } }
            } catch (_: CharacterCodingException) {
                throw FormatException("'$name' contains characters this receiver cannot store. Use Arabic or Latin letters, digits and common symbols.")
            }
            byteArrayOf(0x02) + body
        }
        val prefix = bytes.size - name.length
        if (bytes.size > maxBytes) throw FormatException("'$name' is too long for this receiver (at most ${maxBytes - prefix} characters).")
        return bytes
    }
}
