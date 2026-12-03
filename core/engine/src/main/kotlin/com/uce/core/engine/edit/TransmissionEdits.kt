package com.uce.core.engine.edit

import com.uce.core.model.ChannelDatabase
import com.uce.core.model.Satellite
import com.uce.core.model.Transponder

/** Replaces a satellite (name, position, antenna setup); its id must already exist. */
data class UpdateSatellite(val satellite: Satellite) : EditOperation {
    override val description get() = "Edit satellite ${satellite.displayName}"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        require(satellite.id in db.satelliteById) { "Unknown satellite ${satellite.id}" }
        require(satellite.name.isNotBlank()) { "Name cannot be empty" }
        return db.copy(satellites = db.satellites.map { if (it.id == satellite.id) satellite.copy(name = satellite.name.trim()) else it })
    }
}

/** Replaces a transponder's tuning / satellite; its id must already exist. */
data class UpdateTransponder(val transponder: Transponder) : EditOperation {
    override val description get() = "Edit transponder ${transponder.tuning.summary()}"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        require(transponder.id in db.transponderById) { "Unknown transponder ${transponder.id}" }
        require(transponder.satelliteId == null || transponder.satelliteId in db.satelliteById) { "Unknown satellite ${transponder.satelliteId}" }
        return db.copy(transponders = db.transponders.map { if (it.id == transponder.id) transponder else it })
    }
}

/** Adds a transponder. The id only has to be unique in the project; the writer assigns the file's own id. */
data class AddTransponder(val transponder: Transponder) : EditOperation {
    override val description get() = "Add transponder ${transponder.tuning.summary()}"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        require(transponder.id !in db.transponderById) { "Duplicate transponder id ${transponder.id}" }
        require(transponder.satelliteId == null || transponder.satelliteId in db.satelliteById) { "Unknown satellite ${transponder.satelliteId}" }
        return db.copy(transponders = db.transponders + transponder)
    }

    companion object {
        /** A project-unique id for a new transponder. */
        fun newId(db: ChannelDatabase): String = generateSequence(1) { it + 1 }.map { "new-tp:$it" }.first { it !in db.transponderById }
    }
}

/** Deletes transponders together with the channels on them (and every list entry of those channels). */
data class DeleteTransponders(val transponderIds: Set<String>) : EditOperation {
    override val description get() = "Delete ${transponderIds.size} transponder(s)"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        val services = db.services.filter { it.transponderId in transponderIds }.mapTo(HashSet()) { it.id }
        return DeleteServices(services).applyTo(db).let { d -> d.copy(transponders = d.transponders.filterNot { it.id in transponderIds }) }
    }

    companion object {
        fun channelCount(db: ChannelDatabase, transponderIds: Set<String>) = db.services.count { it.transponderId in transponderIds }
    }
}

/** Removes every transponder that no channel uses. */
object RemoveEmptyTransponders : EditOperation {
    override val description get() = "Remove empty transponders"
    fun emptyIds(db: ChannelDatabase): Set<String> {
        val used = db.services.mapTo(HashSet()) { it.transponderId }
        return db.transponders.filter { it.id !in used }.mapTo(LinkedHashSet()) { it.id }
    }
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        val empty = emptyIds(db)
        return db.copy(transponders = db.transponders.filterNot { it.id in empty })
    }
}

/** Moves channels to another transponder (same SID and PIDs; used to fix a channel that moved frequency). */
data class SetServiceTransponder(val serviceIds: Set<String>, val transponderId: String) : EditOperation {
    override val description get() = "Move ${serviceIds.size} channel(s) to another transponder"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        require(transponderId in db.transponderById) { "Unknown transponder $transponderId" }
        return db.copy(services = db.services.map { if (it.id in serviceIds) it.copy(transponderId = transponderId) else it })
    }
}

/** Renames many channels at once (e.g. names transferred from another file). Unknown ids are ignored. */
data class RenameServices(val names: Map<String, String>) : EditOperation {
    override val description get() = "Rename ${names.size} channel(s)"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase = db.copy(services = db.services.map { s ->
        names[s.id]?.trim()?.takeIf { it.isNotEmpty() }?.let { s.copy(name = it) } ?: s
    })
}
