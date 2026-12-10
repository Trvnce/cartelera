import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Clave de firma de las versiones publicadas (android/key.properties, fuera del repo).
// Sin ella se firma con la de depuración: sirve para probar, pero esas compilaciones no
// pueden actualizar una app instalada desde GitHub Releases ni al revés.
val keystoreProps = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val hasReleaseKey = keystoreProps.getProperty("storeFile") != null

android {
    namespace = "io.github.trvnce.cartelera"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Lo exige flutter_local_notifications (avisos de pases nuevos).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.trvnce.cartelera"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Vista previa del diseño de iPhone (`--android-project-arg=iosPreview=true`):
        // app aparte, «Cartelera iOS», que convive con la normal.
        val iosPreview = project.findProperty("iosPreview") == "true"
        // La de Google Play la firma Google con su propia clave, así que no puede instalarse
        // encima de la de GitHub (firmada con la nuestra). Para que convivan, la de GitHub
        // lleva otro identificador: io.github.trvnce.cartelera.github. La de Play conserva
        // io.github.trvnce.cartelera, que es el registrado en Play Console.
        val playStore = project.findProperty("playStore") == "true"
        applicationIdSuffix = (if (playStore) "" else ".github") + (if (iosPreview) ".iospreview" else "")
        manifestPlaceholders["appLabel"] = if (iosPreview) "Cartelera iOS" else "Cartelera"
    }

    // Compilación para Google Play (`--android-project-arg=playStore=true`, en android.yml):
    // quita el permiso de instalar APKs, que Play no admite en una app como esta.
    if (project.findProperty("playStore") == "true") {
        sourceSets.getByName("release").manifest.srcFile("src/play/AndroidManifest.xml")
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
                storePassword = keystoreProps.getProperty("storePassword")
                keyAlias = keystoreProps.getProperty("keyAlias")
                keyPassword = keystoreProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
            // Reglas propias (ML Kit), además de las de Flutter y Android.
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // enableEdgeToEdge() en MainActivity (vista de borde a borde de Android 15).
    implementation("androidx.activity:activity-ktx:1.10.1")
    // Lectura del texto de las entradas en imagen, en el propio móvil (TicketOcr.kt).
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Lectura del QR (o del código de barras) de las entradas, también en el móvil.
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
}
