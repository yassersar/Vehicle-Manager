import java.util.Properties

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

// Signing: the release build must use your own release key. Bazaar (and
// Google Play) refuse a package signed with the Android debug key, so this
// build has no fallback to the debug key. Give the key in
// android/keystore.properties (see keystore.properties.example) or in the
// environment: KEYSTORE_FILE, KEYSTORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD.
val keystoreProperties = Properties().apply {
    val file = rootProject.file("keystore.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

fun signingSetting(property: String, env: String): String? =
    keystoreProperties.getProperty(property)?.takeIf { it.isNotBlank() }
        ?: System.getenv(env)?.takeIf { it.isNotBlank() }

val keystorePath = signingSetting("storeFile", "KEYSTORE_FILE")
val hasReleaseKeystore = keystorePath != null && file(keystorePath).exists()
// An explicitly requested unsigned APK can be signed offline by the release owner.
val allowUnsignedRelease = System.getenv("ALLOW_UNSIGNED_RELEASE") == "true"

android {
    namespace = "ir.motomanager.app"
    compileSdk = 34

    defaultConfig {
        applicationId = "ir.motomanager.app"
        minSdk = 23
        targetSdk = 34
        versionCode = System.getenv("VERSION_CODE")?.toIntOrNull() ?: 21
        versionName = System.getenv("VERSION_NAME") ?: "1.0.21"
    }

    if (hasReleaseKeystore) {
        signingConfigs {
            create("release") {
                storeFile = file(keystorePath!!)
                storePassword = signingSetting("storePassword", "KEYSTORE_PASSWORD")
                keyAlias = signingSetting("keyAlias", "KEY_ALIAS") ?: "motomanager"
                keyPassword = signingSetting("keyPassword", "KEY_PASSWORD")
                    ?: signingSetting("storePassword", "KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".test"
            versionNameSuffix = "-test"
        }
        release {
            isMinifyEnabled = false
            signingConfig = if (hasReleaseKeystore) signingConfigs.getByName("release") else null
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

// Refuse an accidental unsigned release; opt in only for a separately
// labelled offline-signing artifact, never an installable APK.
tasks.matching { it.name == "assembleRelease" || it.name == "bundleRelease" }.configureEach {
    doFirst {
        if (!hasReleaseKeystore && !(allowUnsignedRelease && name == "assembleRelease")) {
            throw org.gradle.api.GradleException(
                "No release key found. Bazaar rejects APKs signed with the debug key. " +
                    "Create android/keystore.properties (see keystore.properties.example) " +
                    "or set KEYSTORE_FILE, KEYSTORE_PASSWORD, KEY_ALIAS and KEY_PASSWORD."
            )
        }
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
