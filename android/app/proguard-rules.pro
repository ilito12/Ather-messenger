# ══════════════════════════════════════════════════════════════
# ATHER MESSENGER — ProGuard rules
# ══════════════════════════════════════════════════════════════

# ─── Flutter ─────────────────────────────────────────────────
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class io.flutter.embedding.** { *; }
-dontwarn io.flutter.embedding.**

# ─── Firebase ────────────────────────────────────────────────
-keep class com.google.firebase.** { *; }
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.google.android.gms.**

# ─── Google Play Core (deferred components) ─────────────────
-dontwarn com.google.android.play.core.**

# ─── Наши плагины ────────────────────────────────────────────
-keep class com.dexterous.flutterlocalnotifications.** { *; }
-keep class com.ather.messenger.** { *; }

# ─── Supabase / Gotrue ──────────────────────────────────────
-keep class io.supabase.** { *; }
-dontwarn io.supabase.**

# ─── Secure Storage / Biometric ─────────────────────────────
-keep class com.it_nomads.fluttersecurestorage.** { *; }
-keep class androidx.biometric.** { *; }

# ─── Nearby Connections (если используешь) ──────────────────
# -keep class com.google.android.gms.nearby.** { *; }

# ─── Криптография ───────────────────────────────────────────
-keep class javax.crypto.** { *; }
-keep class java.security.** { *; }

# ─── OkHttp / Okio ──────────────────────────────────────────
-dontwarn okhttp3.**
-dontwarn okio.**
-dontwarn retrofit2.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**

# ─── Сохраняем модели данных (JSON serialization) ──────────
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}

# ─── Отладочная информация — для чтения крашлогов ──────────
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile