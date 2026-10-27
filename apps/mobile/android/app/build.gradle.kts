import java.util.Properties
import org.gradle.api.tasks.Copy

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseSigningProperties = Properties()
val releaseSigningPropertiesFile = rootProject.file("key.properties")
if (releaseSigningPropertiesFile.exists()) {
    releaseSigningPropertiesFile.inputStream().use(releaseSigningProperties::load)
}
val releaseTaskRequested = gradle.startParameter.taskNames.any { taskName ->
    taskName.contains("release", ignoreCase = true)
}
val allowDebugReleaseSigning =
    providers.gradleProperty("allowDebugReleaseSigning").orNull == "true"
if (releaseTaskRequested && !releaseSigningPropertiesFile.exists() && !allowDebugReleaseSigning) {
    throw GradleException(
        "Production release signing is not configured. Create android/key.properties; " +
            "use -PallowDebugReleaseSigning=true only for local testing."
    )
}

android {
    namespace = "id.hallo.kafein.hallo_kafein_pos"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "id.hallo.kafein.hallo_kafein_pos"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (releaseSigningPropertiesFile.exists()) {
        val requiredSigningProperties = listOf(
            "storeFile",
            "storePassword",
            "keyAlias",
            "keyPassword",
        )
        val missingSigningProperties = requiredSigningProperties.filter {
            releaseSigningProperties.getProperty(it).isNullOrBlank()
        }
        if (missingSigningProperties.isNotEmpty()) {
            throw GradleException(
                "Missing ${missingSigningProperties.joinToString()} in android/key.properties"
            )
        }
        signingConfigs {
            create("release") {
                storeFile = file(releaseSigningProperties.getProperty("storeFile"))
                storePassword = releaseSigningProperties.getProperty("storePassword")
                keyAlias = releaseSigningProperties.getProperty("keyAlias")
                keyPassword = releaseSigningProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Never ship a production release signed with the public debug key implicitly.
            signingConfig = if (releaseSigningPropertiesFile.exists()) {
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

val copyBrandedReleaseApk = tasks.register<Copy>("copyBrandedReleaseApk") {
    into(layout.buildDirectory.dir("outputs/flutter-apk"))
    // `flutter build apk` only reports success when app-release.apk is present, so keep both names.
    from(layout.buildDirectory.file("outputs/apk/release/app-release.apk"))
    from(layout.buildDirectory.file("outputs/apk/release/app-release.apk")) {
        rename { "Hallo-Kafein.apk" }
    }
}

tasks.configureEach {
    if (name == "assembleRelease") {
        finalizedBy(copyBrandedReleaseApk)
    }
}

flutter {
    source = "../.."
}
