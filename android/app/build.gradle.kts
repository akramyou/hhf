import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "sa.namaa.namaa"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "sa.namaa.namaa"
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

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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


// An APK can install successfully even when its Flutter AOT payload is missing.
tasks.matching { it.name == "copyFlutterApksRelease" }.configureEach {
    doLast {
        val apks = layout.buildDirectory.dir("outputs/flutter-apk").get().asFile
            .listFiles { file -> file.extension == "apk" }.orEmpty()
        check(apks.isNotEmpty()) { "No release APK was produced." }
        for (apk in apks) {
            ZipFile(apk).use { zip ->
                val flutterLibraries = zip.entries().asSequence()
                    .map { it.name }
                    .filter { it.startsWith("lib/") && it.endsWith("/libflutter.so") }
                    .toList()
                check(flutterLibraries.isNotEmpty()) { "${apk.name} has no Flutter engine." }
                for (library in flutterLibraries) {
                    val payload = library.removeSuffix("libflutter.so") + "libapp.so"
                    check((zip.getEntry(payload)?.size ?: 0L) > 0L) {
                        "${apk.name} is missing $payload."
                    }
                }
            }
        }
    }
}
