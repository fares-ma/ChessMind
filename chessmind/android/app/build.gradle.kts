import java.util.Properties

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
        targetSdk = 35
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            // Keep extracted .so packaging for Android 15/16 16KB device compatibility
            // while bundled native libs include 4KB ELF segment alignment.
            useLegacyPackaging = true
            val targetPlatforms = (project.findProperty("target-platform")?.toString() ?: "")
                .split(",")
                .map { it.trim() }
                .filter { it.isNotEmpty() }
            val arm64Only = project.findProperty("arm64Only")?.toString()?.toBoolean() == true ||
                (targetPlatforms.isNotEmpty() && !targetPlatforms.contains("android-arm"))
            val excludedLibs = mutableListOf(
                "**/libmultistockfish_variant.so",
                "lib/x86_64/**",
                "lib/x86/**"
            )
            if (arm64Only) {
                excludedLibs += "lib/armeabi-v7a/**"
            }
            excludes += excludedLibs
        }
    }

    flavorDimensions += "edition"
    buildFeatures {
        resValues = true
    }
    productFlavors {
        create("full") {
            dimension = "edition"
            resValue("string", "app_edition", "full")
        }
        create("lite") {
            dimension = "edition"
            resValue("string", "app_edition", "lite")
        }
    }

    val keyPropsFile = rootProject.file("key.properties")
    val keyProps = Properties().apply {
        if (keyPropsFile.exists()) {
            keyPropsFile.inputStream().use { load(it) }
        }
    }
    val releaseKeystoreFile = file(
        keyProps.getProperty("storeFile") ?: "chessmind-v8-release.jks"
    )
    val releaseStorePass =
        System.getenv("CHESSMIND_STORE_PASS") ?: keyProps.getProperty("storePassword")
    val releaseKeyAlias =
        System.getenv("CHESSMIND_KEY_ALIAS") ?: keyProps.getProperty("keyAlias") ?: "chessmind"
    val releaseKeyPass =
        System.getenv("CHESSMIND_KEY_PASS") ?: keyProps.getProperty("keyPassword")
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
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    val allowDebugRelease =
        project.findProperty("allowDebugReleaseSigning")?.toString()?.toBoolean() == true
    val isReleaseTask = gradle.startParameter.taskNames.any {
        it.contains("Release", ignoreCase = true)
    }

    buildTypes {
        release {
            signingConfig = when {
                hasReleaseSigning -> signingConfigs.getByName("release")
                allowDebugRelease -> signingConfigs.getByName("debug")
                isReleaseTask -> throw org.gradle.api.GradleException(
                    "Release builds require chessmind-v8-release.jks signing credentials " +
                        "(configure android/key.properties or CHESSMIND_STORE_PASS/CHESSMIND_KEY_PASS, " +
                        "or pass -PallowDebugReleaseSigning=true explicitly for local testing)."
                )
                else -> signingConfigs.getByName("debug")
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

dependencies {
    implementation("androidx.work:work-runtime-ktx:2.10.0")
}
