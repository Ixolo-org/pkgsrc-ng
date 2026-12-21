$NetBSD$

MINIX's <sys/types.h> defines its own bit_t: use another name there.

--- src/utils/bit_reader_utils.h.orig
+++ src/utils/bit_reader_utils.h
@@ -82,6 +82,11 @@
 //   bit_t = natural register type for storing 'value' (which is BITS+8 bits)
 //   range_t = register for 'range' (which is 8bits only)
 
+#if defined(__minix)
+// MINIX's <sys/types.h> has a bit_t of its own (a bitmap bit number).
+#define bit_t webp_bit_t
+#endif
+
 #if (BITS > 24)
 typedef uint64_t bit_t;
 #else
