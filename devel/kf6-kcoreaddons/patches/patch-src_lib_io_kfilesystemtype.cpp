$NetBSD: patch-src_lib_io_kfilesystemtype.cpp,v 1.2 2026/09/06 10:05:12 markd Exp $

Fix #endif logic.

Minix (Ixolo): use statvfs and f_fstypename, as on NetBSD (from Ixolo's
external/kf6).

--- src/lib/io/kfilesystemtype.cpp.orig
+++ src/lib/io/kfilesystemtype.cpp
@@ -61,7 +61,7 @@
     return kde_typeFromName(QLatin1String(c));
 }
 
-#if defined(Q_OS_BSD4) && !defined(Q_OS_NETBSD)
+#if defined(Q_OS_BSD4) && !defined(Q_OS_NETBSD) && !defined(__minix)
 #include <sys/mount.h>
 #include <sys/param.h>
 
@@ -229,7 +229,7 @@
 }
 
 #elif defined(Q_OS_AIX) || defined(Q_OS_HPUX) || defined(Q_OS_QNX) || defined(Q_OS_SCO) || defined(Q_OS_UNIXWARE) || defined(Q_OS_RELIANT)                     \
-    || defined(Q_OS_NETBSD)
+    || defined(Q_OS_NETBSD) || defined(__minix)
 #include <sys/statvfs.h>
 
 KFileSystemType::Type determineFileSystemTypeImpl(const QByteArray &path)
@@ -238,7 +238,7 @@
     if (statvfs(path.constData(), &buf) != 0) {
         return KFileSystemType::Unknown;
     }
-#if defined(Q_OS_NETBSD)
+#if defined(Q_OS_NETBSD) || defined(__minix)
     return kde_typeFromName(buf.f_fstypename);
 #else
     return kde_typeFromName(buf.f_basetype);
@@ -268,7 +268,6 @@
         return KFileSystemType::Other;
     }
 }
-#endif
 #else
 KFileSystemType::Type determineFileSystemTypeImpl(const QByteArray &path)
 {
@@ -276,6 +275,7 @@
     return KFileSystemType::Unknown;
 }
 #endif
+#endif
 
 KFileSystemType::Type KFileSystemType::fileSystemType(const QString &path)
 {
