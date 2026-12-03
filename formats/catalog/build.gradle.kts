plugins { alias(libs.plugins.kotlin.jvm) }

// Aggregates every built-in Format Adapter. Adding a new device family = new module + one line here.
dependencies {
    api(project(":core:engine"))
    implementation(project(":formats:enigma2"))
    implementation(project(":formats:gx"))
    implementation(project(":formats:sunplus"))
    testImplementation(libs.kotlin.test)
    testImplementation(libs.kotlinx.serialization.json)
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}

// PrivateSamplesTest reads real receiver files from UCE_PRIVATE_SAMPLES (never committed); rerun when it is set.
tasks.withType<Test>().configureEach {
    val samples = System.getenv("UCE_PRIVATE_SAMPLES").orEmpty()
    environment("UCE_PRIVATE_SAMPLES", samples)
    inputs.property("privateSamples", samples)
    if (samples.isNotEmpty()) outputs.upToDateWhen { false }
    testLogging { showStandardStreams = samples.isNotEmpty() }
}
