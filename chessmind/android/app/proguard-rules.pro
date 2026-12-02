# Flutter engine & embedding
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**

# ChessMind app classes & MethodChannel
-keep class com.chessmind.chessmind.** { *; }

# MultiStockfish / Stockfish JNI bindings
-keep class org.lichess.multistockfish** { *; }
-keep class com.github.dart_lang.jni.** { *; }

# Audioplayers plugin
-keep class xyz.luan.audioplayers.** { *; }

# Preserve all native JNI methods
-keepclassmembers class * {
    native <methods>;
}

# AndroidX DataStore (used by shared_preferences_android)
-keepclassmembers class * extends androidx.datastore.** { *; }

# Sqflite local indexed chess database
-keep class com.tekartik.sqflite.** { *; }
