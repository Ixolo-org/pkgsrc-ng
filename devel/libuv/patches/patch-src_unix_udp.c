$NetBSD: patch-src_unix_udp.c,v 1.7 2026/02/11 09:05:25 adam Exp $

Apply MacPorts patch-libuv-legacy.diff for pre-10.7 platforms.

--- src/unix/udp.c.orig
+++ src/unix/udp.c
@@ -840,10 +840,12 @@
 
 #if !defined(__OpenBSD__) &&                                        \
     !defined(__NetBSD__) &&                                         \
+    !defined(__minix) &&                                         \
     !defined(__ANDROID__) &&                                        \
     !defined(__DragonFly__) &&                                      \
     !defined(__GNU__) &&                                            \
-    !defined(QNX_IOPKT)
+    !defined(QNX_IOPKT) && \
+    (!defined(__APPLE__) || MAC_OS_X_VERSION_MAX_ALLOWED >= 1070)
 static int uv__udp_set_source_membership4(uv_udp_t* handle,
                                           const struct sockaddr_in* multicast_addr,
                                           const char* interface_addr,
@@ -1052,10 +1054,12 @@
                                  uv_membership membership) {
 #if !defined(__OpenBSD__) &&                                        \
     !defined(__NetBSD__) &&                                         \
+    !defined(__minix) &&                                         \
     !defined(__ANDROID__) &&                                        \
     !defined(__DragonFly__) &&                                      \
     !defined(__GNU__) &&                                          \
-    !defined(QNX_IOPKT)
+    !defined(QNX_IOPKT) && \
+    (!defined(__APPLE__) || MAC_OS_X_VERSION_MAX_ALLOWED >= 1070)
   int err;
   union uv__sockaddr mcast_addr;
   union uv__sockaddr src_addr;
