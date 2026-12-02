$NetBSD$

Prefer <util.h> over <libutil.h> on Minix/NetBSD where <util.h> declares openpty/forkpty/login_tty.

--- Modules/posixmodule.c.orig	2026-08-05 12:25:43.000000000 +0000
+++ Modules/posixmodule.c
@@ -8767,10 +8767,10 @@
 #if defined(HAVE_OPENPTY) || defined(HAVE_FORKPTY) || defined(HAVE_LOGIN_TTY) || defined(HAVE_DEV_PTMX)
 #ifdef HAVE_PTY_H
 #include <pty.h>
-#elif defined(HAVE_LIBUTIL_H)
-#include <libutil.h>
 #elif defined(HAVE_UTIL_H)
 #include <util.h>
+#elif defined(HAVE_LIBUTIL_H)
+#include <libutil.h>
 #endif /* HAVE_PTY_H */
 #ifdef HAVE_UTMP_H
 #include <utmp.h>
