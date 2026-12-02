$NetBSD$

Minix 3 / Ixolo uses NetBSD 3-arg pthread_setname_np().

--- src/unix/thread.c.orig
+++ src/unix/thread.c
@@ -909,7 +909,7 @@
     return UV__ERR(errno);
   return 0;
 }
-#elif defined(__NetBSD__)
+#elif defined(__NetBSD__) || defined(__minix)
 int uv__thread_setname(const char* name) {
   char namebuf[UV_PTHREAD_MAX_NAMELEN_NP];
   strncpy(namebuf, name, sizeof(namebuf) - 1);
