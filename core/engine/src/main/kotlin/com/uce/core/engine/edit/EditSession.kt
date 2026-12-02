package com.uce.core.engine.edit

import com.uce.core.model.ChannelDatabase
import com.uce.core.model.ChannelList
import com.uce.core.model.ListEntry
import com.uce.core.model.SatelliteTuning
import com.uce.core.model.Service

/** An undoable change of the universal model. Operations are pure functions of the database. */
sealed interface EditOperation {
    val description: String
    fun applyTo(db: ChannelDatabase): ChannelDatabase
}

data class RenameService(val serviceId: String, val newName: String) : EditOperation {
    override val description get() = "Rename → $newName"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        require(newName.isNotBlank()) { "Name cannot be empty" }
        require(serviceId in db.serviceById) { "Unknown service $serviceId" }
        return db.copy(services = db.services.map { if (it.id == serviceId) it.copy(name = newName.trim()) else it })
    }
}

/** Deletes services and every list entry that points at them. */
data class DeleteServices(val serviceIds: Set<String>) : EditOperation {
    override val description get() = "Delete ${serviceIds.size} channel(s)"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase = db.copy(
        services = db.services.filterNot { it.id in serviceIds },
        lists = db.lists.map { l -> l.copy(entries = l.entries.filterNot { it is ListEntry.ServiceRef && it.serviceId in serviceIds }) },
    )
}

data class SetHidden(val serviceIds: Set<String>, val hidden: Boolean) : EditOperation {
    override val description get() = if (hidden) "Hide ${serviceIds.size}" else "Show ${serviceIds.size}"
    override fun applyTo(db: ChannelDatabase) = db.copy(services = db.services.map { if (it.id in serviceIds) it.copy(hidden = hidden) else it })
}

data class SetLocked(val serviceIds: Set<String>, val locked: Boolean) : EditOperation {
    override val description get() = if (locked) "Lock ${serviceIds.size}" else "Unlock ${serviceIds.size}"
    override fun applyTo(db: ChannelDatabase) = db.copy(services = db.services.map { if (it.id in serviceIds) it.copy(locked = locked) else it })
}

/** Moves the entries at [indices] of a list so that they start at [targetIndex] (relative to the list without them). */
data class MoveEntries(val listId: String, val indices: List<Int>, val targetIndex: Int) : EditOperation {
    override val description get() = "Move ${indices.size} entr(ies)"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase = db.updateList(listId) { list ->
        val sorted = indices.distinct().sorted()
        require(sorted.all { it in list.entries.indices }) { "Index out of range" }
        val moving = sorted.map { list.entries[it] }
        val rest = list.entries.filterIndexed { i, _ -> i !in sorted.toSet() }.toMutableList()
        val at = targetIndex.coerceIn(0, rest.size)
        rest.addAll(at, moving)
        list.copy(entries = rest)
    }
}

data class RemoveEntries(val listId: String, val indices: Set<Int>) : EditOperation {
    override val description get() = "Remove ${indices.size} from list"
    override fun applyTo(db: ChannelDatabase) = db.updateList(listId) { l -> l.copy(entries = l.entries.filterIndexed { i, _ -> i !in indices }) }
}

data class AddToList(val listId: String, val serviceIds: List<String>) : EditOperation {
    override val description get() = "Add ${serviceIds.size} to list"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase {
        require(serviceIds.all { it in db.serviceById }) { "Unknown service" }
        return db.updateList(listId) { l ->
            val present = l.entries.filterIsInstance<ListEntry.ServiceRef>().map { it.serviceId }.toSet()
            l.copy(entries = l.entries + serviceIds.filterNot { it in present }.map { ListEntry.ServiceRef(it) })
        }
    }
}

enum class SortKey { NAME, SATELLITE_FREQUENCY, SERVICE_TYPE }

/** Sorts the service entries of a list; markers and opaque entries keep their relative order at the end. */
data class SortList(val listId: String, val key: SortKey, val descending: Boolean = false) : EditOperation {
    override val description get() = "Sort by $key"
    override fun applyTo(db: ChannelDatabase): ChannelDatabase = db.updateList(listId) { l ->
        val refs = l.entries.filterIsInstance<ListEntry.ServiceRef>()
        val others = l.entries.filterNot { it is ListEntry.ServiceRef }
        fun svc(e: ListEntry.ServiceRef): Service? = db.serviceById[e.serviceId]
        val comparator: Comparator<ListEntry.ServiceRef> = when (key) {
            SortKey.NAME -> compareBy(String.CASE_INSENSITIVE_ORDER) { e: ListEntry.ServiceRef -> e.customName ?: svc(e)?.name ?: "" }
            SortKey.SATELLITE_FREQUENCY -> compareBy<ListEntry.ServiceRef>(
                { e -> svc(e)?.let { db.satelliteOf(it)?.position?.tenthsEast } ?: Int.MAX_VALUE },
                { e -> (svc(e)?.let { db.transponderOf(it)?.tuning } as? SatelliteTuning)?.frequencyKHz ?: Int.MAX_VALUE },
                { e -> svc(e)?.name ?: "" },
            )
            SortKey.SERVICE_TYPE -> compareBy<ListEntry.ServiceRef>({ e -> svc(e)?.kind?.ordinal ?: 99 }, { e -> svc(e)?.name ?: "" })
        }
        val sorted = refs.sortedWith(if (descending) comparator.reversed() else comparator)
        l.copy(entries = sorted + others)
    }
}

internal fun ChannelDatabase.updateList(listId: String, f: (ChannelList) -> ChannelList): ChannelDatabase {
    require(lists.any { it.id == listId }) { "Unknown list $listId" }
    return copy(lists = lists.map { if (it.id == listId) f(it) else it })
}

/**
 * Editing session over an immutable database with bounded undo/redo history.
 * Thread-confined: callers (e.g. a ViewModel) serialise access.
 */
class EditSession(initial: ChannelDatabase, private val maxHistory: Int = 200) {
    private val undoStack = ArrayDeque<Pair<ChannelDatabase, EditOperation>>()
    private val redoStack = ArrayDeque<Pair<ChannelDatabase, EditOperation>>()
    private val saved: ChannelDatabase = initial

    var current: ChannelDatabase = initial
        private set

    val canUndo: Boolean get() = undoStack.isNotEmpty()
    val canRedo: Boolean get() = redoStack.isNotEmpty()
    val isDirty: Boolean get() = current !== saved
    val history: List<String> get() = undoStack.map { it.second.description }

    fun apply(op: EditOperation): ChannelDatabase {
        val next = op.applyTo(current)
        undoStack.addLast(current to op)
        if (undoStack.size > maxHistory) undoStack.removeFirst()
        redoStack.clear()
        current = next
        return current
    }

    fun undo(): ChannelDatabase {
        val (previous, op) = undoStack.removeLastOrNull() ?: return current
        redoStack.addLast(current to op)
        current = previous
        return current
    }

    fun redo(): ChannelDatabase {
        val (_, op) = redoStack.removeLastOrNull() ?: return current
        undoStack.addLast(current to op)
        current = op.applyTo(current)
        return current
    }
}
