package com.uce.formats.enigma2

import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ChannelList
import com.uce.core.model.ListContent
import com.uce.core.model.ListEntry
import com.uce.core.model.ListRole

/**
 * Enigma2 bouquets:
 *  - bouquets.tv / bouquets.radio: index files listing userbouquet files
 *      #SERVICE 1:7:1:0:0:0:0:0:0:0:FROM BOUQUET "userbouquet.favourites.tv" ORDER BY bouquet
 *  - userbouquet.*.tv / .radio: one channel list each
 *      #NAME Favourites (TV)
 *      #SERVICE 1:0:19:2B66:3F3:1:C00000:0:0:0:      (type:flags:stype:sid:tsid:onid:ns:…, hex)
 *      #SERVICE 1:64:0:0:0:0:0:0:0:0::--- News ---   (marker)
 *      #DESCRIPTION --- News ---
 * Entries the model does not interpret (streams, sub-bouquets, references to services missing
 * from lamedb) become [ListEntry.Opaque] and are written back verbatim.
 */
internal object Bouquets {
    const val X_FILE = "e2.file"
    const val X_NAME_LINE = "e2.nameLine"
    const val X_EOL = "e2.eol"
    const val X_FINAL_EOL = "e2.finalEol"
    const val F_INDEX_PREFIX = "e2.index."
    const val F_MISSING = "e2.missingBouquets"

    private val fromBouquet = Regex("FROM BOUQUET \"([^\"]+)\"")

    data class Ref(val type: Int, val flags: Int, val data: List<Long>, val path: String, val name: String)

    fun parseRef(ref: String): Ref? {
        val f = ref.trim().split(':')
        if (f.size < 10) return null
        val type = f[0].toIntOrNull() ?: return null
        val flags = f[1].toIntOrNull() ?: return null
        val data = (2..9).map { f[it].toLongOrNull(16) ?: return null }
        val path = f.getOrElse(10) { "" }
        val name = if (f.size > 11) f.subList(11, f.size).joinToString(":") else ""
        return Ref(type, flags, data, path, name)
    }

    fun indexedFiles(indexText: String): List<String> =
        indexText.lines().mapNotNull { line -> if (line.startsWith("#SERVICE")) fromBouquet.find(line)?.groupValues?.get(1) else null }

    private const val FLAG_MARKER = 64
    private const val FLAG_DIRECTORY = 7

    private fun resolve(ref: Ref, serviceIds: Set<String>): String? {
        if (ref.type != 1 || ref.flags != 0) return null
        val (_, sid, tsid, onid, ns) = ref.data
        val id = Lamedb.serviceId(sid.toInt(), ns, tsid.toInt(), onid.toInt())
        return id.takeIf { it in serviceIds }
    }

    /** Parses one userbouquet file into a [ChannelList]. */
    fun parseList(fileName: String, text: String, content: ListContent, serviceIds: Set<String>): ChannelList {
        val eol = if (text.contains("\r\n")) "\r\n" else "\n"
        val finalEol = text.endsWith(eol)
        val lines = text.split(eol).let { if (finalEol) it.dropLast(1) else it }
        var name = fileName
        var nameLine: String? = null
        // Group lines into entries: a #SERVICE line plus an optional following #DESCRIPTION.
        val groups = ArrayList<MutableList<String>>()
        for ((i, line) in lines.withIndex()) {
            when {
                i == 0 && line.startsWith("#NAME") -> { nameLine = line; name = line.removePrefix("#NAME").trim() }
                line.startsWith("#SERVICE") -> groups += mutableListOf(line)
                line.startsWith("#DESCRIPTION") && groups.isNotEmpty() && groups.last().size == 1 &&
                    groups.last()[0].startsWith("#SERVICE") -> groups.last() += line
                else -> groups += mutableListOf(line)
            }
        }
        val entries = groups.map { g -> classify(g, serviceIds) }
        return ChannelList(
            id = "b:$fileName",
            name = name,
            role = ListRole.BOUQUET,
            content = content,
            entries = entries,
            extras = buildMap {
                put(X_FILE, fileName)
                nameLine?.let { put(X_NAME_LINE, it) }
                put(X_EOL, eol)
                put(X_FINAL_EOL, finalEol.toString())
            },
        )
    }

    private fun classify(lines: List<String>, serviceIds: Set<String>): ListEntry {
        val first = lines.first()
        val description = lines.getOrNull(1)?.removePrefix("#DESCRIPTION")?.removePrefix(" ")
        if (!first.startsWith("#SERVICE")) return ListEntry.Opaque(first, lines)
        val ref = parseRef(first.removePrefix("#SERVICE").trim()) ?: return ListEntry.Opaque(first, lines)
        val raw = lines.joinToString("\n")
        if (ref.flags and FLAG_MARKER != 0) return ListEntry.Marker(description ?: ref.name, raw)
        resolve(ref, serviceIds)?.let { return ListEntry.ServiceRef(it, raw, description) }
        val label = description ?: ref.name.ifEmpty { if (ref.flags == FLAG_DIRECTORY) "Sub-bouquet" else first.removePrefix("#SERVICE ").take(60) }
        return ListEntry.Opaque(label, lines)
    }

    /** Re-interprets the raw lines of an entry; used to decide whether they can be written verbatim. */
    private fun sameAsRaw(entry: ListEntry, serviceIds: Set<String>): Boolean {
        val raw = when (entry) {
            is ListEntry.ServiceRef -> entry.rawRef
            is ListEntry.Marker -> entry.rawRef
            is ListEntry.Opaque -> return true
        } ?: return false
        return classify(raw.split("\n"), serviceIds) == entry
    }

    fun writeList(list: ChannelList, db: ChannelDatabase): String {
        val eol = list.extras[X_EOL] ?: "\n"
        val serviceIds = db.serviceById.keys
        val out = ArrayList<String>()
        val nameLine = list.extras[X_NAME_LINE]
        out += if (nameLine != null && nameLine.removePrefix("#NAME").trim() == list.name) nameLine else "#NAME ${list.name}"
        var markerIndex = list.entries.filterIsInstance<ListEntry.Marker>()
            .mapNotNull { m -> m.rawRef?.let { parseRef(it.lines().first().removePrefix("#SERVICE").trim())?.data?.get(0) } }
            .maxOrNull() ?: 0L
        for (e in list.entries) {
            if (sameAsRaw(e, serviceIds)) {
                when (e) {
                    is ListEntry.ServiceRef -> out += e.rawRef!!.split("\n")
                    is ListEntry.Marker -> out += e.rawRef!!.split("\n")
                    is ListEntry.Opaque -> out += e.rawLines
                }
                continue
            }
            when (e) {
                is ListEntry.ServiceRef -> {
                    val s = db.serviceById[e.serviceId] ?: continue
                    val t = db.transponderById[s.transponderId]
                    val ns = t?.extras?.get(Lamedb.X_NAMESPACE)?.toLong(16) ?: 0L
                    out += "#SERVICE 1:0:%X:%X:%X:%X:%X:0:0:0:".format(s.serviceType, s.serviceId, t?.transportStreamId ?: 0, t?.originalNetworkId ?: 0, ns)
                    e.customName?.let { out += "#DESCRIPTION $it" }
                }
                is ListEntry.Marker -> {
                    markerIndex++
                    out += "#SERVICE 1:64:%X:0:0:0:0:0:0:0::%s".format(markerIndex, e.text)
                    out += "#DESCRIPTION ${e.text}"
                }
                is ListEntry.Opaque -> out += e.rawLines
            }
        }
        val finalEol = list.extras[X_FINAL_EOL]?.toBooleanStrictOrNull() ?: true
        return out.joinToString(eol) + if (finalEol) eol else ""
    }

    /** Rebuilds an index file (bouquets.tv / bouquets.radio), keeping unrelated lines and lines for missing files. */
    fun writeIndex(originalText: String?, content: ListContent, lists: List<ChannelList>, missing: Set<String>): String {
        val eol = if (originalText?.contains("\r\n") == true) "\r\n" else "\n"
        val byFile = lists.associateBy { it.extras[X_FILE] }
        val used = HashSet<String>()
        val out = ArrayList<String>()
        if (originalText != null) {
            val finalEol = originalText.endsWith(eol)
            val lines = originalText.split(eol).let { if (finalEol) it.dropLast(1) else it }
            for (line in lines) {
                val file = if (line.startsWith("#SERVICE")) fromBouquet.find(line)?.groupValues?.get(1) else null
                when {
                    file == null -> out += line
                    file in byFile -> { if (used.add(file)) out += line }
                    file in missing -> out += line
                    else -> {} // list deleted by the user
                }
            }
        } else {
            out += if (content == ListContent.RADIO) "#NAME User - bouquets (Radio)" else "#NAME User - bouquets (TV)"
        }
        val typeCode = if (content == ListContent.RADIO) 2 else 1
        for (l in lists) {
            val file = l.extras[X_FILE] ?: continue
            if (file !in used) out += "#SERVICE 1:7:$typeCode:0:0:0:0:0:0:0:FROM BOUQUET \"$file\" ORDER BY bouquet"
        }
        return out.joinToString(eol) + eol
    }
}
