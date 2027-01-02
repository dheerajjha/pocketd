# Keep rules for this app only; libraries that need their own usually ship them.

# LiteRT-LM's engine is C++ that finds its Kotlin side by name: the callbacks it streams words to, the settings it reads
# and the exceptions it throws. The library ships no rules of its own, and renamed, the first load ends the process.
-keep class com.google.ai.edge.litertlm.** { *; }

# Widgets are drawn by WorkManager, which makes one of these by name. Its own rule keeps the class but, as R8 now reads
# it, not the constructor. Without this every widget stays on its loading spinner, in release builds only.
-keepclassmembers class * extends androidx.work.InputMerger { public <init>(); }

# Glance persists the provider's canonical class name between launches and app upgrades.
-keepnames class dev.pocketd.app.widget.* extends androidx.glance.appwidget.GlanceAppWidget

