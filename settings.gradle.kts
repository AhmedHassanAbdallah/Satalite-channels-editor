pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google\\.android.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google\\.android.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
    }
}

rootProject.name = "UniversalChannelEditor"

// Pure Kotlin/JVM modules: the format engine is platform-independent so that every
// adapter can be tested on the JVM (round-trip tests) and reused by the research CLI.
include(":core:model")
include(":core:engine")
include(":formats:enigma2")
include(":formats:gx")
include(":formats:sunplus")
include(":formats:catalog")
include(":tools:format-lab")

// The Android application lives in a separate Gradle build (android/) that consumes these
// modules through a composite build (includeBuild). This keeps the engine buildable and
// testable on a plain JDK, without the Android SDK.
