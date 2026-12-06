plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Integration test tools may replace the requested entry point with a generated
// listener.dart. Isolation must therefore be explicit, not inferred only from
// the original filename. Native test APKs are built/inspected before adb install.
val workoutDevelopment = providers.gradleProperty("workoutDevelopment").orNull == "true"
val flutterTarget = providers.gradleProperty("target").orNull.orEmpty()
if (flutterTarget.endsWith("listener.dart") && !workoutDevelopment &&
    providers.gradleProperty("foodDevelopment").orNull != "true") {
    throw GradleException("Native integration listener requires an explicitly isolated development package")
}

android {
    namespace = "com.example.noura"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.noura"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = if (workoutDevelopment) 4007 else flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            // Opt-in isolation for the offline fixture app; never replace an
            // existing normal NOURA install or its auth/private data.
            if (providers.gradleProperty("foodDevelopment").orNull == "true" ||
                providers.gradleProperty("target").orNull?.endsWith("main_food_dev.dart") == true) {
                applicationIdSuffix = ".fooddev"
            }
            if (workoutDevelopment ||
                providers.gradleProperty("target").orNull?.endsWith("main_workout_dev.dart") == true ||
                providers.gradleProperty("target").orNull?.endsWith("workout_dev_native_test.dart") == true) {
                applicationIdSuffix = ".workoutdev"
            }
        }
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
