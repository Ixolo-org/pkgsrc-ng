$NetBSD$

Create the colour-scheme manager only in GUI applications; in a
QCoreApplication it crashed reading a palette that was never created
(from Ixolo's external/kf6).

--- src/kicontheme.cpp.orig
+++ src/kicontheme.cpp
@@ -46,6 +46,13 @@
 // so don't actually touch anything icon-related here
 static void initThemeHelper()
 {
+    // A color scheme is a palette, and only a QGuiApplication has one: in a
+    // plain QCoreApplication (a D-Bus helper like plasma-shutdown) the
+    // manager's QGuiApplication::setPalette() dereferences a palette that
+    // does not exist and the program crashes on its first event.
+    if (!qobject_cast<QGuiApplication *>(QCoreApplication::instance())) {
+        return;
+    }
     // postpone until QGuiApplication applies initial palette
     QTimer::singleShot(0, [] {
         // follow the system color, construct the global manager for that
