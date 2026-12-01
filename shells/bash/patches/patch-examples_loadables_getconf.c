$NetBSD$

Minix/Ixolo declares confstr(3) in <unistd.h> without implementing it in libc;
drop static linkage on the fallback definition to avoid conflicting linkage.

--- examples/loadables/getconf.c.orig	2024-03-04 16:40:10.000000000 +0000
+++ examples/loadables/getconf.c
@@ -946,7 +946,10 @@ static int getconf_internal (const struc
 #ifndef HAVE_CONFSTR
 /* If we don't have confstr, this will only support `getconf PATH'. */
 
-static size_t
+#ifndef __minix
+static
+#endif
+size_t
 confstr (int name, char *buf, size_t len)
 {
   char *p;
