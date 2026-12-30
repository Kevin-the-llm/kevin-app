plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.kevin_the_llm.kevin"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications uses newer Java date code.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.kevin_the_llm.kevin"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        // Compresses the native libraries. GitHub refuses files over 100 MB, and
        // the F-Droid repo keeps the APK of every Kevin app there.
        jniLibs.useLegacyPackaging = true
    }

    buildTypes {
        release {
            // No signing here, on purpose: the release workflow signs the APK
            // afterwards (scripts/sign-apk.sh), so no key is in the build.
            signingConfig = null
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

// The lock file lists every library that ships in the release APK, with its
// exact version, so a library cannot change without a reviewed edit.
// Build tools are left out: they never reach a phone.
configurations.matching { it.name == "releaseRuntimeClasspath" }.configureEach {
    resolutionStrategy.activateDependencyLocking()
}

// scripts/validate.sh runs this on every PR. The "dependencies" report prints
// FAILED for a library that does not match the lock, but still passes.
tasks.register("checkLockedLibraries") {
    val shipped = configurations.named("releaseRuntimeClasspath")
    doLast { shipped.get().resolvedConfiguration.rethrowFailure() }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Runs the language model of offline Kevin (OfflineKevin.kt).
    implementation("com.google.ai.edge.litertlm:litertlm-android:0.21.0")
    // Runs the "Hey Kevin" model on the phone (WakeWordModel.kt). The build of
    // LiteRT that LiteRT-LM needs: the plain one would bring its files twice.
    implementation("com.google.ai.edge.litert:litert-ynnpack:2.5.0")
    testImplementation("junit:junit:4.13.2")
    constraints {
        // A plugin brings Guava 33.5.0, which has a High advisory
        // (GHSA-xxph-c9ww-hj94). This asks for the fixed version.
        implementation("com.google.guava:guava:33.7.2-android") {
            because("GHSA-xxph-c9ww-hj94 is fixed in 33.7.2")
        }
    }
}
