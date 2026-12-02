package com.uce.core.engine.compare

import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ListEntry

/** Renames entity ids (and every reference to them) without touching any other field. */
object IdRemap {
    fun apply(db: ChannelDatabase, map: Map<String, String>): ChannelDatabase {
        if (map.isEmpty()) return db
        fun r(id: String) = map[id] ?: id
        return db.copy(
            satellites = db.satellites.map { it.copy(id = r(it.id)) },
            transponders = db.transponders.map { t -> t.copy(id = r(t.id), satelliteId = t.satelliteId?.let(::r)) },
            services = db.services.map { s -> s.copy(id = r(s.id), transponderId = r(s.transponderId)) },
            lists = db.lists.map { l ->
                l.copy(
                    id = r(l.id),
                    entries = l.entries.map { e -> if (e is ListEntry.ServiceRef) e.copy(serviceId = r(e.serviceId)) else e },
                )
            },
        )
    }
}
