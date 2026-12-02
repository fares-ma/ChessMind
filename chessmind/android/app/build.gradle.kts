plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.chessmind.chessmind"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.chessmind.chessmind"
        minSdk = 24
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            val targetPlatforms = (project.findProperty("target-platform")?.toString() ?: "")
                .split(",")
                .map { it.trim() }
            val includeArmv7 = targetPlatforms.contains("android-arm") ||
                project.findProperty("includeArmv7")?.toString()?.toBoolean() == true
            val excludedLibs = mutableListOf(
                "**/libmultistockfish_chess.so",
                "**/libmultistockfish_variant.so",
                "lib/x86_64/**",
                "lib/x86/**"
            )
            if (!includeArmv7) {
                excludedLibs += "lib/armeabi-v7a/**"
            }
            excludes += excludedLibs
        }
    }

    val releaseKeystoreFile = file("chessmind-release.jks")
    val releaseStorePass = System.getenv("CHESSMIND_STORE_PASS")
    val releaseKeyAlias = System.getenv("CHESSMIND_KEY_ALIAS") ?: "chessmind"
    val releaseKeyPass = System.getenv("CHESSMIND_KEY_PASS")
    val hasReleaseSigning =
        releaseKeystoreFile.exists() &&
            !releaseStorePass.isNullOrBlank() &&
            !releaseKeyPass.isNullOrBlank()

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = releaseKeystoreFile
                storePassword = releaseStorePass
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPass
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
        }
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
