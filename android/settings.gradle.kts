pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
    versionCatalogs {
        create("libs") { from(files("../gradle/libs.versions.toml")) }
    }
}

rootProject.name = "UniversalChannelEditorAndroid"

// The platform-independent engine (model, detection, adapters) is built from the repository root
// and substituted for the com.uce:* dependencies below.
includeBuild("..")

include(":app")
