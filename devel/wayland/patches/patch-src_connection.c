$NetBSD$

Minix: make the Wayland socket non-blocking; see the comment.

--- src/connection.c.orig
+++ src/connection.c
@@ -327,6 +327,21 @@
 
 	wl_connection_set_max_buffer_size(connection, max_buffer_size);
 
+#ifdef __minix
+	/*
+	 * Minix: accept(2) and socket(2) leave the socket blocking, and its
+	 * UNIX-domain socket buffers are small (32 KiB), so a full buffer
+	 * would block wl_connection_flush() instead of returning the EAGAIN
+	 * its callers handle.
+	 */
+	{
+		int flags = fcntl(fd, F_GETFL);
+
+		if (flags != -1)
+			fcntl(fd, F_SETFL, flags | O_NONBLOCK);
+	}
+#endif
+
 	connection->fd = fd;
 
 	return connection;
