$NetBSD: patch-src_wayland-os.c,v 1.4 2022/08/04 15:21:26 nia Exp $

Support for NetBSD and Minix: peer credentials of a UNIX-domain socket.

--- src/wayland-os.c.orig
+++ src/wayland-os.c
@@ -106,6 +106,43 @@
 #endif
 	return 0;
 }
+#elif defined(__minix)
+/*
+ * Minix has no SO_PEERCRED or LOCAL_CREDS, but its UNIX-domain sockets
+ * implement LOCAL_PEEREID, which also gives the peer's pid.
+ */
+int
+wl_os_socket_peercred(int sockfd, uid_t *uid, gid_t *gid, pid_t *pid)
+{
+	socklen_t len;
+	struct unpcbid ucred;
+
+	len = sizeof(ucred);
+	if (getsockopt(sockfd, 0, LOCAL_PEEREID, &ucred, &len) < 0)
+		return -1;
+	*uid = ucred.unp_euid;
+	*gid = ucred.unp_egid;
+	*pid = ucred.unp_pid;
+	return 0;
+}
+#elif defined(__NetBSD__)
+#ifndef SOL_LOCAL
+#define SOL_LOCAL (0)
+#endif
+int
+wl_os_socket_peercred(int sockfd, uid_t *uid, gid_t *gid, pid_t *pid)
+{
+	socklen_t len;
+	struct sockcred ucred;
+
+	len = sizeof(ucred);
+	if (getsockopt(sockfd, SOL_LOCAL, LOCAL_CREDS, &ucred, &len) < 0)
+		return -1;
+	*uid = ucred.sc_uid;
+	*gid = ucred.sc_gid;
+	*pid = 0;
+	return 0;
+}
 #elif defined(SO_PEERCRED)
 int
 wl_os_socket_peercred(int sockfd, uid_t *uid, gid_t *gid, pid_t *pid)
