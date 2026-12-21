$NetBSD$

Prefer the library in the directory pkg-config names (MIT krb5) over a
libgssapi elsewhere that does not match its headers (MINIX/NetBSD base
Heimdal in /usr/lib).

--- cmake/FindGSSAPI.cmake.orig
+++ cmake/FindGSSAPI.cmake
@@ -30,6 +30,7 @@
 find_library(GSSAPI_LIBRARIES
              NAMES
              ${gssapi_library_names}
+             NAMES_PER_DIR
              HINTS ${PC_GSSAPI_LIBDIR}
 )
 
