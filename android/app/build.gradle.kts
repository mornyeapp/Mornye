import com.android.build.api.artifact.SingleArtifact
import java.util.Base64
import java.util.Properties
import java.io.FileInputStream
import javax.inject.Inject

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.devtools.ksp")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Direct Flutter builds also need the revision displayed in About, plus the
// mobile compile-time flag so Dart AOT tree-shakes desktop-only code.
val rawDartDefines = providers.exec {
    workingDir(rootProject.projectDir.parentFile)
    commandLine(
        "bash",
        "scripts/flutter_git_commit.sh",
        project.findProperty("dart-defines")?.toString().orEmpty(),
    )
}.standardOutput.asText.get().trim()
val mobileDefine = Base64.getEncoder().encodeToString("MORNYE_MOBILE=true".toByteArray())
val existingDefines = rawDartDefines.split(",").filter { it.isNotBlank() }
val hasMobileDefine = existingDefines.any { entry ->
    runCatching { String(Base64.getDecoder().decode(entry)) }.getOrNull()
        ?.startsWith("MORNYE_MOBILE=") == true
}
val buildDartDefines = (if (hasMobileDefine) existingDefines else existingDefines + mobileDefine)
    .joinToString(",")
project.extensions.extraProperties["dart-defines"] = buildDartDefines

// Flutter reads this when configuring variant tasks, after this build script.
// Keep release AOT debug data outside libapp.so; explicit paths and size analysis take precedence.
if (!project.hasProperty("split-debug-info") && !project.hasProperty("code-size-directory")) {
    project.extensions.extraProperties["split-debug-info"] =
        rootProject.file("../build/symbols/android").absolutePath
}

val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val rustBackendDir = rootProject.file("../rust_backend")
val dolbyDecoderDir = layout.buildDirectory.dir("generated/dolbyDecoder")
val rustAndroidAbis = providers.environmentVariable("MORNYE_RUST_ANDROID_ABIS")
    .orElse("arm64-v8a,armeabi-v7a")
    .get()
    .split(",")
val supportedRustAndroidAbis = setOf("arm64-v8a", "armeabi-v7a")
val discordSdk = file("../../third_party/mornye_discord/sdk/discord_partner_sdk.aar")
val discordSdkEnabled = providers.environmentVariable("MORNYE_DISCORD_SDK").orElse("1").get() != "0" &&
    discordSdk.isFile
require(rustAndroidAbis.size == rustAndroidAbis.toSet().size) {
    "MORNYE_RUST_ANDROID_ABIS must not contain duplicate ABIs"
}
require(rustAndroidAbis.all { it in supportedRustAndroidAbis }) {
    "MORNYE_RUST_ANDROID_ABIS must contain only arm64-v8a and/or armeabi-v7a"
}

android {
    namespace = "com.zarz.mornye"
    compileSdk = 37
    ndkVersion = "30.0.16248370"

    androidResources {
        // Keep only Android resources for Mornye's active UI locales.
        localeFilters += listOf(
            "en",
            "ko",
            "fr",
            "es",
            "es-rES",
            "de",
            "uk",
            "ru",
            "tr",
            "id",
            "in",
            "pt",
            "pt-rPT",
            "ja",
            "vi",
            "zh",
            "zh-rCN",
        )
    }

    buildFeatures {
        buildConfig = true
    }
    packaging {
        if (discordSdkEnabled) jniLibs.pickFirsts += "**/libdiscord_partner_sdk.so"
        resources {
            excludes += setOf(
                "DebugProbesKt.bin",
                "kotlin-tooling-metadata.json",
                "kotlin/**/*.kotlin_builtins",
                "META-INF/*.version",
                "META-INF/version-control-info.textproto",
                "META-INF/com/android/build/gradle/app-metadata.properties",
            )
        }
    }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "4.4.5"
        }
    }

    sourceSets.getByName("main") {
        java.srcDir(dolbyDecoderDir.get().dir("java").asFile)
        jniLibs.srcDir(dolbyDecoderDir.get().dir("jni").asFile)
        java.srcDir("src/rust/kotlin")
        java.srcDir(if (discordSdkEnabled) "src/discord/kotlin" else "src/noDiscord/kotlin")
        java.srcDir(rustBackendDir.resolve("target/bindings/kotlin"))
        jniLibs.srcDir(rustBackendDir.resolve("target/android/jniLibs"))
    }
    if (discordSdkEnabled) {
        sourceSets.getByName("androidTest").java.srcDir("src/discordAndroidTest/kotlin")
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_25
        targetCompatibility = JavaVersion.VERSION_25
    }

    kotlin {
        compilerOptions {
            jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_25)
        }
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
                // V4 lives in a separate .apk.idsig file used for
                // `adb install --incremental`; the APK itself is unchanged.
                enableV4Signing = true
            }
        }
    }

    defaultConfig {
        applicationId = "com.zarz.mornye"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        minSdk = flutter.minSdkVersion
        targetSdk = 37
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        externalNativeBuild {
            cmake {
                arguments += listOf(
                    "-DANDROID_STL=c++_static",
                    // Oboe's minimum predates the policies removed in CMake 4.
                    "-DCMAKE_POLICY_VERSION_MINIMUM=3.5",
                )
            }
        }

        ndk {
            abiFilters.clear()
            abiFilters += rustAndroidAbis
        }
    }

    buildTypes {
        getByName("debug") {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
            ndk {
                debugSymbolLevel = "FULL"
            }
        }

        getByName("profile") {
            ndk {
                debugSymbolLevel = "FULL"
            }
        }

        release {
            // For local builds: use release signing if key.properties exists
            // For CI builds: APK is signed by GitHub Action after build
            signingConfig = if (keystorePropertiesFile.exists()) {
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
            ndk {
                debugSymbolLevel = "FULL"
            }
        }
    }

    splits {
        abi {
            // ABI splits apply to APK builds only; AAB handles splits natively.
            isEnable = !gradle.startParameter.taskNames.any {
                it.contains("bundle", ignoreCase = true)
            }
            reset()
            include(*rustAndroidAbis.toTypedArray())
            isUniversalApk = true
        }
    }
}

// Flutter adds its package assets after AGP applies ignoreAssetsPattern.
// Filter a private copy for release APKs and bundles, never the SDK or pub cache.
abstract class AndroidFlutterAssets @Inject constructor(
    private val files: FileSystemOperations,
    private val processes: ExecOperations,
) : DefaultTask() {
    @get:InputDirectory @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val source: DirectoryProperty
    @get:OutputDirectory abstract val output: DirectoryProperty
    @get:InputFile @get:PathSensitive(PathSensitivity.NONE)
    abstract val script: RegularFileProperty
    @get:InputFile @get:PathSensitive(PathSensitivity.NONE)
    abstract val dart: RegularFileProperty

    @TaskAction
    fun filter() {
        files.sync {
            from(source)
            into(output)
        }
        processes.exec {
            commandLine(
                dart.get().asFile,
                script.get().asFile,
                "android",
                output.dir("flutter_assets").get().asFile,
            )
        }
    }
}

androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
    val sdk = Properties().apply {
        rootProject.file("local.properties").inputStream().use { load(it) }
    }.getProperty("flutter.sdk")
    val suffix = if (System.getProperty("os.name").startsWith("Windows")) ".exe" else ""
    val filter = tasks.register<AndroidFlutterAssets>(
        "filter${variant.name.replaceFirstChar { it.uppercase() }}FlutterAssets",
    ) {
        dart.set(File(sdk, "bin/cache/dart-sdk/bin/dart$suffix"))
        script.set(rootProject.file("../scripts/filter_native_assets.dart"))
        inputs.file(rootProject.file("../pubspec.lock"))
    }
    variant.artifacts.use(filter)
        .wiredWithDirectories(AndroidFlutterAssets::source, AndroidFlutterAssets::output)
        .toTransform(SingleArtifact.ASSETS)
}

val buildRustBackend = tasks.register<Exec>("buildRustBackend") {
    workingDir(rootProject.projectDir.parentFile)
    commandLine("bash", "scripts/build_rust_backend.sh", "android")
    environment("MORNYE_RUST_ANDROID_ABIS", rustAndroidAbis.joinToString(","))
    environment(
        "ANDROID_NDK_HOME",
        System.getenv("ANDROID_NDK_HOME")
            ?: android.sdkDirectory.resolve("ndk/30.0.16248370").absolutePath,
    )
    inputs.files(fileTree(rustBackendDir) {
        include("**/*.rs", "**/*.toml", "**/*.lock", "**/*.js", "**/*.tsv", "**/*.pem", "crates/**/src/**/*.bin")
        exclude("target/**", "smoke/**")
    })
    inputs.property("MORNYE_RUST_ANDROID_ABIS", rustAndroidAbis.joinToString(","))
    inputs.file(rootProject.file("../scripts/build_rust_backend.sh"))
    outputs.dir(rustBackendDir.resolve("target/bindings/kotlin"))
    outputs.dir(rustBackendDir.resolve("target/android/jniLibs"))
}
val buildDolbyDecoder = tasks.register<Exec>("buildDolbyDecoder") {
    val script = rootProject.file("../scripts/build_android_dolby.sh")
    val media3 = rootProject.extra["media3Version"].toString()
    val ndk = android.sdkDirectory.resolve("ndk/${android.ndkVersion}")
    commandLine(listOf("bash", script.absolutePath, dolbyDecoderDir.get().asFile.absolutePath,
        ndk.absolutePath, media3) + rustAndroidAbis)
    inputs.files(script, rootProject.file("../scripts/media3_ac4.patch"))
    inputs.property("media3", media3)
    inputs.property("abis", rustAndroidAbis)
    inputs.property("ndkVersion", android.ndkVersion.orEmpty())
    outputs.dirs(dolbyDecoderDir.map { it.dir("java") }, dolbyDecoderDir.map { it.dir("jni") })
}
tasks.named("preBuild").configure { dependsOn(buildRustBackend, buildDolbyDecoder) }

flutter {
    source = "../.."
}

dependencies {
    compileOnly("org.checkerframework:checker-qual:4.5.0")
    if (discordSdkEnabled) {
        implementation(files(discordSdk))
    }
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("net.java.dev.jna:jna:5.19.1@aar")

    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.11.0")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.11.1")
    // Functions an assistant such as Gemini can call on Android 16 and later.
    implementation("androidx.appfunctions:appfunctions:1.0.0")
    ksp("androidx.appfunctions:appfunctions-compiler:1.0.0")
    implementation("androidx.documentfile:documentfile:1.1.0")
    implementation("androidx.activity:activity-ktx:1.13.1")
    implementation("com.google.android.gms:play-services-cast-framework:23.0.0")
    // Scans the pairing code of Mornye Link without a camera permission.
    implementation("com.google.android.gms:play-services-code-scanner:16.1.0")
    // The root build pins every Media3 module, video_player_android's too.
    implementation("androidx.media3:media3-exoplayer:${rootProject.extra["media3Version"]}")
    // NativeDownloadFinalizer imports FFmpegKit APIs directly. The Flutter
    // plugin owns the runtime AAR; compileOnly avoids packaging it twice here.
    compileOnly("com.antonkarpenko:ffmpeg-kit-audio:3.0.1")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20261213")
    // Keep Flutter integration_test's older runner aligned with native tests.
    debugImplementation("androidx.test:runner:1.7.0")
    debugImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.media:media:1.8.0")
}
