$NetBSD$

Minix (Ixolo) is a UNIX: its clang does not predefine __unix__, so the
bundled WTF must be told (from Ixolo external/qt6).

--- src/3rdparty/masm/wtf/Platform.h.orig
+++ src/3rdparty/masm/wtf/Platform.h
@@ -412,6 +412,11 @@
 #define WTF_OS_NETBSD 1
 #endif
 
+/* OS(MINIX) - MINIX 3 (NetBSD-derived userland) */
+#if defined(__minix)
+#define WTF_OS_MINIX 1
+#endif
+
 /* OS(OPENBSD) - OpenBSD */
 #ifdef __OpenBSD__
 #define WTF_OS_OPENBSD 1
@@ -461,6 +466,7 @@
     || OS(HURD)             \
     || OS(INTEGRITY)        \
     || OS(LINUX)            \
+    || OS(MINIX)            \
     || OS(NETBSD)           \
     || OS(OPENBSD)          \
     || OS(QNX)              \
