$NetBSD$

MINIX cannot reserve the 8 TiB of address space that innodb_buffer_pool_size_max
defaults to on 64-bit systems ("Cannot map innodb_buffer_pool_size_max"): default
it to the initial innodb_buffer_pool_size, as on 32-bit systems and AIX.

--- storage/innobase/include/buf0buf.h.orig
+++ storage/innobase/include/buf0buf.h
@@ -1159,7 +1159,7 @@
   /** The minimum allowed innodb_buffer_pool_size in garbage_collect() */
   size_t size_in_bytes_auto_min;
 #endif
-#if SIZEOF_SIZE_T < 8 || defined _AIX || defined HAVE_valgrind
+#if SIZEOF_SIZE_T < 8 || defined _AIX || defined HAVE_valgrind || defined __minix
   /* In constrained environments, innodb_buffer_pool_size_max
    will default to the initial innodb_buffer_pool_size, that is,
    by default, it will not be possible to increase innodb_buffer_pool_size.
