plugins { alias(libs.plugins.kotlin.jvm) }

// Aggregates every built-in Format Adapter. Adding a new device family = new module + one line here.
dependencies {
    api(project(":core:engine"))
    implementation(project(":formats:enigma2"))
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}
