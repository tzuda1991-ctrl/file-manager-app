# Proguard rules
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class com.filemanager.app.FileBridgeService { *; }
-keep class com.filemanager.app.IFileBridgeService** { *; }
-keep class rikka.shizuku.** { *; }
-dontwarn io.flutter.embedding.**
