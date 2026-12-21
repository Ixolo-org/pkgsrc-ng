$NetBSD$

Accept zone files with a "big bang" transition, as Minix (Ixolo) has
(from Ixolo external/qt6, 16).

--- src/corelib/time/qtimezoneprivate_tz.cpp.orig
+++ src/corelib/time/qtimezoneprivate_tz.cpp
@@ -906,6 +906,15 @@
         QTzTransitionRule rule;
         const QTzType tz_type = typeList.at(tz_tran.tz_typeind);
 
+        // MINIX: older zic (and current zic -b fat) starts each zone with a
+        // transition at the "big bang", -2**59 s, which is out of range in
+        // milliseconds.  Such a transition predates anything a QDateTime can
+        // represent, where the zone's initial rule applies anyway, so skip it
+        // rather than discard the whole zone below.
+        qint64 atMSecs;
+        if (tz_tran.tz_time < 0 && qMulOverflow<1000>(tz_tran.tz_time, &atMSecs))
+            continue;
+
         // Calculate the associated Rule
         if (!tz_type.tz_isdst) {
             utcOffset = tz_type.tz_gmtoff;
