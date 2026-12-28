import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// 업로드 키는 저장소에 두지 않는다. android/key.properties(로컬) 또는 CI 비밀값에서 읽고,
// 키가 없으면 시험 설치용으로 디버그 키를 쓴다. 디버그 키로 만든 파일은 Play에 올릴 수 없다.
val uploadKey = Properties().apply {
    val file = rootProject.file("key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "com.peterchoi.familysearchhelper"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    defaultConfig {
        applicationId = "com.peterchoi.familysearchhelper"
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    lint {
        checkReleaseBuilds = false
        abortOnError = false
    }

    signingConfigs {
        if (uploadKey.getProperty("storeFile") != null) {
            create("upload") {
                storeFile = file(uploadKey.getProperty("storeFile"))
                storePassword = uploadKey.getProperty("storePassword")
                keyAlias = uploadKey.getProperty("keyAlias")
                keyPassword = uploadKey.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload") ?: signingConfigs.getByName("debug")
            isMinifyEnabled = false
            isShrinkResources = false
            ndk { debugSymbolLevel = "none" }
        }
    }
    buildFeatures { buildConfig = false }
}

dependencies {
    // 한자(중국어) 인식 모델을 APK 에 직접 번들 — 완전 오프라인·온디바이스.
    // google_mlkit_text_recognition 플러그인은 이 모듈을 compileOnly 로만
    // 선언하므로(=APK 미포함), 직접 implementation 으로 추가하지 않으면
    // 한자 인식 호출 시 네이티브 코드 부재로 강제 종료된다. (v1.0.6 핵심 수정)
    // 16.0.1 = 16KB 페이지 정렬 네이티브 라이브러리.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
}

flutter { source = "../.." }
