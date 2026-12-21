$NetBSD: patch-src_qml_memory_qv4stacklimits.cpp,v 1.3 2023/11/30 20:11:27 adam Exp $

Solaris uses pthread_attr_get_np for stack info.

Minix (Ixolo): pthread_attr_getstack() gives the main thread's stack size
but no address; see the comment (from Ixolo external/qt6).

--- src/qml/memory/qv4stacklimits.cpp.orig
+++ src/qml/memory/qv4stacklimits.cpp
@@ -223,6 +223,37 @@
                                  taskDescription.td_stackSize / 8);
 }
 
+#elif defined(__minix)
+
+// MINIX (NetBSD-derived) reports the stack SIZE correctly through
+// pthread_attr_getstack(), but leaves the region base NULL for the main thread.
+// The generic path would then compute a bogus base/limit and every JS call would
+// throw "Maximum call stack size exceeded".  A thread stack's logical top (its
+// high address, since the stack grows down) is aligned to the stack size, so
+// recover it by rounding the current frame address up to that size -- the current
+// frame is always within [top - size, top], so this yields the true top whether
+// or not pthread reported a base, on the main thread and on worker threads alike.
+StackProperties stackProperties()
+{
+    static_assert(Q_STACK_GROWTH_DIRECTION < 0);
+
+    pthread_t thread = pthread_self();
+    pthread_attr_t sattr;
+    pthread_attr_init(&sattr);
+    pthread_attr_get_np(thread, &sattr);
+    void *base = nullptr;
+    size_t regionSize = 0;
+    pthread_attr_getstack(&sattr, &base, &regionSize);
+    pthread_attr_destroy(&sattr);
+
+    if (regionSize == 0 || (regionSize & (regionSize - 1)) != 0)
+        regionSize = PlatformStackSize; // need a power-of-two size to align to
+
+    const quintptr fp = reinterpret_cast<quintptr>(__builtin_frame_address(0));
+    void *top = reinterpret_cast<void *>((fp + regionSize - 1) & ~(quintptr(regionSize) - 1));
+    return createStackProperties(top, regionSize);
+}
+
 #else
 
 StackProperties stackPropertiesGeneric(qsizetype stackSize = 0)
@@ -231,7 +262,7 @@
 
     pthread_t thread = pthread_self();
     pthread_attr_t sattr;
-#  if defined(PTHREAD_NP_H) || defined(_PTHREAD_NP_H_) || defined(Q_OS_NETBSD)
+#  if defined(PTHREAD_NP_H) || defined(_PTHREAD_NP_H_) || defined(Q_OS_NETBSD) || defined(Q_OS_SOLARIS)
     pthread_attr_init(&sattr);
     pthread_attr_get_np(thread, &sattr);
 #  else
