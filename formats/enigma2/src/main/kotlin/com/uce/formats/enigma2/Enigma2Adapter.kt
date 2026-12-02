package com.uce.formats.enigma2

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
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ChannelList
import com.uce.core.model.DeliveryFamily
import com.uce.core.model.ListContent
import com.uce.core.model.OrbitalPosition
import com.uce.core.model.Satellite
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction

/**
 * Enigma2 settings (Dreambox, Vu+, Zgemma, Octagon, GigaBlue and other Linux receivers running
 * OpenPLi / OpenATV / OpenViX / …): lamedb + bouquets.* + userbouquet.* (+ satellites.xml for names).
 *
 *  - lamedb v4: read + write (level 3, round-trip tested on fixtures).
 *  - lamedb v5: read only (level 2) until verified against files from real receivers.
 */
class Enigma2Adapter private constructor(private val version: Int) : FormatAdapter {

    companion object {
        private const val F_DIR = "e2.dir"
        private const val F_CHARSET_PREFIX = "e2.charset:"
        private const val X_CHARSET = "e2.charset"
        private val LAMEDB_HEADER = "eDVB services /".toByteArray(Charsets.US_ASCII)

        private val CAPABILITIES = FormatCapabilities(
            deliveryFamilies = setOf(DeliveryFamily.SATELLITE, DeliveryFamily.TERRESTRIAL, DeliveryFamily.CABLE),
            hiddenFlag = true,
            parentalLock = false, // parental control lives in /etc/enigma2/blacklist — not handled yet
            favoriteLists = true,
            markers = true,
            radio = true,
            multiFile = true,
        )

        // Declared last: the instances read CAPABILITIES during construction.
        val LAMEDB_V4 = Enigma2Adapter(4)
        val LAMEDB_V5 = Enigma2Adapter(5)
    }

    override val descriptor: FormatDescriptor = if (version == 4) FormatDescriptor(
        id = "enigma2.lamedb4",
        displayName = "Enigma2 settings (lamedb v4 + bouquets)",
        family = "Enigma2 (Linux receivers)",
        manufacturers = listOf("Dream Property (Dreambox)", "Vu+", "Zgemma", "GigaBlue", "Octagon", "AX/Edision and other Enigma2 boxes"),
        models = listOf("Any receiver running OpenPLi, OpenATV, OpenViX, OpenBH, VTi, … that writes lamedb v4"),
        extensions = listOf("lamedb", "bouquets.tv", "bouquets.radio", "userbouquet.*.tv", "userbouquet.*.radio", "satellites.xml", "zip"),
        versions = listOf("lamedb /4/"),
        level = SupportLevel.WRITE,
        capabilities = CAPABILITIES,
        verification = listOf(
            "formats/enigma2 Enigma2AdapterTest: detection, read, byte-exact round trip, edit → export → re-read",
            "Fixtures authored from the public format; not yet verified on a physical receiver (level 4 pending)",
        ),
        documentation = "docs/formats/enigma2.md",
        notes = listOf(
            "Parental-control lock (blacklist file) is not handled yet.",
            "satellites.xml is used for satellite names only and is copied unchanged.",
        ),
    ) else FormatDescriptor(
        id = "enigma2.lamedb5",
        displayName = "Enigma2 settings (lamedb v5)",
        family = "Enigma2 (Linux receivers)",
        manufacturers = listOf("Enigma2 receivers (OpenATV and others that write lamedb5)"),
        models = listOf("Receivers that write 'eDVB services /5/'"),
        extensions = listOf("lamedb5", "lamedb"),
        versions = listOf("lamedb /5/"),
        level = SupportLevel.READ,
        capabilities = CAPABILITIES,
        verification = listOf("formats/enigma2 Enigma2AdapterTest: v5 fixture read test (fixture authored from the public format)"),
        documentation = "docs/formats/enigma2.md",
        notes = listOf("Writing v5 is disabled until verified with files from real receivers. Most images still read lamedb v4."),
    )

    // ------------------------------------------------------------------ detection

    private fun findLamedb(bundle: SourceBundle): SourceFile? =
        bundle.files.firstOrNull { it.name.equals("lamedb", true) || it.name.equals("lamedb5", true) }
            ?.takeIf { startsWithHeader(it) }
            ?: bundle.files.firstOrNull { startsWithHeader(it) }
            ?: bundle.files.firstOrNull { it.name.equals(if (version == 5) "lamedb5" else "lamedb", true) }

    private fun startsWithHeader(f: SourceFile): Boolean {
        val b = f.head(LAMEDB_HEADER.size + 3)
        val off = if (b.size >= 3 && b[0] == 0xEF.toByte() && b[1] == 0xBB.toByte() && b[2] == 0xBF.toByte()) 3 else 0
        return b.size >= off + LAMEDB_HEADER.size && LAMEDB_HEADER.indices.all { b[off + it] == LAMEDB_HEADER[it] }
    }

    override fun detect(bundle: SourceBundle, probes: Map<String, ProbeReport>): DetectionResult? {
        val lamedb = findLamedb(bundle) ?: return null
        val head = String(lamedb.head(4096), Charsets.ISO_8859_1)
        val fileVersion = Lamedb.versionOf(head)
        if (fileVersion != null && fileVersion != version) return null
        val structure = if (version == 4) head.contains("\ntransponders") || head.contains("\r\ntransponders")
        else head.lines().any { it.startsWith("t:") || it.startsWith("s:") }
        val dir = lamedb.path.substringBeforeLast('/', "")
        val hasBouquets = listOf("bouquets.tv", "bouquets.radio").any { find(bundle, dir, it) != null }
        val evidence = listOf(
            Evidence("File named '${lamedb.name}'", 15, lamedb.name.equals("lamedb", true) || lamedb.name.equals("lamedb5", true)),
            Evidence("Header 'eDVB services /$version/'", 60, fileVersion == version),
            Evidence(if (version == 4) "transponders / services sections" else "t:/s: records", 15, structure),
            Evidence("bouquets.tv / bouquets.radio in the same folder", 10, hasBouquets),
        )
        val involved = listOf(lamedb.path) + bundle.files.filter { it.name.startsWith("bouquets.") || it.name.startsWith("userbouquet.") || it.name == "satellites.xml" }.map { it.path }
        return DetectionResult.fromEvidence(descriptor.id, evidence, if (fileVersion != null) "lamedb v$fileVersion" else null, involved)
    }

    // ------------------------------------------------------------------ reading

    private fun find(bundle: SourceBundle, dir: String, name: String): SourceFile? {
        val path = if (dir.isEmpty()) name else "$dir/$name"
        return bundle.files.firstOrNull { it.path == path } ?: bundle.files.firstOrNull { it.path.equals(path, true) }
    }

    private fun decode(bytes: ByteArray): Pair<String, Charset> = try {
        Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString() to Charsets.UTF_8
    } catch (_: CharacterCodingException) {
        String(bytes, Charsets.ISO_8859_1) to Charsets.ISO_8859_1
    }

    override fun read(bundle: SourceBundle): ReadResult {
        val lamedbFile = findLamedb(bundle) ?: throw FormatException("No lamedb file found")
        val dir = lamedbFile.path.substringBeforeLast('/', "")
        val warnings = ArrayList<String>()
        val (text, charset) = decode(lamedbFile.bytes())
        if (charset != Charsets.UTF_8) warnings += "lamedb is not valid UTF-8; names are shown byte-for-byte (ISO-8859-1) and will be written back unchanged"
        val content = Lamedb.parse(text)
        if (content.version != version) throw FormatException("This adapter reads lamedb v$version, file is v${content.version}")
        warnings += content.warnings

        val satNames = find(bundle, dir, "satellites.xml")?.let { SatellitesXml.names(it.text()) } ?: emptyMap()
        val satellites = content.orbitals.values.distinct().sorted().map { pos ->
            Satellite(
                id = Lamedb.satelliteId(pos),
                name = satNames[pos.tenthsEast] ?: "",
                position = pos,
                extras = mapOf("e2.nameSource" to if (pos.tenthsEast in satNames) "satellites.xml" else "none"),
            )
        }

        val serviceIds = content.services.map { it.id }.toSet()
        val lists = ArrayList<ChannelList>()
        val extras = HashMap(content.fileExtras)
        extras[F_DIR] = dir
        extras[F_CHARSET_PREFIX + "lamedb"] = charset.name()
        val missing = ArrayList<String>()
        for ((indexName, listContent) in listOf("bouquets.tv" to ListContent.TV, "bouquets.radio" to ListContent.RADIO)) {
            val indexFile = find(bundle, dir, indexName) ?: continue
            val indexText = decode(indexFile.bytes()).first
            extras[Bouquets.F_INDEX_PREFIX + listContent.name] = indexText
            for (fileName in Bouquets.indexedFiles(indexText)) {
                val f = find(bundle, dir, fileName)
                if (f == null) { missing += fileName; warnings += "$indexName references missing file $fileName"; continue }
                if (lists.any { it.extras[Bouquets.X_FILE] == fileName }) { warnings += "$fileName is listed twice in $indexName"; continue }
                val (bText, bCharset) = decode(f.bytes())
                val list = Bouquets.parseList(fileName, bText, listContent, serviceIds)
                lists += list.copy(extras = list.extras + (X_CHARSET to bCharset.name()))
            }
        }
        if (missing.isNotEmpty()) extras[Bouquets.F_MISSING] = missing.joinToString("\n")
        val unresolved = lists.sumOf { l -> l.entries.count { it is com.uce.core.model.ListEntry.Opaque } }
        if (unresolved > 0) warnings += "$unresolved bouquet entr(ies) are kept verbatim (streams, sub-bouquets or references to services not in lamedb)"

        val db = ChannelDatabase(satellites, content.transponders, content.services, lists, extras)
        return ReadResult(db, "lamedb v${content.version}", warnings)
    }

    // ------------------------------------------------------------------ writing

    override fun write(database: ChannelDatabase, original: SourceBundle): WriteResult {
        if (version != 4) throw UnsupportedOperationException("Writing lamedb v5 is not enabled (support level 2)")
        val lamedbFile = findLamedb(original) ?: throw FormatException("Original bundle has no lamedb file")
        val dir = lamedbFile.path.substringBeforeLast('/', "")
        fun pathOf(name: String) = if (dir.isEmpty()) name else "$dir/$name"
        val warnings = ArrayList<String>()

        val lamedbCharset = Charset.forName(database.extras[F_CHARSET_PREFIX + "lamedb"] ?: "UTF-8")
        val lamedbText = Lamedb.writeV4(
            database.transponders,
            { t -> t.satelliteId?.let { database.satelliteById[it]?.position } },
            database.services,
            database.extras,
        )
        val files = ArrayList<SourceFile>()
        files += SourceFile(lamedbFile.path, lamedbText.toByteArray(lamedbCharset))

        // Assign file names to lists created in the app.
        val taken = database.lists.mapNotNull { it.extras[Bouquets.X_FILE] }.toMutableSet()
        val idRemap = HashMap<String, String>()
        val lists = database.lists.map { l ->
            if (l.extras[Bouquets.X_FILE] != null) l else {
                val ext = if (l.content == ListContent.RADIO) "radio" else "tv"
                val base = l.name.lowercase().replace(Regex("[^a-z0-9]+"), "_").trim('_').ifEmpty { "list" }
                var name = "userbouquet.uce_$base.$ext"
                var n = 2
                while (!taken.add(name)) name = "userbouquet.uce_${base}_${n++}.$ext"
                idRemap[l.id] = "b:$name"
                l.copy(extras = l.extras + (Bouquets.X_FILE to name))
            }
        }
        val dbForLists = database.copy(lists = lists)
        for (l in lists) {
            val cs = Charset.forName(l.extras[X_CHARSET] ?: "UTF-8")
            files += SourceFile(pathOf(l.extras[Bouquets.X_FILE]!!), Bouquets.writeList(l, dbForLists).toByteArray(cs))
        }
        val missing = database.extras[Bouquets.F_MISSING]?.split("\n")?.filter { it.isNotEmpty() }?.toSet() ?: emptySet()
        val originallyListed = HashSet<String>()
        for ((indexName, content) in listOf("bouquets.tv" to ListContent.TV, "bouquets.radio" to ListContent.RADIO)) {
            val originalIndex = database.extras[Bouquets.F_INDEX_PREFIX + content.name]
            originalIndex?.let { originallyListed += Bouquets.indexedFiles(it) }
            val forIndex = lists.filter { if (content == ListContent.RADIO) it.content == ListContent.RADIO else it.content != ListContent.RADIO }
            if (originalIndex == null && forIndex.isEmpty()) continue
            val text = Bouquets.writeIndex(originalIndex, content, forIndex, missing)
            val finalText = if (originalIndex != null && !originalIndex.endsWith("\n")) text.trimEnd('\r', '\n') else text
            files += SourceFile(pathOf(indexName), finalText.toByteArray(Charsets.UTF_8))
        }
        val currentFiles = lists.mapNotNull { it.extras[Bouquets.X_FILE] }.toSet()
        val removed = (originallyListed - currentFiles - missing).map { pathOf(it) }.toSet()

        val result = original.replacing(files, removed)
        val originalByPath = original.files.associateBy { it.path }
        val changed = files.filter { f -> originalByPath[f.path]?.sha256 != f.sha256 }.map { it.path } + removed.filter { it in originalByPath }
        if (database.services.any { it.locked }) warnings += "Lock flags are not written: Enigma2 parental control is stored in a separate file"
        return WriteResult(result, changed, warnings, idRemap)
    }
}

/** Minimal, safe reader for satellite names in satellites.xml (no XML parser, no external entities). */
internal object SatellitesXml {
    private val satTag = Regex("<sat\\b([^>]*)>")
    private fun attr(attrs: String, name: String) = Regex("\\b$name\\s*=\\s*\"([^\"]*)\"").find(attrs)?.groupValues?.get(1)

    private fun unescape(s: String) = s.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&")

    fun names(xml: String): Map<Int, String> {
        val out = LinkedHashMap<Int, String>()
        for (m in satTag.findAll(xml)) {
            val a = m.groupValues[1]
            val name = attr(a, "name") ?: continue
            val pos = attr(a, "position")?.toIntOrNull() ?: continue
            val p = runCatching { OrbitalPosition.fromUnsignedTenths(pos) }.getOrNull() ?: continue
            out.putIfAbsent(p.tenthsEast, unescape(name))
        }
        return out
    }
}
