# WorkManager (a dependency of Google Mobile Ads) creates its Room database by
# reflection. Under R8 full mode its generated constructor was removed and the
# app crashed at launch with "Failed to create an instance of
# androidx.work.impl.WorkDatabase". Keep the constructors of Room databases.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
