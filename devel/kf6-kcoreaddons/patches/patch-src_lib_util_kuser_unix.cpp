$NetBSD$

Minix (Ixolo): in a BSD passwd name field, '&' stands for the login name,
capitalized (root is "Charlie &"); expand it, as finger(1) does (from
Ixolo's external/kf6).

--- src/lib/util/kuser_unix.cpp.orig
+++ src/lib/util/kuser_unix.cpp
@@ -133,6 +133,16 @@
             uid = p->pw_uid;
             gid = p->pw_gid;
             loginName = QString::fromLocal8Bit(p->pw_name);
+#ifdef __minix
+            // BSD convention, as finger(1) applies it: an '&' in the name
+            // field stands for the login name, capitalized ("Charlie &" for
+            // root is "Charlie Root").
+            if (gecosList[0].contains(QLatin1Char('&')) && !loginName.isEmpty()) {
+                QString capitalized = loginName;
+                capitalized[0] = capitalized[0].toUpper();
+                gecosList[0].replace(QLatin1Char('&'), capitalized);
+            }
+#endif
             properties[KUser::FullName] = QVariant(gecosList[0]);
             properties[KUser::RoomNumber] = QVariant(gecosList[1]);
             properties[KUser::WorkPhone] = QVariant(gecosList[2]);
