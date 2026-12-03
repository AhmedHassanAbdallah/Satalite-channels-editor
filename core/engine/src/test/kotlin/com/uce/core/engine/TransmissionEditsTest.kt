package com.uce.core.engine

import com.uce.core.engine.edit.AddTransponder
import com.uce.core.engine.edit.DeleteTransponders
import com.uce.core.engine.edit.RemoveEmptyTransponders
import com.uce.core.engine.edit.RenameServices
import com.uce.core.engine.edit.SetServiceTransponder
import com.uce.core.engine.edit.UpdateSatellite
import com.uce.core.engine.match.NameTransfer
import com.uce.core.model.AudioStream
import com.uce.core.model.AudioCodec
import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ChannelList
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
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class TransmissionEditsTest {
    private fun tp(id: String, sat: String, mhz: Int, sr: Int = 27_500, pol: Polarization = Polarization.HORIZONTAL) =
        Transponder(id, sat, null, null, SatelliteTuning(mhz * 1000, sr * 1000, pol))

    private fun svc(id: String, tp: String, sid: Int, name: String, video: Int? = null, audio: Int? = null, type: Int = 1) =
        Service(id, tp, sid, type, name, pids = ServicePids(video = video, audio = listOfNotNull(audio).map { AudioStream(it, AudioCodec.MPEG) }))

    private fun db(sats: List<Satellite>, tps: List<Transponder>, services: List<Service>) = ChannelDatabase(
        sats, tps, services,
        listOf(ChannelList("main", "TV", ListRole.MAIN, ListContent.TV, services.map { ListEntry.ServiceRef(it.id) })),
    )

    private val nile = Satellite("sat:0", "Nilesat", OrbitalPosition(-70), setup = SatelliteSetup.KU_UNIVERSAL)

    @Test
    fun `transponder and satellite operations`() {
        val d = db(listOf(nile), listOf(tp("tp:0", "sat:0", 11747), tp("tp:1", "sat:0", 12149), tp("tp:2", "sat:0", 10992)),
            listOf(svc("a", "tp:0", 1, "A"), svc("b", "tp:0", 2, "B"), svc("c", "tp:1", 3, "C")))
        assertEquals(setOf("tp:2"), RemoveEmptyTransponders.emptyIds(d))
        assertEquals(listOf("tp:0", "tp:1"), RemoveEmptyTransponders.applyTo(d).transponders.map { it.id })

        val deleted = DeleteTransponders(setOf("tp:0")).applyTo(d)
        assertEquals(listOf("c"), deleted.services.map { it.id })
        assertEquals(listOf("c"), deleted.lists[0].entries.map { (it as ListEntry.ServiceRef).serviceId })
        assertEquals(2, DeleteTransponders.channelCount(d, setOf("tp:0")))

        val id = AddTransponder.newId(d)
        val added = AddTransponder(tp(id, "sat:0", 11111)).applyTo(d)
        assertEquals(4, added.transponders.size)
        assertFailsWith<IllegalArgumentException> { AddTransponder(tp("tp:0", "sat:0", 11111)).applyTo(d) }
        assertFailsWith<IllegalArgumentException> { AddTransponder(tp("x", "sat:9", 11111)).applyTo(d) }
        assertEquals(id, SetServiceTransponder(setOf("a"), id).applyTo(added).serviceById.getValue("a").transponderId)

        val moved = UpdateSatellite(nile.copy(name = " Nile ", setup = SatelliteSetup(9750, 10600, diseqcPort = 2))).applyTo(d)
        assertEquals("Nile", moved.satellites[0].name)
        assertEquals(2, moved.satellites[0].setup?.diseqcPort)
        assertEquals(listOf("X", "B", "C"), RenameServices(mapOf("a" to "X", "zz" to "Y", "b" to " ")).applyTo(d).services.map { it.name })
    }

    @Test
    fun `names are transferred from channels on the same transponder`() {
        val target = db(
            listOf(nile),
            listOf(tp("tp:0", "sat:0", 11747), tp("tp:1", "sat:0", 12149, pol = Polarization.VERTICAL)),
            listOf(
                svc("t1", "tp:0", 101, "CH 1", video = 0x100, audio = 0x101),
                svc("t2", "tp:0", 102, "CH 2", video = 0x200, audio = 0x201),
                svc("t3", "tp:1", 103, "CH 3", video = 0x300, audio = 0x301),
                svc("t4", "tp:1", 104, "Same"),
                svc("t5", "tp:0", 105, "No match"),
                svc("t6", "tp:0", 106, "Twice"),
            ),
        )
        val src = db(
            listOf(Satellite("s", "Nilesat 201", OrbitalPosition(-70))),
            // frequency and symbol rate differ slightly, within the tolerances
            listOf(tp("x0", "s", 11750, sr = 27_498), tp("x1", "s", 12149, pol = Polarization.VERTICAL), tp("x2", "s", 12149, pol = Polarization.HORIZONTAL)),
            listOf(
                svc("a", "x0", 101, "الجزيرة", video = 0x100, audio = 0x101),
                svc("b", "x0", 999, "MBC", video = 0x200, audio = 0x201), // other SID, same PIDs
                svc("c", "x2", 103, "Wrong polarisation"),
                svc("d", "x1", 104, "Same"),
                svc("e", "x0", 106, "One"), svc("f", "x0", 106, "Two"),
            ),
        )
        val r = NameTransfer.match(target, src)
        assertEquals(mapOf("t1" to "الجزيرة", "t2" to "MBC"), r.names)
        assertEquals(listOf(NameTransfer.Quality.SID_AND_PIDS, NameTransfer.Quality.PIDS), r.matches.map { it.quality })
        assertEquals(1, r.unchanged)
        assertEquals(1, r.ambiguous)
        assertEquals(2, r.unmatched) // t3 (only on the other polarisation) and t5

        val far = src.copy(satellites = listOf(Satellite("s", "Other", OrbitalPosition(260))))
        assertEquals(0, NameTransfer.match(target, far).matches.size)
    }
}
