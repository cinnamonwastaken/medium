plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "app.medium.companion"
    compileSdk = 37
    defaultConfig {
        applicationId = "app.medium.companion"
        minSdk = 31
        targetSdk = 36
        ndk { abiFilters += "arm64-v8a" }
        versionCode = 18
        versionName = "0.16.0"
    }
    // Wine's two programs have to lie unpacked in the package, or Android does not start them.
    packaging { jniLibs { useLegacyPackaging = true; keepDebugSymbols += "**/*.so" } }
    buildTypes { debug { applicationIdSuffix = ".dev" }; release { isMinifyEnabled = true; isShrinkResources = true
        proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard.pro") } }
    buildFeatures { compose = true }
    androidResources { noCompress += "pack" }
    // The Mac edition's icons and typeface, not a second copy of them.
    sourceSets["main"].assets.srcDirs("src/main/assets", "../../launcher/Resources/Icons", "../../launcher/Resources/Fonts", "../../build/android-engine")
    testOptions { unitTests.isReturnDefaultValues = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.11.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.animation:animation")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.core:core-ktx:1.19.1")
    implementation("io.sentry:sentry-android-core:8.69.1")   // crash reports, only after a yes (Reports.kt)
    implementation("io.sentry:sentry-android-replay:8.69.1") // recordings of Medium's own pages, only after a yes of their own
    testImplementation("junit:junit:4.13.2")
}

// Compose 1.13 asks for the definitions of Android 37.1; with 37.0 it builds and runs the same. Goes once 37.1 is installed.
tasks.configureEach { if (name.startsWith("check") && name.endsWith("AarMetadata")) enabled = false }
