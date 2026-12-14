import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "de.bautagebuch.bautagebuch"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "de.bautagebuch.bautagebuch"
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

    // Fester Signaturschlüssel aus GitHub-Secrets, damit Updates über die alte Version
    // installiert werden können. Ohne Secrets (lokaler Build) wird der Debug-Schlüssel genutzt.
    val keystoreBase64 = System.getenv("ANDROID_KEYSTORE_BASE64")
    val keystorePasswort = System.getenv("ANDROID_KEYSTORE_PASSWORD")
    val festerSchluessel = !keystoreBase64.isNullOrBlank() && !keystorePasswort.isNullOrBlank()

    signingConfigs {
        if (festerSchluessel) {
            create("release") {
                val datei = layout.buildDirectory.file("bautagebuch.jks").get().asFile
                datei.parentFile.mkdirs()
                datei.writeBytes(Base64.getDecoder().decode(keystoreBase64!!.trim()))
                storeFile = datei
                storePassword = keystorePasswort
                keyAlias = "bautagebuch"
                keyPassword = keystorePasswort
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (festerSchluessel) "release" else "debug")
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
