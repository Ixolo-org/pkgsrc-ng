#!/usr/bin/env python3
"""Check a directory of pkgsrc binary packages before publishing it.

  minix/check-packages.py --sysroot DIR [--pkg-admin PATH] PKGDIR

For every .tgz in PKGDIR (normally .../All):
  - the archive reads and has +CONTENTS, +COMMENT, +DESC, +BUILD_INFO;
  - every file in +CONTENTS is in the archive, with the MD5 it records;
  - pkg_summary(.gz) lists exactly these packages, with the right FILE_SIZE;
  - every @pkgdep is satisfied by a package of the set (needs pkg_admin;
    otherwise by name only);
  - every REQUIRES library is provided by the set or by the base system
    (--sysroot, the destdir the set was built against);
  - ELF files are x86-64;
  - no installed file contains a build path (/home/, work.cross, ...):
    reported as a warning, since documentation often quotes such paths.
Exit status 1 if anything fails.
"""
import argparse
import gzip
import hashlib
import os
import re
import subprocess
import sys
import tarfile

LEAKS = [rb"/home/", rb"work\.cross", rb"host-pkg", rb"destdir\.amd64"]
LEAK_RE = re.compile(b"|".join(LEAKS))
META = ("+CONTENTS", "+COMMENT", "+DESC", "+BUILD_INFO")

errors = []
warnings = []


def err(pkg, msg):
    errors.append(f"{pkg}: {msg}")


def parse_summary(pkgdir):
    path = os.path.join(pkgdir, "pkg_summary.gz")
    if not os.path.exists(path):
        errors.append("pkg_summary.gz is missing")
        return {}
    entries, cur = {}, {}
    with gzip.open(path, "rt", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line:
                if cur:
                    entries[cur["FILE_NAME"][0]] = cur
                cur = {}
                continue
            k, _, v = line.partition("=")
            cur.setdefault(k, []).append(v)
    if cur:
        entries[cur["FILE_NAME"][0]] = cur
    return entries


def pmatch(pkg_admin, pattern, name):
    if pkg_admin:
        return subprocess.run([pkg_admin, "pmatch", pattern, name],
                              capture_output=True).returncode == 0
    base = re.split(r"[<>=\[{*-]", pattern, 1)[0]
    return name.rsplit("-", 1)[0] == base


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pkgdir")
    ap.add_argument("--sysroot", required=True,
                    help="the base destdir the set was built against")
    ap.add_argument("--pkg-admin", default=None)
    a = ap.parse_args()

    tgzs = sorted(f for f in os.listdir(a.pkgdir) if f.endswith(".tgz"))
    summary = parse_summary(a.pkgdir)

    # Summary against the files on disk.
    for f in tgzs:
        if f not in summary:
            err(f, "not in pkg_summary")
        elif int(summary[f]["FILE_SIZE"][0]) != os.path.getsize(
                os.path.join(a.pkgdir, f)):
            err(f, "FILE_SIZE in pkg_summary does not match the file")
    for f in summary:
        if f not in tgzs:
            err(f, "in pkg_summary but not on disk")

    names, deps, provides, requires = {}, {}, set(), {}
    for f in tgzs:
        path = os.path.join(a.pkgdir, f)
        try:
            tf = tarfile.open(path, "r:gz")
            members = {m.name: m for m in tf.getmembers()}
        except Exception as e:  # noqa: BLE001
            err(f, f"archive does not read: {e}")
            continue
        for m in META:
            if m not in members:
                err(f, f"{m} missing")
        if "+CONTENTS" not in members:
            continue
        contents = tf.extractfile("+CONTENTS").read().decode(
            "utf-8", "replace").splitlines()
        name, prefix, last, listed = None, "/usr/pkg", None, {}
        deps[f] = []
        for line in contents:
            if line.startswith("@name "):
                name = line[6:]
            elif line.startswith("@cwd "):
                prefix = line[5:]
            elif line.startswith("@pkgdep "):
                deps[f].append(line[8:])
            elif line.startswith("@comment MD5:") and last:
                listed[last] = line[13:]
            elif not line.startswith("@"):
                last = line
                listed.setdefault(line, None)
        if prefix != "/usr/pkg":
            err(f, f"@cwd is {prefix}, not /usr/pkg")
        if name is None or name + ".tgz" != f:
            err(f, f"@name {name} does not match the file name")
        names[f] = name
        for p, md5 in listed.items():
            m = members.get(p)
            if m is None:
                err(f, f"{p} listed in +CONTENTS but not in the archive")
                continue
            if not m.isfile():
                continue
            data = tf.extractfile(m).read()
            if md5 and hashlib.md5(data).hexdigest() != md5:
                err(f, f"{p}: MD5 does not match +CONTENTS")
            # +BUILD_INFO records the build flags: build paths are expected.
            hit = None if p.startswith("+") else LEAK_RE.search(data)
            if hit:
                ctx = data[max(0, hit.start() - 30):hit.end() + 40]
                ctx = re.sub(rb"[^\x20-\x7e]", b".", ctx).decode()
                warnings.append(f"{f}: {p}: build path: ...{ctx}...")
            if data[:4] == b"\x7fELF" and data[18:20] != b"\x3e\x00":
                err(f, f"{p}: ELF but not x86-64")
            provides.add(os.path.join(prefix, p))
        extra = [n for n, m in members.items()
                 if m.isfile() and not n.startswith("+") and n not in listed]
        for n in extra:
            err(f, f"{n} in the archive but not in +CONTENTS")
        s = summary.get(f, {})
        requires[f] = s.get("REQUIRES", [])
        for p in s.get("PROVIDES", []):
            provides.add(p)

    # Dependencies inside the set.
    allnames = list(names.values())
    for f, pats in deps.items():
        for pat in pats:
            if not any(pmatch(a.pkg_admin, pat, n) for n in allnames):
                err(f, f"dependency {pat} not satisfied by the set")

    # Shared libraries: from the set or from the base system.
    for f, reqs in requires.items():
        for r in reqs:
            if r in provides:
                continue
            if os.path.exists(a.sysroot + r):
                continue
            err(f, f"requires {r}: neither in the set nor in {a.sysroot}")

    print(f"{len(tgzs)} packages checked in {a.pkgdir}")
    for w in warnings:
        print("WARN", w)
    for e in errors:
        print("FAIL", e)
    print(f"{len(errors)} failures, {len(warnings)} warnings")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
