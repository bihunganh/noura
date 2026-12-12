import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Integration test tools may replace the requested entry point with a generated
// listener.dart. Isolation must therefore be explicit, not inferred only from
// the original filename. Native test APKs are built/inspected before adb install.
val workoutDevelopment = providers.gradleProperty("workoutDevelopment").orNull == "true"
val progressDevelopment = providers.gradleProperty("progressDevelopment").orNull == "true"
val progressCandidate = providers.gradleProperty("progressCandidate").orNull == "true"
val progressCandidateNative = providers.gradleProperty("progressCandidateNative").orNull == "true"
val candidateDefineValues = providers.gradleProperty("dart-defines").orNull.orEmpty().split(",").filter { it.isNotEmpty() }.map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
val candidateFlagNames = candidateDefineValues.filter { it.startsWith("NOURA_PROGRESS_CANDIDATE_") }.map { it.substringBefore("=") }
if (candidateFlagNames.size != candidateFlagNames.toSet().size) {
    throw GradleException("Duplicate Progress candidate opt-ins are not permitted")
}
val candidateDefines = candidateDefineValues.toSet()
val nativeDefinesOpen = listOf("START_AUTH", "READ", "WRITE", "NATIVE").all { candidateDefines.contains("NOURA_PROGRESS_CANDIDATE_${it}=true") }
if (progressCandidateNative && (!progressCandidate || !nativeDefinesOpen)) {
    throw GradleException("Native Progress requires isolated candidate and four reviewed Dart opt-ins")
}
if (candidateDefines.contains("NOURA_PROGRESS_CANDIDATE_NATIVE=true") && !progressCandidateNative) {
    throw GradleException("Native Progress requires independent native opt-in")
}
val foodDevelopment = providers.gradleProperty("foodDevelopment").orNull == "true"
val reviewDevelopment = providers.gradleProperty("reviewDevelopment").orNull == "true"
val flutterTarget = providers.gradleProperty("target").orNull.orEmpty()
val progressEntry = flutterTarget.isNotEmpty() &&
    (flutterTarget.replace('\\', '/') == "lib/main_progress_native_diag.dart" ||
     file(flutterTarget).canonicalFile == rootProject.file("../lib/main_progress_native_diag.dart").canonicalFile)
val progressCandidateEntry = flutterTarget.isNotEmpty() &&
    (flutterTarget.replace('\\', '/') == "lib/main_progress_candidate.dart" ||
     file(flutterTarget).canonicalFile == rootProject.file("../lib/main_progress_candidate.dart").canonicalFile)
if (listOf(workoutDevelopment, progressDevelopment, progressCandidate, foodDevelopment, reviewDevelopment).count { it } > 1) {
    throw GradleException("Development package flags must be mutually exclusive")
}
if (reviewDevelopment) {
    require(flutterTarget.replace('\\', '/') == "lib/main.dart" ||
        file(flutterTarget).canonicalFile == rootProject.file("../lib/main.dart").canonicalFile) {
        "Integrated Review requires the main app entry point"
    }
    require(gradle.startParameter.taskNames.all { it.substringAfterLast(':') == "assembleDebug" })
    require(candidateFlagNames.isEmpty()) { "Review cannot use Progress candidate settings" }
}
if (flutterTarget.endsWith("main_progress_native_diag.dart") && !progressDevelopment) {
    throw GradleException("Progress diagnostic requires explicit progressDevelopment")
}
if (progressCandidateEntry && !progressCandidate) {
    throw GradleException("Progress candidate requires explicit isolated progressCandidate")
}
if (progressCandidate &&
    (!progressCandidateEntry ||
     gradle.startParameter.taskNames.any { !it.contains("Debug", ignoreCase = true) })) {
    throw GradleException("Progress candidate only permits its explicit debug entry point")
}
if (progressDevelopment &&
    (!progressEntry ||
     gradle.startParameter.taskNames.any { !it.contains("Debug", ignoreCase = true) })) {
    throw GradleException("Progress offline diagnostic only permits its explicit debug entry point")
}
if (flutterTarget.endsWith("listener.dart") && !workoutDevelopment && !progressDevelopment &&
    providers.gradleProperty("foodDevelopment").orNull != "true") {
    throw GradleException("Native integration listener requires an explicitly isolated development package")
}

android {
    buildFeatures { buildConfig = true }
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
        buildConfigField("boolean", "PROGRESS_PHOTO_NATIVE_ENABLED", progressCandidateNative.toString())
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = if (progressCandidate) 28 else flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = if (reviewDevelopment) 6003 else if (progressCandidate) 5002 else if (progressDevelopment) 5001 else if (workoutDevelopment) 4007 else flutter.versionCode
        manifestPlaceholders["nouraLabel"] = if (reviewDevelopment) "NOURA M34 DEV" else "noura"
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            if (reviewDevelopment) {
                applicationIdSuffix = ".reviewm34dev"
            }
            if (progressDevelopment) {
                applicationIdSuffix = ".progressm3diag"
            }
            if (progressCandidate) {
                applicationIdSuffix = ".progressm3candidate"
            }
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
    if (progressDevelopment) {
        sourceSets.getByName("debug") {
            manifest.srcFile("src/progressDiag/AndroidManifest.xml")
            java.srcDir("src/progressDiag/kotlin")
        }
    }
    if (progressCandidate) {
        sourceSets.getByName("debug") {
            manifest.srcFile("src/progressCandidate/AndroidManifest.xml")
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
