import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (not versioned) with storePassword,
// keyPassword, keyAlias and storeFile. CI generates it from secrets. Without it,
// local release builds are signed with the debug key (testing only).
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.klipo.klipo_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Do not change: a different applicationId cannot update existing installs.
        applicationId = "com.klipo.klipo_mobile"
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "Klipo"
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        // Development builds install beside the signed release (own id and name),
        // so testing never forces uninstalling it and losing its projects.
        debug {
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Klipo Dev"
        }
        release {
            // Without a keystore, local release builds use the debug key; CI
            // refuses that (see taskGraph.whenReady below).
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("android/key.properties not found: local release is signed with the debug key")
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            // Local R8 checks only (-PreleaseIdSuffix=.r8): installs beside the
            // store release instead of replacing it.
            providers.gradleProperty("releaseIdSuffix").orNull?.let {
                applicationIdSuffix = it
                manifestPlaceholders["appLabel"] = "Klipo R8"
            }
        }
    }
}

// In CI a release is never packaged with the (public) debug key. Checks the task
// graph, not the requested names: `assemble` or `build` also package the release.
// R8 check builds (-PreleaseIdSuffix) are allowed: their own id can never replace
// the store release.
gradle.taskGraph.whenReady {
    val packagesRelease = allTasks.any {
        (it.name.startsWith("package") || it.name.startsWith("bundle")) && it.name.endsWith("Release")
    }
    val r8Check = providers.gradleProperty("releaseIdSuffix").isPresent
    if (System.getenv("CI") == "true" && !keystorePropertiesFile.exists() && packagesRelease && !r8Check) {
        throw GradleException("android/key.properties not found: CI release builds must not use the debug key")
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

// Every Media3 module must use this same version.
val media3Version = "1.11.2"

dependencies {
    implementation("androidx.media3:media3-common:$media3Version")
    implementation("androidx.media3:media3-exoplayer:$media3Version")
    implementation("androidx.media3:media3-transformer:$media3Version")
    implementation("androidx.media3:media3-effect:$media3Version")
    implementation("androidx.media3:media3-inspector-frame:$media3Version")
    implementation("androidx.core:core-ktx:1.18.0")
    implementation("androidx.activity:activity-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    // Draws the Lottie stickers frame by frame in the export.
    implementation("com.airbnb.android:lottie:6.7.1")

    testImplementation("junit:junit:4.13.2")
}
