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
        ResearchItem("GX (GX6605 / GX6605H, Chmax, H-series …)", ResearchItem.Kind.RECEIVER, ResearchState.SAMPLES_AVAILABLE_NOT_ANALYSED,
            "Reference archive lists BIN/SDX/DB samples; the archive was not available to the build yet."),
        ResearchItem("Sunplus (Vanilla HSP, HSP V1–V3, Combo, Multistream …)", ResearchItem.Kind.RECEIVER, ResearchState.SAMPLES_AVAILABLE_NOT_ANALYSED,
            "Reference archive lists samples; analysis pending."),
        ResearchItem("Other receivers in the reference archive (Qmax, Salik, Star Net, Omega, Power Star, Royal, Sega …)", ResearchItem.Kind.RECEIVER, ResearchState.SAMPLES_AVAILABLE_NOT_ANALYSED,
            "Folder names are not proof of format; each file is classified by content."),
        ResearchItem("ALi / MStar / Novatek / Broadcom based receivers", ResearchItem.Kind.RECEIVER, ResearchState.NEEDS_SAMPLES, "Need channel files exported from real devices."),
        ResearchItem("Starsat, Tiger, Geant, MediaStar, Echolink, Samsat, Truman, Vision", ResearchItem.Kind.RECEIVER, ResearchState.NEEDS_SAMPLES, "Brands often reuse chipset-vendor formats; must be verified per model."),
        ResearchItem("Samsung TV", ResearchItem.Kind.SMART_TV, ResearchState.NEEDS_SAMPLES, "Export/import via USB varies by series and year."),
        ResearchItem("LG TV", ResearchItem.Kind.SMART_TV, ResearchState.NEEDS_SAMPLES, "Export/import availability varies by model and webOS version."),
        ResearchItem("Sony, Philips, TCL, Hisense, Panasonic, Toshiba, Sharp, Xiaomi", ResearchItem.Kind.SMART_TV, ResearchState.NEEDS_SAMPLES, "Android/Google TV models do not share one database format."),
    )
}
