$NetBSD$

Minix (Ixolo): declarations for stopping the Wayland event-reader
threads around fork() (from Ixolo external/qt6, 13).

--- src/plugins/platforms/wayland/qwaylanddisplay_p.h.orig
+++ src/plugins/platforms/wayland/qwaylanddisplay_p.h
@@ -284,6 +284,10 @@
 
     void initEventThread();
 
+    // MINIX: stop/recreate the Wayland event-reader threads around fork().
+    void quiesceEventThreadsForFork();
+    void resumeEventThreadsAfterFork();
+
 public Q_SLOTS:
     void flushRequests();
 
