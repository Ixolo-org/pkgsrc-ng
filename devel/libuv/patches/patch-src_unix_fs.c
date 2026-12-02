$NetBSD: patch-src_unix_fs.c,v 1.8 2024/09/30 17:05:46 adam Exp $

Fix portability on NetBSD.
Apply MacPorts patch-libuv-legacy.diff for pre-10.7 platforms.

--- src/unix/fs.c.orig
+++ src/unix/fs.c
@@ -76,6 +76,7 @@
 #elif defined(__sun)      || \
       defined(__MVS__)    || \
       defined(__NetBSD__) || \
+      defined(__minix)  || \
       defined(__HAIKU__)  || \
       defined(__QNX__)
 # include <sys/statvfs.h>
@@ -209,6 +210,7 @@
     || defined(__FreeBSD__)                                                   \
     || defined(__HAIKU__)                                                     \
     || defined(__NetBSD__)                                                    \
+    || defined(__minix)                                                     \
     || defined(__OpenBSD__)                                                   \
     || defined(__linux__)                                                     \
     || defined(__sun)                                                         \
@@ -571,7 +573,12 @@
   int n;
 
   dents = NULL;
+#ifdef __minix
+  n = scandir(req->path, &dents, uv__fs_scandir_filter,
+              (int (*)(const void *, const void *))uv__fs_scandir_sort);
+#else
   n = scandir(req->path, &dents, uv__fs_scandir_filter, uv__fs_scandir_sort);
+#endif
 
   /* NOTE: We will use nbufs as an index field */
   req->nbufs = 0;
@@ -677,6 +684,7 @@
 #if defined(__sun)      || \
     defined(__MVS__)    || \
     defined(__NetBSD__) || \
+    defined(__minix)  || \
     defined(__HAIKU__)  || \
     defined(__QNX__)
   struct statvfs buf;
@@ -699,6 +707,7 @@
     defined(__MVS__)      || \
     defined(__OpenBSD__)  || \
     defined(__NetBSD__)   || \
+    defined(__minix)    || \
     defined(__HAIKU__)    || \
     defined(__QNX__)
   stat_fs->f_type = 0;  /* f_type is not supported. */
@@ -1073,7 +1082,7 @@
     return -1;
   }
 /* sendfile() on iOS(arm64) will throw SIGSYS signal cause crash. */
-#elif (defined(__APPLE__) && !TARGET_OS_IPHONE)                               \
+#elif (defined(__APPLE__) && MAC_OS_X_VERSION_MAX_ALLOWED >= 1050 && !TARGET_OS_IPHONE) \
     || defined(__DragonFly__)                                                 \
     || defined(__FreeBSD__)
   {
@@ -1444,7 +1453,7 @@
   dst->st_blksize = src->st_blksize;
   dst->st_blocks = src->st_blocks;
 
-#if defined(__APPLE__)
+#if defined(__APPLE__) || defined(__NetBSD__)
   dst->st_atim.tv_sec = src->st_atimespec.tv_sec;
   dst->st_atim.tv_nsec = src->st_atimespec.tv_nsec;
   dst->st_mtim.tv_sec = src->st_mtimespec.tv_sec;
@@ -1471,7 +1480,6 @@
     defined(__DragonFly__)   || \
     defined(__FreeBSD__)     || \
     defined(__OpenBSD__)     || \
-    defined(__NetBSD__)      || \
     defined(_GNU_SOURCE)     || \
     defined(_BSD_SOURCE)     || \
     defined(_SVID_SOURCE)    || \
@@ -1483,8 +1491,7 @@
   dst->st_mtim.tv_nsec = src->st_mtim.tv_nsec;
   dst->st_ctim.tv_sec = src->st_ctim.tv_sec;
   dst->st_ctim.tv_nsec = src->st_ctim.tv_nsec;
-# if defined(__FreeBSD__)    || \
-     defined(__NetBSD__)
+# if defined(__FreeBSD__)
   dst->st_birthtim.tv_sec = src->st_birthtim.tv_sec;
   dst->st_birthtim.tv_nsec = src->st_birthtim.tv_nsec;
   dst->st_flags = src->st_flags;
