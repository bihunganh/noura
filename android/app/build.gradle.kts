import java.util.Base64
import java.security.MessageDigest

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
val assistantDevelopment = providers.gradleProperty("assistantDevelopment").orNull == "true"
val reviewDevelopment = providers.gradleProperty("reviewDevelopment").orNull == "true"
val flutterTarget = providers.gradleProperty("target").orNull.orEmpty()
val progressEntry = flutterTarget.isNotEmpty() &&
    (flutterTarget.replace('\\', '/') == "lib/main_progress_native_diag.dart" ||
     file(flutterTarget).canonicalFile == rootProject.file("../lib/main_progress_native_diag.dart").canonicalFile)
val progressCandidateEntry = flutterTarget.isNotEmpty() &&
    (flutterTarget.replace('\\', '/') == "lib/main_progress_candidate.dart" ||
     file(flutterTarget).canonicalFile == rootProject.file("../lib/main_progress_candidate.dart").canonicalFile)
if (listOf(workoutDevelopment, progressDevelopment, progressCandidate, foodDevelopment, reviewDevelopment, assistantDevelopment).count { it } > 1) {
    throw GradleException("Development package flags must be mutually exclusive")
}
val foodPilotEntry = flutterTarget.replace('\\', '/').endsWith("main_m5_dev.dart")
val moduleWriterOptIn = candidateDefines.any {
    it == "NOURA_M5_WEIGHT_ACT=true" || it == "NOURA_M5_WORKOUT_ACT=true"
}
val topicOptIn = candidateDefines.contains("NOURA_M5_EDGE_TOPIC=true")
if (topicOptIn) {
    require(foodPilotEntry && assistantDevelopment && candidateDefines.contains("NOURA_REVIEW_FULL_READ_V1=true"))
    require(candidateDefineValues.count { it.startsWith("NOURA_M5_EDGE_TOPIC=") } == 1)
}
if (moduleWriterOptIn || topicOptIn) {
    require(foodPilotEntry && assistantDevelopment)
    if (moduleWriterOptIn) require(candidateDefines.containsAll(setOf("NOURA_M5_MODULE_TEXT=true", "NOURA_REVIEW_FULL_READ_V1=true")))
    require(candidateDefineValues.count { it.startsWith("NOURA_M5_FOOD_OWNER_SHA256=") } == 1)
    require(candidateDefines.any { it.matches(Regex("NOURA_M5_FOOD_OWNER_SHA256=[a-f0-9]{64}")) })
}
if (foodPilotEntry) {
    require(assistantDevelopment && !candidateDefines.contains("NOURA_M5_VOICE_DEV=true"))
    require(!candidateDefines.contains("NOURA_M5_STT_CHECK=true"))
}
if (candidateDefines.contains("NOURA_M5_FOOD_PILOT=true")) require(foodPilotEntry)
val recordFlags = candidateDefineValues.filter { it.startsWith("NOURA_M5_RECORDS=") }
val recordsDev = recordFlags.isNotEmpty()
if (recordsDev) {
    require(recordFlags == listOf("NOURA_M5_RECORDS=true"))
    require(foodPilotEntry && assistantDevelopment && moduleWriterOptIn && candidateFlagNames.isEmpty())
    require(candidateDefines.containsAll(setOf("NOURA_M5_WORKOUT_ACT=true","NOURA_M5_WEIGHT_ACT=true","NOURA_M5_FOOD_RECOVERY=true","NOURA_M5_WAIT_FOR_ISSUE=true")))
}
val m6PhotoFlags = candidateDefineValues.filter { it.startsWith("NOURA_M6_PRIVATE_PHOTOS=") }
val m6Photos = m6PhotoFlags.isNotEmpty()
if (m6Photos) {
    require(m6PhotoFlags == listOf("NOURA_M6_PRIVATE_PHOTOS=true"))
    require(recordsDev && assistantDevelopment && foodPilotEntry && flutterTarget.replace('\\', '/') == "lib/main_m5_dev.dart")
    require(candidateDefineValues.filter { it.startsWith("NOURA_M6_MANUAL_LOG=") } == listOf("NOURA_M6_MANUAL_LOG=true"))
}
val voiceCheck = flutterTarget == "lib/main_m5_voice_check.dart"
// Shared local recognizer for the offline device check and integrated DEV.
// It cannot be selected implicitly by the presence of an AAR or model.
val foodVosk = providers.gradleProperty("foodVosk").orNull == "true"
val groqVoiceFlags = candidateDefineValues.filter { it.startsWith("NOURA_M6_GROQ_VOICE=") }
val onlineVoice = groqVoiceFlags.isNotEmpty()
if (recordsDev) require(onlineVoice && !foodVosk)
if (onlineVoice) {
    require(groqVoiceFlags == listOf("NOURA_M6_GROQ_VOICE=true"))
    require(recordsDev && assistantDevelopment && foodPilotEntry && !foodVosk)
}
require(candidateDefineValues.none { it.startsWith("GROQ_API_KEY=") }) {
    "Voice credentials belong only on the server."
}
val voiceFlags = candidateDefineValues.filter { it.startsWith("NOURA_M5_VOSK_FOOD=") }
require(voiceFlags.isEmpty() || voiceFlags == listOf("NOURA_M5_VOSK_FOOD=true"))
require((foodVosk && !voiceCheck) == voiceFlags.isNotEmpty())
if (foodVosk) {
    require(assistantDevelopment && (voiceCheck || flutterTarget == "lib/main_m5_dev.dart"))
    if (!voiceCheck) require(candidateDefines.containsAll(setOf(
        "NOURA_M5_FOOD_PILOT=true", "NOURA_M5_FOOD_RECOVERY=true", "NOURA_REVIEW_FULL_READ_V1=true"
    )))
}
val m5WaitFlags = candidateDefineValues.filter { it.startsWith("NOURA_M5_WAIT_FOR_ISSUE=") }
val m5Wait = m5WaitFlags.isNotEmpty()
if (m5Wait) {
    require(m5WaitFlags == listOf("NOURA_M5_WAIT_FOR_ISSUE=true") && foodPilotEntry && (foodVosk || onlineVoice))
}
// An explicit profile build shares the isolated M6 DEV identity and its
// callback. No other entry point or task inherits this opt-in.
val profileFlags = candidateDefineValues.filter { it.startsWith("NOURA_M6_PROFILE_DEV=") }
val m6Profile = profileFlags.isNotEmpty()
if (m6Profile) {
    require(profileFlags == listOf("NOURA_M6_PROFILE_DEV=true"))
    require(providers.gradleProperty("disable-abi-filtering").orNull == "true")
    require(providers.gradleProperty("target-platform").orNull == "android-arm64")
    require(m6Photos && recordsDev && onlineVoice && assistantDevelopment && m5Wait)
    require(candidateFlagNames.isEmpty() && !progressCandidateNative)
    require(candidateDefineValues.filter { it.startsWith("SUPABASE_URL=") } ==
        listOf("SUPABASE_URL=https://wuhxwgbhioooibquvbrt.supabase.co"))
    require(gradle.startParameter.taskNames == listOf(":app:assembleProfile"))
}
val m6SourceSet = if (m6Profile) "profile" else "debug"
val voskCache = rootProject.file("../build/m5-vosk-checked-7102")
val voskOutput = layout.buildDirectory.dir("generated/nouraFoodSpeech")
if (foodVosk) {
    val pinned = mapOf(
        "vosk-android-0.3.75.aar" to "ab2f8b91ac8051561aa325546b35fed9a68b36b8121bac5c6fb927525c4adfad",
        "jna-5.18.1.aar" to "7f053e3ec99e14dd71259c82c1c8a02738d64a13c31226b2acc170f3060951e0",
        "vosk-model-small-vn-0.4.zip" to "efe5c8494212110471a79befc48c79da679e5b1fc52a4ffb500222ff86d622e5"
    )
    for ((name, digest) in pinned) {
        val actual = MessageDigest.getInstance("SHA-256").digest(voskCache.resolve(name).readBytes())
        require(actual.joinToString("") { "%02x".format(it) } == digest) { "Unexpected Vosk input" }
    }
    val prepare = tasks.register<Sync>("prepareNouraFoodSpeech") {
        into(voskOutput)
        from(rootProject.file("../tool/m5_vosk/food")) {
            include("NouraSpeechBridge.kt", "FoodPhrases.kt")
            into("kotlin")
        }
        from(zipTree(voskCache.resolve("vosk-model-small-vn-0.4.zip"))) {
            include("vosk-model-small-vn-0.4/**")
            eachFile { path = "assets/vn04/" + path.substringAfter("/") }
            includeEmptyDirs = false
        }
    }
    tasks.named("preBuild").configure { dependsOn(prepare) }
    dependencies {
        add(m6SourceSet + "Implementation", files(pinned.keys.filter { it.endsWith(".aar") }.map { voskCache.resolve(it) }))
    }
}
if (flutterTarget.endsWith("main_m5_voice_check.dart")) require(voiceCheck && assistantDevelopment)
if (assistantDevelopment) {
    require((flutterTarget == "lib/main.dart" || voiceCheck || foodPilotEntry) && candidateFlagNames.isEmpty())
    if (voiceCheck) require(candidateDefines == setOf("NOURA_M5_STT_CHECK=true"))
    require(m6Profile || (gradle.startParameter.taskNames.isNotEmpty() && gradle.startParameter.taskNames.all { it.substringAfterLast(':') == "assembleDebug" }))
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
        minSdk = if (voiceCheck && foodVosk) 33 else if (progressCandidate) 28 else flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        buildConfigField("boolean", "ASSISTANT_DEV", (assistantDevelopment && (!foodPilotEntry || foodVosk || onlineVoice)).toString())
        buildConfigField("boolean", "M5_RECORDS_DEV", recordsDev.toString())
        buildConfigField("boolean", "M6_PRIVATE_PHOTOS", m6Photos.toString())
        buildConfigField("boolean", "M6_PROFILE_DEV", m6Profile.toString())
        if (m6Profile) ndk.abiFilters.add("arm64-v8a")
        versionCode = if (recordsDev) 8074 else if (m5Wait) 7015 else if (foodVosk) (if (voiceCheck) 7104 else 7010) else if (voiceCheck) 7101 else if (foodPilotEntry) 7009 else if (assistantDevelopment) 7006 else if (reviewDevelopment) 6003 else if (progressCandidate) 5002 else if (progressDevelopment) 5001 else if (workoutDevelopment) 4007 else flutter.versionCode
        manifestPlaceholders["nouraIcon"] = if (recordsDev) "@mipmap/ic_noura" else "@mipmap/ic_launcher"
        manifestPlaceholders["nouraLabel"] = if (voiceCheck && foodVosk) "NOURA R0 7104" else if (voiceCheck) "NOURA Mic Check" else if (recordsDev) "NOURA" else if (assistantDevelopment) "NOURA M5 DEV" else if (reviewDevelopment) "NOURA M34 DEV" else "noura"
        versionName = if(recordsDev) "1.0.0-m6.74" else flutter.versionName
    }

    buildTypes {
        debug {
            if (assistantDevelopment) applicationIdSuffix = if (voiceCheck && foodVosk) ".m5voskfinal" else if (voiceCheck) ".m5speechcheck" else if (recordsDev) ".assistantm6dev" else ".assistantm5dev"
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
        if (m6Profile) {
            getByName("profile") {
                applicationIdSuffix = ".assistantm6dev"
                signingConfig = signingConfigs.getByName("debug")
                isDebuggable = false
            }
        }
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
    if (onlineVoice) {
        sourceSets.getByName(m6SourceSet) {
            if (m6Profile) res.srcDir("src/debug/res")
            manifest.srcFile("src/recordsDev/AndroidManifest.xml")
            java.srcDir("src/onlineSpeech/kotlin")
        }
    } else if (foodVosk) {
        sourceSets.getByName(m6SourceSet) {
            if (m6Profile) res.srcDir("src/debug/res")
            manifest.srcFile(if (voiceCheck) "src/speechCheck/AndroidManifest.xml" else if (recordsDev) "src/recordsDev/AndroidManifest.xml" else "src/foodVosk/AndroidManifest.xml")
            java.srcDir(voskOutput.get().dir("kotlin"))
            assets.srcDir(voskOutput.get().dir("assets"))
        }
    } else {
        sourceSets.getByName("main").java.srcDir("src/systemSpeech/kotlin")
    }
    if (assistantDevelopment && !foodPilotEntry && !foodVosk) {
        sourceSets.getByName("debug") {
            manifest.srcFile(if (voiceCheck) "src/speechCheck/AndroidManifest.xml" else "src/assistantDev/AndroidManifest.xml")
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
