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
