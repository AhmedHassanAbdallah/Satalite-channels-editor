package com.uce.formats.catalog

/**
 * Status of device families that do NOT have an adapter yet. Shown on the compatibility screen
 * so the app never implies support it does not have. Families move to [BuiltInFormats] once an
 * adapter with tests exists.
 */
enum class ResearchState {
    /** Samples exist in the reference archive but have not been analysed yet. */
    SAMPLES_AVAILABLE_NOT_ANALYSED,
    /** Analysis started; structure not understood well enough to parse. */
    ANALYSING,
    /** No samples available; needs files exported from real devices. */
    NEEDS_SAMPLES,
}

data class ResearchItem(
    val family: String,
    val kind: Kind,
    val state: ResearchState,
    val note: String,
) {
    enum class Kind { RECEIVER, SMART_TV }
}

object ResearchStatus {
    val items: List<ResearchItem> = listOf(
        ResearchItem("GX .sdx (Qmax, H-series H3–H10, Salik …)", ResearchItem.Kind.RECEIVER, ResearchState.ANALYSING,
            "25 samples analysed: the content is compressed or encrypted and the structure is unknown. (GX .chl files are supported.)"),
        ResearchItem("SIPDB (Golden Menu receivers)", ResearchItem.Kind.RECEIVER, ResearchState.SAMPLES_AVAILABLE_NOT_ANALYSED,
            "4 samples in the reference archive; not analysed yet."),
        ResearchItem("Full flash images (e.g. H1 MINI PLUS 4 MB dumps)", ResearchItem.Kind.RECEIVER, ResearchState.ANALYSING,
            "Whole-memory dumps, not channel lists; the channel area has not been located. (Sunplus db15 .bin files are supported separately: read + channel editing.)"),
        ResearchItem("ALi / MStar / Novatek / Broadcom based receivers", ResearchItem.Kind.RECEIVER, ResearchState.NEEDS_SAMPLES, "Need channel files exported from real devices."),
        ResearchItem("Starsat, Tiger, Geant, MediaStar, Echolink, Samsat, Truman, Vision", ResearchItem.Kind.RECEIVER, ResearchState.NEEDS_SAMPLES, "Brands often reuse chipset-vendor formats; must be verified per model."),
        ResearchItem("Samsung TV", ResearchItem.Kind.SMART_TV, ResearchState.NEEDS_SAMPLES, "Export/import via USB varies by series and year."),
        ResearchItem("LG TV", ResearchItem.Kind.SMART_TV, ResearchState.NEEDS_SAMPLES, "Export/import availability varies by model and webOS version."),
        ResearchItem("Sony, Philips, TCL, Hisense, Panasonic, Toshiba, Sharp, Xiaomi", ResearchItem.Kind.SMART_TV, ResearchState.NEEDS_SAMPLES, "Android/Google TV models do not share one database format."),
    )
}
