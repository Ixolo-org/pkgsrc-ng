$NetBSD: patch-src_corelib_io_qprocess__unix.cpp,v 1.1 2024/05/13 10:59:53 jperkin Exp $

SunOS needs sys/termios.h for TIOCNOTTY.

Minix (Ixolo): start processes with fork(), not vfork(); see the
comment (from Ixolo external/qt6, 11).  Pipes have no FIONREAD: when it
fails, read what a readable pipe holds instead of one byte at a time.

--- src/corelib/io/qprocess_unix.cpp.orig
+++ src/corelib/io/qprocess_unix.cpp
@@ -33,6 +33,10 @@
 #  include <sys/neutrino.h>
 #endif
 
+#ifdef Q_OS_SOLARIS
+#  include <sys/termios.h>
+#endif
+
 #include <errno.h>
 #include <limits.h>
 #include <stdlib.h>
@@ -694,6 +698,18 @@
     return false;
 #endif
 
+#if defined(__minix)
+    // MINIX: vfork() suspends the calling process and lends its address space to
+    // the child until the child exec()s or exits.  In a multithreaded Qt process
+    // that is unsafe: qtwayland runs a Wayland event-reader thread, and freezing
+    // every thread but the forking one (with the address space borrowed out from
+    // under them) wedges that reader.  The concrete symptom is that the LXQt
+    // panel freezes the instant it launches an app via QProcess::startDetached().
+    // Plain fork() gives the child its own address space and leaves the parent's
+    // threads running, so use it here.
+    return false;
+#endif
+
     // Dynamically detect whether libasan or libtsan are loaded into the
     // process' memory. We need this because the user's code may be compiled
     // with ASan or TSan, but not Qt.
@@ -1029,6 +1045,18 @@
     qint64 available = 0;
     if (::ioctl(channel->pipe[0], FIONREAD, (char *) &nbytes) >= 0)
         available = (qint64) nbytes;
+#if defined(__minix)
+    // MINIX: pipes do not support FIONREAD, and with 0 bytes "available" Qt
+    // reads one byte per wakeup; when the child exits, the pipe is drained
+    // with a single read, which loses the rest of its output.  If the pipe
+    // is readable, ask for more than a pipe holds: read() on a pipe returns
+    // what is buffered, so this does not block.
+    else {
+        struct pollfd pfd = { channel->pipe[0], POLLIN, 0 };
+        if (::poll(&pfd, 1, 0) == 1 && (pfd.revents & (POLLIN | POLLHUP)))
+            available = 65536;
+    }
+#endif
 #if defined (QPROCESS_DEBUG)
     qDebug("QProcessPrivate::bytesAvailableInChannel(%d) == %lld", int(channel - &stdinChannel), available);
 #endif
