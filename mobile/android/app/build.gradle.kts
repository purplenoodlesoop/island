plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKey =
    listOf("ISLAND_KEYSTORE", "ISLAND_KEYSTORE_PASSWORD", "ISLAND_KEY_ALIAS", "ISLAND_KEY_PASSWORD")
        .associateWith { System.getenv(it) }
        .takeIf { named -> named.values.all { !it.isNullOrEmpty() } }

android {
    namespace = "org.purplenoodlesoop.island"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = System.getenv("ISLAND_APP_ID").takeUnless { it.isNullOrEmpty() } ?: "org.purplenoodlesoop.island"
        manifestPlaceholders["appName"] = System.getenv("ISLAND_APP_NAME").takeUnless { it.isNullOrEmpty() } ?: "island"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseKey != null) {
            create("release") {
                storeFile = file(releaseKey.getValue("ISLAND_KEYSTORE"))
                storePassword = releaseKey.getValue("ISLAND_KEYSTORE_PASSWORD")
                keyAlias = releaseKey.getValue("ISLAND_KEY_ALIAS")
                keyPassword = releaseKey.getValue("ISLAND_KEY_PASSWORD")
            }
        }
    }

    packaging {
        jniLibs {
            pickFirsts += "lib/*/libwg-go.so"
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (releaseKey != null) {
                    signingConfigs.getByName("release")
                } else {
                    signingConfigs.getByName("debug")
                }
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
