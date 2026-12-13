# Flutter wrapper, embedding & generated/native plugin classes
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**
-keep class io.flutter.plugins.** { *; }

# Honor @Keep annotations including constructors & members under R8 full mode
-keep @androidx.annotation.Keep class * {
    public <init>(...);
    *;
}

# PARABOLA Android runner, Presentation display & platform channel classes
-keep class science.deptoftheunseen.parabola.** { *; }

# Keep AndroidX / Play rules optional so F-Droid (GMS-free) builds shrink cleanly under R8 full mode
-dontwarn androidx.room.**
-dontwarn androidx.work.**
-dontwarn androidx.startup.**
-dontwarn androidx.versionedparcelable.**
-dontwarn com.google.android.gms.**

# AndroidX Startup, WorkManager & Room (pulled in by Google Mobile Ads;
# legacy room-runtime 2.2.5 / work-runtime 2.7.0 omit member specs needed by R8 full mode)
-keep class * extends androidx.room.RoomDatabase {
    public <init>();
    *;
}
-keep class androidx.work.impl.** { *; }
-keep class * extends androidx.work.Worker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
    *;
}
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
    *;
}
-keep class * extends androidx.work.InputMerger {
    public <init>();
    *;
}
-keep class * extends androidx.startup.Initializer {
    public <init>();
    *;
}

# VersionedParcelable & Google Play Services ReflectedParcelable under R8 full mode
-keep class * implements androidx.versionedparcelable.VersionedParcelable {
    public <init>();
    *;
}
-keep public class androidx.versionedparcelable.ParcelImpl {
    public <init>(...);
    *;
}
-keep class * implements com.google.android.gms.common.internal.ReflectedParcelable {
    public <init>(...);
    *;
}

# Google ZXing core QR decoding
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**

# Google Mobile Ads & User Messaging Platform (Play Store builds)
-keep class com.google.android.gms.ads.** { *; }
-dontwarn com.google.android.gms.ads.**
-keep class com.google.android.ump.** { *; }
-dontwarn com.google.android.ump.**
-dontwarn com.google.errorprone.annotations.**
