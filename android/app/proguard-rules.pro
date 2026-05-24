# Flutter
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn io.flutter.embedding.**

# 蓝牙打印插件（反射/Platform Channel）
-keep class com.example.bluetooth_print.** { *; }
-keep class cn.com.heaton.** { *; }

# sqflite / path_provider / shared_preferences 等常用插件
-keep class com.tekartik.sqflite.** { *; }
-keep class io.flutter.plugins.** { *; }

# 保留注解与泛型签名，避免 R8 误删
-keepattributes *Annotation*, Signature, InnerClasses, EnclosingMethod

# ML Kit / CameraX（mobile_scanner 扫码）
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn com.google.android.gms.**
