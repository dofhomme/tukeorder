import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 可选：从 android/key.properties 读取正式签名（文件被 .gitignore 排除）
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) load(FileInputStream(f))
}

android {
    namespace = "cn.tuke.kaidan_printer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "cn.tuke.kaidan_printer"
        // 明确锁定到 21，覆盖绝大多数 Android 5.0+ 机型，且满足新蓝牙权限模型
        minSdk = 21
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        // 仅保留中文 + 英文资源，剔除其他语言的 strings.xml（减小 APK 体积）
        resourceConfigurations += listOf("zh", "zh-rCN", "zh-rHK", "zh-rTW", "en")
        // arm64 单架构由 CI 的 flutter build --split-per-abi --target-platform android-arm64 控制
        // 勿在此设置 ndk.abiFilters，会与 split-per-abi 冲突导致 Gradle 构建失败

        // 明确不打包任何 native 调试符号 / 符号表，Flutter Release 默认就不该带；
        // 显式声明可以避免 AGP 在某些版本意外插入调试段，节省 1~3 MB。
        ndk {
            debugSymbolLevel = "NONE"
        }
    }

    // 不在 APK / Bundle 中嵌入 R8 依赖元信息（Play 上传校验用），可减少 100~200 KB
    // 同时降低反编译可读性。对自托管 / 蒲公英 / 自有 CDN 分发场景无影响。
    dependenciesInfo {
        includeInApk = false
        includeInBundle = false
    }

    packaging {
        resources {
            excludes += setOf(
                "META-INF/DEPENDENCIES",
                "META-INF/LICENSE",
                "META-INF/LICENSE.txt",
                "META-INF/LICENSE.md",
                "META-INF/LICENSE-notice.md",
                "META-INF/NOTICE",
                "META-INF/NOTICE.txt",
                "META-INF/NOTICE.md",
                "META-INF/AL2.0",
                "META-INF/LGPL2.1",
                "META-INF/INDEX.LIST",
                "META-INF/proguard/**",
                "META-INF/maven/**",
                "META-INF/*.kotlin_module",
                "META-INF/*.version",
                // Multi-Release Jar：Java 9+ 才用的副本，Android 用 desugar 处理，不需要
                "META-INF/versions/**",
                // 常见三方库附带的更新日志 / 协议 / 依赖关系列表，运行期无用
                "META-INF/CHANGES",
                "META-INF/README*",
                "META-INF/com.android.tools/**",
                "META-INF/androidx.*.version",
                "META-INF/io.netty.versions.properties",
                "META-INF/native-image/**",
                "kotlin/**",
                "kotlin-tooling-metadata.json",
                "**/*.proto",
                "**/*.kotlin_builtins",
                "**/*.kotlin_metadata",
                "DebugProbesKt.bin",
                // OkHttp / 公证文件 / 校验摘要的开发期文件
                "okhttp3/internal/publicsuffix/NOTICE",
                "**/*.txt.asc",
                "**/*.md.asc",
            )
        }
        jniLibs {
            useLegacyPackaging = false
        }
    }

    signingConfigs {
        // 若存在 android/key.properties + keystore 文件，则使用正式签名。
        //
        // 关键：所有版本的 APK 必须用同一份 keystore 签名，否则用户更新时
        // Android 会拒绝安装，提示"签名不一致"，必须先卸载旧版才能装新版
        // （连带本地数据丢失）。
        //
        // 同时启用 v1 (JAR signing) + v2 (APK Signature Scheme) + v3
        // (key rotation)，以兼容 Android 5.0 ~ 14+ 所有版本。
        if (keystoreProperties.getProperty("storeFile") != null) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                // key.properties 在 android/ 下，storeFile 相对本模块目录 android/app/
                val storePath = keystoreProperties.getProperty("storeFile")!!
                    .removePrefix("app/")
                storeFile = file(storePath)
                storePassword = keystoreProperties.getProperty("storePassword")
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            // 若已配置 key.properties 则用 release 签名（推荐）。
            // CI 环境（GITHUB_ACTIONS=true）未配置则直接失败，禁止临时 debug 签名上线。
            // 本地无 key.properties 时仍允许 debug，便于 flutter run --release 调试。
            // 详见 docs/SIGNING.md。
            val hasReleaseKeystore = keystoreProperties.getProperty("storeFile") != null
            val isCi = System.getenv("GITHUB_ACTIONS") == "true"
                    || System.getenv("CI") == "true"
            signingConfig = when {
                hasReleaseKeystore -> signingConfigs.getByName("release")
                isCi -> throw GradleException(
                    "Release 构建缺少 android/key.properties / tukorder-release.jks。\n" +
                    "请在 GitHub Secrets 配置 ANDROID_KEYSTORE_BASE64 等 4 项，" +
                    "或本地运行: pwsh tool/setup_release_signing.ps1"
                )
                else -> {
                    println("⚠️  release 未配置 key.properties，本机构建使用 debug 签名（勿用于分发）")
                    signingConfigs.getByName("debug")
                }
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        debug {
            // Debug 也启用基本资源缩减，加快本机调试
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }

    bundle {
        language { enableSplit = true }
        density  { enableSplit = true }
        abi      { enableSplit = true }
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
