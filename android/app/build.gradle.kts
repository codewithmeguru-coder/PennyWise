import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Play upload key: read from android/key.properties (never committed; see
// docs/release-signing.md). Without it, release builds stay debug-signed
// for local testing only and can't be uploaded to Google Play.
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}
val hasUploadKey = keyProperties.getProperty("storeFile") != null

// A key.properties that points at a missing keystore, or leaves a value out,
// stops the build with a clear message instead of failing later. Values are
// never printed.
if (hasUploadKey) {
    for (name in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
        if (keyProperties.getProperty(name).isNullOrBlank()) {
            throw GradleException("android/key.properties has no $name. See docs/release-signing.md.")
        }
    }
    if (!file(keyProperties.getProperty("storeFile")).exists()) {
        throw GradleException(
            "The upload keystore named in android/key.properties (storeFile) doesn't exist. " +
                "See docs/release-signing.md."
        )
    }
} else {
    logger.warn(
        "PennyWise: android/key.properties not found, so release builds are signed " +
            "with the DEBUG key. Google Play will reject them. See docs/release-signing.md."
    )
}

android {
    namespace = "com.codewithmeguru.pennywise"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Needed by flutter_local_notifications ("Make it last" reminders).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.codewithmeguru.pennywise"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasUploadKey) {
            create("upload") {
                storeFile = file(keyProperties.getProperty("storeFile"))
                storePassword = keyProperties.getProperty("storePassword")
                keyAlias = keyProperties.getProperty("keyAlias")
                keyPassword = keyProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // The upload key when android/key.properties exists; otherwise
            // debug keys, so `flutter run --release` still works locally.
            signingConfig = signingConfigs.getByName(
                if (hasUploadKey) "upload" else "debug",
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
