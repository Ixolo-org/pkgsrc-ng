$NetBSD$

Filter getifaddrs entries identically to NetBSD on MINIX 3 / Ixolo.

--- src/unix/bsd-ifaddrs.c.orig
+++ src/unix/bsd-ifaddrs.c
@@ -57,7 +57,7 @@
    */
   if (ent->ifa_addr->sa_family == AF_LINK)
     return 1;
-#elif defined(__NetBSD__) || defined(__OpenBSD__)
+#elif defined(__NetBSD__) || defined(__OpenBSD__) || defined(__minix)
   if (ent->ifa_addr->sa_family != PF_INET &&
       ent->ifa_addr->sa_family != PF_INET6)
     return 1;
