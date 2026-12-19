$NetBSD$

MINIX: a 1 MiB default thread stack.  With 292 KiB, opening the privilege
tables at startup could overrun it.

--- include/my_pthread.h.orig
+++ include/my_pthread.h
@@ -687,6 +687,13 @@
   Let us add some safety margin.
 */
 #  define DEFAULT_THREAD_STACK	(11L<<20)
+# elif defined(__minix)
+/*
+  On MINIX, opening the privilege tables at startup has been seen to need
+  more than 292 KiB ("Thread stack overrun: 220400 bytes used of a 299008
+  byte stack, and 81920 bytes needed").
+*/
+#  define DEFAULT_THREAD_STACK	(1L<<20)
 # else
 #  define DEFAULT_THREAD_STACK	(292*1024L) /* 299008 */
 # endif
