$NetBSD$

MINIX 3 / Ixolo uses NetBSD's struct _locale layout in <locale.h>.

--- lib/getlocalename_l-unsafe.c.orig	2026-02-28 19:53:40.000000000 +0000
+++ lib/getlocalename_l-unsafe.c
@@ -497,7 +497,7 @@ getlocalename_l_unsafe (int category, lo
         }
       const char *name = querylocale (mask, locale);
       return (struct string_with_storage) { name, STORAGE_OBJECT };
-#elif defined __NetBSD__
+#elif defined __NetBSD__ || defined __minix
       /* NetBSD >= 7.0 */
       #define _LOCALENAME_LEN_MAX 33
       struct _locale {
