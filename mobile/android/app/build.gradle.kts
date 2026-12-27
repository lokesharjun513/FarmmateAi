import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services") apply false
}

// Release signing is opt-in: when mobile/android/key.properties exists (it is
// Git-ignored) the owner-provided upload keystore is used. Without it builds
// keep the existing debug signing so local/QA builds still work.
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

// Firebase processing is enabled automatically once the platform-specific
// google-services.json file is added. The repository does not include it.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}

android {
    namespace = "com.example.mobile"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications needs Java 8+ APIs on older Android.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.mobile"
        // Cleartext HTTP stays disabled by default. Local LAN acceptance builds
        // can opt in explicitly with -PallowLanCleartext=true (or the matching
        // ORG_GRADLE_PROJECT_allowLanCleartext environment variable).
        manifestPlaceholders["usesCleartextTraffic"] =
            (project.findProperty("allowLanCleartext") as String? ?: "false")
                .equals("true", ignoreCase = true)
                .toString()
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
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
        debug {
            if (project.findProperty("isolatedDev") == "true") {
                applicationIdSuffix = ".dev"
            }
        }
        release {
            // Uses the owner upload keystore when key.properties is present;
            // debug signing remains the fallback for local/QA builds.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            if (project.findProperty("isolatedDev") == "true") {
                applicationIdSuffix = ".dev"
                signingConfig = signingConfigs.getByName("debug")
            }
            // Package only ARM64 without Flutter's per-ABI versionCode offset.
            if (project.findProperty("target-platform") == "android-arm64" &&
                project.findProperty("disable-abi-filtering") == "true"
            ) {
                ndk.abiFilters.add("arm64-v8a")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}
