package com.uce.core.engine.format

/** Holds all available adapters. New device families are added by registering another adapter. */
class FormatRegistry(adapters: List<FormatAdapter>) {
    val adapters: List<FormatAdapter> = adapters.toList()

    init {
        val dup = adapters.groupBy { it.descriptor.id }.filterValues { it.size > 1 }.keys
        require(dup.isEmpty()) { "Duplicate adapter ids: $dup" }
        adapters.forEach { a ->
            require(a.descriptor.level == SupportLevel.DETECT || a.descriptor.verification.isNotEmpty()) {
                "Adapter ${a.descriptor.id} declares ${a.descriptor.level} without listing its verification"
            }
        }
    }

    fun byId(id: String): FormatAdapter? = adapters.firstOrNull { it.descriptor.id == id }

    val descriptors: List<FormatDescriptor> get() = adapters.map { it.descriptor }
}
