$NetBSD$

Minix (Ixolo): include <stddef.h> explicitly; glibc only gets it
through <assert.h> (from Ixolo external/qt6, 02).

--- src/corelib/global/qtypes.h.orig
+++ src/corelib/global/qtypes.h
@@ -24,6 +24,14 @@
 #  include <type_traits>
 #else
 #  include <assert.h>
+/*
+ * In C mode this header goes on to typedef qptrdiff/qsizetype from ptrdiff_t
+ * and quintptr from size_t, but nothing above actually declares them: it works
+ * on glibc only because <assert.h> happens to drag in <stddef.h>.  MINIX's does
+ * not, so ask for what we use.  <stdint.h> likewise, for the intN_t below.
+ */
+#  include <stddef.h>
+#  include <stdint.h>
 #endif
 
 #if 0
