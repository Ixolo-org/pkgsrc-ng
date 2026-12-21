$NetBSD: patch-src_network_kernel_qnetworkinterface__unix.cpp,v 1.1 2024/04/27 11:49:40 adam Exp $

On NetBSD, ifr_ifindex is aliased to ifr_index, so avoid redundant definition.

Minix (Ixolo): like NetBSD, ifr_ifindex is an alias of ifr_index.

--- src/network/kernel/qnetworkinterface_unix.cpp.orig
+++ src/network/kernel/qnetworkinterface_unix.cpp
@@ -61,11 +61,15 @@
     return req.ifr_index;
 }
 
+// NetBSD and MINIX define ifr_ifindex as an alias of ifr_index, which would
+// make this overload a redefinition of the one above.
+#if !defined(__NetBSD__) && !defined(__minix)
 template <typename Req> [[maybe_unused]]
 static auto &ifreq_index(Req &req, std::enable_if_t<sizeof(std::declval<Req>().ifr_ifindex) != 0, int> = 0)
 {
     return req.ifr_ifindex;
 }
+#endif
 
 uint QNetworkInterfaceManager::interfaceIndexFromName(const QString &name)
 {
