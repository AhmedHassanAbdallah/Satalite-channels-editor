plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
    application
}

application {
    mainClass.set("com.uce.tools.formatlab.MainKt")
    applicationName = "format-lab"
    applicationDefaultJvmArgs = listOf("-Dfile.encoding=UTF-8", "-Dstdout.encoding=UTF-8", "-Xmx2g")
}

dependencies {
    implementation(project(":formats:catalog"))
    implementation(libs.kotlinx.serialization.json)
    testImplementation(libs.kotlin.test)
    testImplementation(libs.junit.jupiter)
    testRuntimeOnly(libs.junit.platform.launcher)
}

// `./gradlew :tools:format-lab:run --args="..."`: resolve relative paths from the repository root.
tasks.named<JavaExec>("run") {
    workingDir = rootProject.projectDir
}
