$NetBSD$

Minix (Ixolo) libm has no llroundl().

--- bench/bench.c.orig
+++ bench/bench.c
@@ -11,6 +11,11 @@
 #include <math.h>
 
 #include "bench.h"
+
+#if defined(__minix)
+/* MINIX libm has llround() but no long double llroundl(). */
+#define llroundl(x) llround((double)(x))
+#endif
 #include "../src/utils.h"
 
 #ifndef _WIN32
