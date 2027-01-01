import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.roman10.pursefolk"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.roman10.pursefolk"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appName"] = "Pursefolk"
    }

    val uploadFile = rootProject.file("key.properties")
    if (uploadFile.exists()) {
        val credentials = Properties()
        uploadFile.inputStream().use { credentials.load(it) }
        signingConfigs.create("upload") {
            storeFile = file(credentials.getProperty("storeFile"))
            storePassword = credentials.getProperty("storePassword")
            keyAlias = credentials.getProperty("keyAlias")
            keyPassword = credentials.getProperty("keyPassword")
        }
    }

    buildTypes {
        debug {
            // So that trying something out never touches the person's own ledger.
            applicationIdSuffix = ".dev"
            // What it is comes first, because a phone cuts off long names.
            manifestPlaceholders["appName"] = "Debug Pursefolk"
        }
        getByName("profile") {
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appName"] = "QA Pursefolk"
        }
        release {
            signingConfig = signingConfigs.findByName("upload")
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
