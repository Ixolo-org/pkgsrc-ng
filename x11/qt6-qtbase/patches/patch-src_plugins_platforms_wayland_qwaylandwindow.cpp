$NetBSD$

Minix (Ixolo): frame callbacks on the default queue; see the comment
(from Ixolo external/qt6, 09).

--- src/plugins/platforms/wayland/qwaylandwindow.cpp.orig
+++ src/plugins/platforms/wayland/qwaylandwindow.cpp
@@ -1800,11 +1800,25 @@
     if (mWaitingForFrameCallback)
         return;
 
+#if defined(__minix)
+    /*
+     * MINIX: put the frame callback on the default event queue, not the
+     * dedicated frameEventQueue.  The latter is drained by its own
+     * SelfDispatch thread, which does not deliver events here: two threads
+     * sharing the one wl_display fd through wl_display_prepare_read never
+     * hand the frame queue to the frame thread, so handleFrameCallback() is
+     * never called and the window paints one frame and then freezes.  The
+     * default queue is dispatched from the main thread and works.
+     */
+    mFrameCallback = wl_surface_frame(mSurface->object());
+    wl_callback_add_listener(mFrameCallback, &QWaylandWindow::callbackListener, this);
+#else
     struct ::wl_surface *wrappedSurface = reinterpret_cast<struct ::wl_surface *>(wl_proxy_create_wrapper(mSurface->object()));
     wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(wrappedSurface), mDisplay->frameEventQueue());
     mFrameCallback = wl_surface_frame(wrappedSurface);
     wl_proxy_wrapper_destroy(wrappedSurface);
     wl_callback_add_listener(mFrameCallback, &QWaylandWindow::callbackListener, this);
+#endif
     mWaitingForFrameCallback = true;
 
     // Start a timer for handling the case when the compositor stops sending frame callbacks.
