$NetBSD: patch-src_corelib_thread_qthread__unix.cpp,v 1.1 2026/04/30 06:38:37 adam Exp $

Support NetBSD.

Minix (Ixolo): pthread_setname_np() is NetBSD's printf-style one.

--- src/corelib/thread/qthread_unix.cpp.orig
+++ src/corelib/thread/qthread_unix.cpp
@@ -350,6 +350,12 @@
         pthread_setname_np(name);
 #  elif defined(Q_OS_OPENBSD)
         pthread_set_name_np(pthread_self(), name);
+#  elif defined(Q_OS_MINIX)
+        /* MINIX follows NetBSD: pthread_setname_np(thread, fmt, arg), which is
+         * printf-style, not the two-argument form the other BSDs use. */
+        pthread_setname_np(pthread_self(), "%s", const_cast<char *>(name));
+#  elif defined(Q_OS_NETBSD)
+        pthread_setname_np(pthread_self(), name, nullptr);
 #  elif defined(Q_OS_QNX) || defined(Q_OS_BSD4)
         pthread_setname_np(pthread_self(), name);
 #  else
