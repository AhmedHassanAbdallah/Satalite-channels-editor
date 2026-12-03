plugins { alias(libs.plugins.kotlin.jvm) }

dependencies {
    api(project(":core:engine"))
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}
