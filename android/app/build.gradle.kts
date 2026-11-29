import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing with the Play upload key (see README, "Release").
// Values come from environment variables first, then from the git-ignored
// android/key.properties. Without a keystore, release builds are signed with
// the debug key, so contributors' builds keep working (Play rejects those).
val keyProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

fun signingValue(env: String, property: String): String? =
    System.getenv(env)?.takeIf { it.isNotBlank() }
        ?: keyProperties.getProperty(property)?.takeIf { it.isNotBlank() }

val uploadStoreFile = signingValue("BUSPILOT_UPLOAD_STORE_FILE", "storeFile")
val uploadStorePassword = signingValue("BUSPILOT_UPLOAD_STORE_PASSWORD", "storePassword")
val uploadKeyAlias = signingValue("BUSPILOT_UPLOAD_KEY_ALIAS", "keyAlias") ?: "upload"
// PKCS12 keystores (keytool's default) have one password for store and key.
val uploadKeyPassword = signingValue("BUSPILOT_UPLOAD_KEY_PASSWORD", "keyPassword") ?: uploadStorePassword
val hasUploadKey = uploadStoreFile != null && uploadStorePassword != null

if (hasUploadKey && !file(uploadStoreFile!!).exists()) {
    throw GradleException("Upload keystore not found: $uploadStoreFile")
}

android {
    namespace = "org.buspilot.rider"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "org.buspilot.rider"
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
                storeFile = file(uploadStoreFile!!)
                storePassword = uploadStorePassword
                keyAlias = uploadKeyAlias
                keyPassword = uploadKeyPassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasUploadKey) {
                signingConfigs.getByName("upload")
            } else {
                logger.warn("No upload key configured (android/key.properties or BUSPILOT_UPLOAD_*): release build is signed with the debug key and cannot be uploaded to Play.")
                signingConfigs.getByName("debug")
            }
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
