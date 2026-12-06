plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// The web app lives in ../web and is copied into the APK assets at build time,
// so the repository only keeps one copy of it.
val webDir = rootProject.file("../web")
val generatedAssets = layout.buildDirectory.dir("generated/webAssets")

val copyWebAssets = tasks.register<Copy>("copyWebAssets") {
    from(webDir) {
        // The service worker is only useful over http(s) and would fight the
        // bundled assets, so the APK ships without it.
        exclude("sw.js")
    }
    into(generatedAssets)
}

// Signing: set KEYSTORE_FILE, KEYSTORE_PASSWORD, KEY_ALIAS and KEY_PASSWORD in
// the environment (the GitHub workflow does this). Without a keystore the
// release build falls back to the debug key so the APK stays installable.
val keystorePath = System.getenv("KEYSTORE_FILE")
val hasReleaseKeystore = keystorePath != null && !keystorePath.isNullOrBlank() && file(keystorePath).exists()

android {
    namespace = "ir.motomanager.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "ir.motomanager.app"
        minSdk = 23
        targetSdk = 34
        versionCode = System.getenv("VERSION_CODE")?.toIntOrNull() ?: 1
        versionName = System.getenv("VERSION_NAME") ?: "1.0"
    }

    if (hasReleaseKeystore) {
        signingConfigs {
            create("release") {
                storeFile = file(keystorePath!!)
                storePassword = System.getenv("KEYSTORE_PASSWORD")
                keyAlias = System.getenv("KEY_ALIAS") ?: "motomanager"
                keyPassword = System.getenv("KEY_PASSWORD") ?: System.getenv("KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    sourceSets.getByName("main").assets.srcDir(generatedAssets)

    packaging {
        resources.excludes += setOf("META-INF/*.kotlin_module", "META-INF/LICENSE*")
    }
}

// Every task that consumes the bundled assets must declare the copy as a
// dependency; Gradle rejects the release build otherwise. Task names differ by
// AGP version (mergeReleaseAssets, lintVitalAnalyzeRelease,
// generateReleaseLintVitalReportModel, ...), so match any name that ends with
// Assets or mentions lint in any case.
tasks.matching {
    it.name != copyWebAssets.name &&
        (it.name.endsWith("Assets") || it.name.contains("lint", ignoreCase = true))
}.configureEach {
    dependsOn(copyWebAssets)
}

dependencies {
    implementation("androidx.webkit:webkit:1.11.0")
}
