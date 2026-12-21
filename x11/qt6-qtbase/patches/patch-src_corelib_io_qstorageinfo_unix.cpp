$NetBSD: patch-src_corelib_io_qstorageinfo_unix.cpp,v 1.3 2025/11/11 12:34:13 adam Exp $

Fix build on SunOS.

Minix (Ixolo): statvfs and getmntinfo, as on NetBSD (from Ixolo
external/qt6, 07).

--- src/corelib/io/qstorageinfo_unix.cpp.orig
+++ src/corelib/io/qstorageinfo_unix.cpp
@@ -37,7 +37,7 @@
 #endif
 
 #if defined(Q_OS_BSD4)
-#  if defined(Q_OS_NETBSD)
+#  if defined(Q_OS_NETBSD) || defined(Q_OS_MINIX)
 #    define QT_STATFSBUF struct statvfs
 #    define QT_STATFS    ::statvfs
 #  else
@@ -48,10 +48,10 @@
 #  if !defined(ST_RDONLY)
 #    define ST_RDONLY MNT_RDONLY
 #  endif
-#  if !defined(_STATFS_F_FLAGS) && !defined(Q_OS_NETBSD)
+#  if !defined(_STATFS_F_FLAGS) && !defined(Q_OS_NETBSD) && !defined(Q_OS_MINIX)
 #    define _STATFS_F_FLAGS 1
 #  endif
-#elif defined(Q_OS_HAIKU) || defined(Q_OS_CYGWIN)
+#elif defined(Q_OS_HAIKU) || defined(Q_OS_CYGWIN) || defined(Q_OS_SOLARIS)
 #  define QT_STATFSBUF struct statvfs
 #  define QT_STATFS    ::statvfs
 #else
@@ -407,7 +407,7 @@
     QT_EINTR_LOOP(result, QT_STATFS(QFile::encodeName(rootPath).constData(), &statfs_buf));
     valid = ready = (result == 0);
     if (valid) {
-#if defined(Q_OS_INTEGRITY) || (defined(Q_OS_BSD4) && !defined(Q_OS_NETBSD)) || defined(Q_OS_RTEMS)
+#if defined(Q_OS_INTEGRITY) || (defined(Q_OS_BSD4) && !defined(Q_OS_NETBSD) && !defined(Q_OS_MINIX)) || defined(Q_OS_RTEMS)
         bytesTotal = statfs_buf.f_blocks * statfs_buf.f_bsize;
         bytesFree = statfs_buf.f_bfree * statfs_buf.f_bsize;
         bytesAvailable = statfs_buf.f_bavail * statfs_buf.f_bsize;
@@ -420,6 +420,9 @@
 #if defined(Q_OS_ANDROID) || defined(Q_OS_BSD4) || defined(Q_OS_INTEGRITY) || defined(Q_OS_RTEMS)
 #if defined(_STATFS_F_FLAGS)
         readOnly = (statfs_buf.f_flags & ST_RDONLY) != 0;
+#elif defined(Q_OS_NETBSD) || defined(Q_OS_MINIX)
+        // statvfs, not statfs: the flags are in f_flag.
+        readOnly = (statfs_buf.f_flag & ST_RDONLY) != 0;
 #endif
 #else
         readOnly = (statfs_buf.f_flag & ST_RDONLY) != 0;
