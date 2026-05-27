# ============================================================
# 图可开单打印 — R8 / ProGuard 规则
# 目标：尽量收缩 Java 字节码体积，同时保留 Flutter / 关键插件反射点。
# ============================================================

# ----- Flutter 嵌入层（必须保留，否则启动崩溃） -----
-keep class io.flutter.embedding.android.** { *; }
-keep class io.flutter.embedding.engine.** { *; }
-keep class io.flutter.plugin.common.** { *; }
-keep class io.flutter.plugin.platform.** { *; }
-dontwarn io.flutter.embedding.**

# ----- Method channel 插件（按需保留，不再保留整个 io.flutter.plugins） -----
-keep class com.tekartik.sqflite.** { *; }
-keep class com.baseflow.permissionhandler.** { *; }
-keep class io.flutter.plugins.imagepicker.** { *; }
-keep class io.flutter.plugins.urllauncher.** { *; }
-keep class io.flutter.plugins.sharedpreferences.** { *; }
-keep class io.flutter.plugins.pathprovider.** { *; }
-keep class dev.fluttercommunity.plus.** { *; }

# ----- 蓝牙打印（print_bluetooth_thermal） -----
-keep class app.web.groons.print_bluetooth_thermal.** { *; }

# ----- 应用内打开 / 安装 APK -----
-keep class com.crazecoder.openfile.** { *; }

# ----- 扫码：CameraX + Google ML Kit Barcode（bundled） -----
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.google.mlkit.vision.** { *; }
-keep class com.google.mlkit.common.** { *; }
-keep class com.google.android.gms.vision.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**

# ----- 保留注解 + 泛型签名，避免 JSON / 反射相关库出问题 -----
-keepattributes *Annotation*
-keepattributes Signature
-keepattributes InnerClasses
-keepattributes EnclosingMethod

# ----- 移除发布版日志，进一步减小体积 + 防止信息泄露 -----
-assumenosideeffects class android.util.Log {
    public static *** d(...);
    public static *** v(...);
    public static *** i(...);
}

# ============================================================
# 体积进一步压榨（与 enableR8.fullMode=true 配合）
# ============================================================
# 把所有类移动到根默认包，缩短 DEX 中每条 String 引用的字符长度。
# R8 在 fullMode 下默认接近此行为，但显式声明可以避免少数三方库
# 因为子包结构而绕过 repackage。
-repackageclasses ''

# 允许 R8 修改字段 / 方法的可见性（private/protected/public）以利于内联与合并，
# 配合 -repackageclasses 通常再省 200~500 KB DEX。
-allowaccessmodification

# Kotlin 协程内部的 stack-trace 增强类（仅 debug 体验用，运行期不需要）。
-dontwarn kotlinx.coroutines.debug.**
-dontwarn kotlinx.coroutines.internal.**

# 主流三方库的 dontwarn 兜底，避免 R8 因为 missing 类而保守地保留过多代码
-dontwarn javax.annotation.**
-dontwarn org.checkerframework.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
