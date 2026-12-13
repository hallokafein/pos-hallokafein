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

    buildFeatures {
        // Flavor-specific launcher labels use resValue("string", "app_name", ...).
        resValues = true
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

    flavorDimensions += "env"

    productFlavors {
        create("production") {
            dimension = "env"
            resValue("string", "app_name", "HalloKafein")
        }
        create("staging") {
            dimension = "env"
            // Suffix keeps the staging build installable next to production on the same device.
            applicationIdSuffix = ".staging"
            versionNameSuffix = "-staging"
            resValue("string", "app_name", "HalloKafein Staging")
        }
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
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

// Flavor builds land in outputs/apk/<flavor>/release. Keep a branded copy next to the
// Flutter output so testers can tell the staging and production APKs apart by filename.
val brandedApkNames = mapOf(
    "production" to "Hallo-Kafein.apk",
    "staging" to "Hallo-Kafein-Staging.apk",
)
brandedApkNames.forEach { (flavor, brandedName) ->
    val flavorName = flavor.replaceFirstChar { it.uppercase() }
    val copyTask = tasks.register<Copy>("copyBranded${flavorName}Apk") {
        into(layout.buildDirectory.dir("outputs/flutter-apk"))
        from(layout.buildDirectory.file("outputs/apk/$flavor/release/app-$flavor-release.apk")) {
            rename { brandedName }
        }
    }
    tasks.configureEach {
        if (name == "assemble${flavorName}Release") {
            finalizedBy(copyTask)
        }
    }
}

flutter {
    source = "../.."
}
