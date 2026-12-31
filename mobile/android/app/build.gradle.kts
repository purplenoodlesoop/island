import java.util.Properties

plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

// Whose app it is (nix/app.nix); without the file, the public one.
val identity =
    Properties().apply {
        rootProject.file("identity.properties").takeIf { it.exists() }?.inputStream()?.use { load(it) }
    }

android {
    namespace = "org.purplenoodlesoop.island"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        manifestPlaceholders["moltListen"] = identity.getProperty("listen", "")
        applicationId = identity.getProperty("id", "org.purplenoodlesoop.island")
        manifestPlaceholders["appName"] = identity.getProperty("name", "island")
        manifestPlaceholders["updateKey"] = identity.getProperty("updateKey", "")
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            pickFirsts += "lib/*/libwg-go.so"
        }
    }

    buildTypes {
        release {
            // What is published is signed by itself.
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
