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

android {
    namespace = "com.dreacotdigital.cryptopower_flutter"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        applicationId = "com.dreacotdigital.cryptopower.mainnet"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = maxOf(23, flutter.minSdkVersion)
        targetSdk = flutter.targetSdkVersion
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

flutter {
    source = "../.."
}
