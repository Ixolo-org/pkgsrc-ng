$NetBSD$

Use POSIX uv/posix.h platform definitions on MINIX 3 / Ixolo.

--- include/uv/unix.h.orig	2026-02-23 19:21:00.000000000 +0000
+++ include/uv/unix.h
@@ -66,7 +66,8 @@
 #elif defined(__CYGWIN__) || \
       defined(__MSYS__)   || \
       defined(__HAIKU__)  || \
       defined(__QNX__)    || \
-      defined(__GNU__)
+      defined(__GNU__)    || \
+      defined(__minix)
 # include "uv/posix.h"
 #endif
