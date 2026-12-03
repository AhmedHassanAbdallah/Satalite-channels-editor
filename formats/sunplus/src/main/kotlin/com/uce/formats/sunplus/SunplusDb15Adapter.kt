package com.uce.formats.sunplus

import com.uce.core.engine.format.DetectionResult
import com.uce.core.engine.format.Evidence
import com.uce.core.engine.format.FormatAdapter
import com.uce.core.engine.format.FormatCapabilities
import com.uce.core.engine.format.FormatDescriptor
import com.uce.core.engine.format.FormatException
import com.uce.core.engine.format.ReadResult
import com.uce.core.engine.format.SupportLevel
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
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service
import com.uce.core.model.ServicePids
import com.uce.core.model.Transponder

/**
 * Sunplus "db15" channel database (.bin files exported by Sunplus-based receivers). Read only (level 2):
 * writing needs before/after sample pairs and a device test first. See docs/formats/sunplus-db15.md.
 */
class SunplusDb15Adapter : FormatAdapter {

    companion object {
        const val ID = "sunplus.db15"
        private const val MIN_SCORE = 0.97
    }

    override val descriptor = FormatDescriptor(
        id = ID,
        displayName = "Sunplus channel database (db15 .bin)",
        family = "Sunplus receivers",
        manufacturers = listOf("Receivers on Sunplus chipsets (sample folders: Vanilla HSP V1–V3, Sun Plus Dakki, Multistream 1–3, NET-1TN-LED, BlueMenu, Royal 999 / Star Net X5, 90% 702)"),
        models = listOf("Exact models unconfirmed — the folder names come from the sample archive"),
        extensions = listOf("bin"),
        versions = listOf("db15 variant 0x0153", "db15 variant 0x0053", "Combo 4M / 8M / 16M Multistream and Combo2517 record layouts"),
        level = SupportLevel.READ,
        capabilities = FormatCapabilities(deliveryFamilies = setOf(DeliveryFamily.SATELLITE), radio = true, maxNameBytes = 42),
        verification = listOf(
            "formats/sunplus SunplusDb15AdapterTest: synthetic files for every accepted record layout, detection, read, rejection of unknown layouts",
            "Real samples (all 124 db15 files from the reference archive, kept private): every channel read with a valid transponder; run locally",
        ),
        documentation = "docs/formats/sunplus-db15.md",
        notes = listOf(
            "Read only: editing and export are disabled until a modified file has been tested on a receiver.",
            "DVB-S/S2 is not decoded yet (shown as DVB-S). The scrambled flag is probable (bit 0x1000), not confirmed, and unknown for Combo files.",
            "Entries in the satellite table that are not satellites (country names, DVB-T2) are not shown.",
            "Only the first two audio tracks are stored by the receiver.",
        ),
    )

    private fun candidate(bundle: SourceBundle): SourceFile? = bundle.files.firstOrNull { Db15.isDb15(it.head(4)) }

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

    override fun read(bundle: SourceBundle): ReadResult {
        val f = candidate(bundle) ?: throw FormatException("No db15 file found")
        val bytes = f.bytes()
        val h = Db15.header(bytes) ?: throw FormatException("Invalid db15 header")
        val cands = Db15.candidates(bytes, h)
        val best = cands.firstOrNull()
            ?: throw FormatException("This db15 variant has a record layout that has not been analysed yet (${h.satellites} satellites, ${h.transponders} transponders, ${h.channels} channels, ${bytes.size} bytes). Please share it as a sample.")
        if (best.score < MIN_SCORE) throw FormatException("The db15 record layout could not be confirmed (best match ${(best.score * 100).toInt()}% for ${best.layout}).")
        if (cands.size > 1 && cands[1].score >= best.score) throw FormatException("Ambiguous db15 record layout (${best.layout} or ${cands[1].layout}).")
        val p = Db15.parse(bytes, h, best.layout)
        val warnings = ArrayList<String>()
        warnings += "Read-only format: changes cannot be exported to this receiver yet."

        // Some builds keep country / DVB-T2 entries in the satellite table: no LNB data and no transponders.
        val usedSats = p.tps.mapTo(HashSet()) { it.satIndex }
        val (realSats, otherEntries) = p.sats.partition { it.index in usedSats || it.lofLow != 0 || it.lofHigh != 0 || it.tenths != 0 }
        if (otherEntries.isNotEmpty()) {
            warnings += "${otherEntries.size} non-satellite entr${if (otherEntries.size == 1) "y" else "ies"} in the satellite table not shown (e.g. ${otherEntries.take(3).joinToString { "\"${it.name.text.trim()}\"" }})"
        }
        val satIds = realSats.mapTo(HashSet()) { it.index }
        val satellites = realSats.map { s ->
            val tenths = s.tenths.coerceIn(0, 1800)
            Satellite("sat:${s.index}", s.name.text.trim(), OrbitalPosition(if (s.west) -tenths else tenths))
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
            Service(
                id = if (radio) "radio:${c.index - h.tv}" else "tv:${c.index}",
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
                scrambledFlag = if (best.layout.family == Db15.Family.STANDARD) (c.flags8 and 0x1000) != 0 else null,
            )
        }
        val tpIds = transponders.mapTo(HashSet()) { it.id }
        val bad = services.count { it.transponderId !in tpIds }
        if (bad > 0) warnings += "$bad channel(s) reference a transponder that is not in the file"
        val lists = listOf(
            ChannelList("main:tv", "TV", ListRole.MAIN, ListContent.TV, services.filter { it.serviceType != 0x02 }.map { ListEntry.ServiceRef(it.id) }),
            ChannelList("main:radio", "Radio", ListRole.MAIN, ListContent.RADIO, services.filter { it.serviceType == 0x02 }.map { ListEntry.ServiceRef(it.id) }),
        )
        return ReadResult(
            ChannelDatabase(satellites, transponders, services, lists, mapOf("db15.layout" to best.layout.toString())),
            "db15 variant 0x%04X, %s".format(h.variant, best.layout),
            warnings,
        )
    }

    private fun audioCodec(streamType: Int) = when (streamType) {
        0x03, 0x04 -> AudioCodec.MPEG
        0x81, 0x06 -> AudioCodec.AC3
        0x87 -> AudioCodec.EAC3
        0x0F -> AudioCodec.AAC
        0x11 -> AudioCodec.HEAAC
        else -> AudioCodec.OTHER
    }
}
