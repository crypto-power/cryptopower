import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

dependencies {
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    implementation("androidx.biometric:biometric:1.1.0")
    implementation(files("generated/cryptopower.aar"))
}

val localProperties = Properties().apply {
    val file = rootProject.file("local.properties")
    if (file.isFile) file.inputStream().use { load(it) }
}

fun sdkVersion(name: String, fallback: Int): Int {
    val value = localProperties.getProperty("flutter.$name")?.trim()
    if (value.isNullOrEmpty()) return fallback
    return value.toIntOrNull()?.takeIf { it > 0 }
        ?: error("flutter.$name in local.properties must be a positive integer")
}

android {
    namespace = "com.dreacotdigital.cryptopower_flutter"
    compileSdk = sdkVersion("compileSdkVersion", flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        applicationId = "com.dreacotdigital.cryptopower.mainnet"
        // The native Go bridge is built for Android API 23 or newer.
        minSdk = maxOf(23, sdkVersion("minSdkVersion", flutter.minSdkVersion))
        targetSdk = sdkVersion("targetSdkVersion", flutter.targetSdkVersion)
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val signingInputs = listOf("CP_KEYSTORE", "CP_STORE_PASSWORD", "CP_KEY_ALIAS", "CP_KEY_PASSWORD")
    val configured = signingInputs.all { !System.getenv(it).isNullOrBlank() }
    if (configured) {
        signingConfigs.create("production") {
            storeFile = file(System.getenv("CP_KEYSTORE"))
            storePassword = System.getenv("CP_STORE_PASSWORD")
            keyAlias = System.getenv("CP_KEY_ALIAS")
            keyPassword = System.getenv("CP_KEY_PASSWORD")
        }
    }
    val validateProduction = tasks.register("validateProductionSigning") {
        doLast {
            check(configured) {
                "Release builds require " + signingInputs.joinToString()
            }
        }
    }
    tasks.configureEach {
        if (name == "preReleaseBuild") dependsOn(validateProduction)
    }
    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            if (configured) signingConfig = signingConfigs.getByName("production")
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
