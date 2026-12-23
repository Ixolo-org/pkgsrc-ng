# pkgsrc smoke test for the NetBSD 11 userland resync

Ixolo is bringing its libc, headers and dynamic linker up to NetBSD 11, one
batch per PR (see `docs/netbsd-sync/README.md` in Ixolo-org/ixolo). Before a
batch merges, these four packages must cross-build against the batch's
destdir:

    shells/bash  www/curl  lang/python313  devel/git-base

The scripts here run that test from a fresh bootstrap and compare it with the
previous batch, so that changes in configure results show up before the
batch merges. The packages they build are test builds: never publish them.

## Run a batch

```sh
TOOLDIR=/path/to/ixolo/tooldir \
  sh minix/nbsync-smoke/run-smoke.sh nbNN /path/to/ixolo/destdir.amd64 \
    shells/bash www/curl lang/python313 devel/git-base
```

- `nbNN` is a label for the run, one per batch. It must be new: the host
  tools under a label have its paths compiled in (libtool's sysroot search
  path, the pkgdb). The script refuses a label whose host tools refer to
  another one. Never copy them between labels.
- Everything goes under `$SMOKE_TOP`, by default `../pkgsrc-smoke-nb` next to
  the pkgsrc tree:
  - `<label>/`: bootstrap, host tools, an isolated copy of the sysroot, and
    the packages;
  - `logs/<label>.<pkg>.log`: one log per package;
  - `logs/<label>.results`: PASS or FAIL per package.
  The destdir you give is only read.
- About 50 minutes on a recent laptop, with about 2 GB of disk. Keep the
  package order above: the comparison is clean only between runs that build
  the same packages in the same order.
- The work directories are removed between packages. The `config.log` files
  of a failed build are kept in `logs/`.

## Compare with the previous batch

```sh
sh minix/nbsync-smoke/compare-smoke.sh nbPREV nbNN [symbol...]
```

It prints:
- the results side by side;
- warning and implicit-declaration counts per package;
- the configure results that changed;
- the changed gnulib `HAVE_*`, `REPLACE_*` and `*_DEFINES_*` substitutions;
- the diff of python313's `pyconfig.h`;
- which logs mention each symbol given, such as the names a batch adds or
  removes.

What to look at:

- **New implicit declarations:** a header lost a prototype, or hides it
  behind a feature macro.
- **A configure result that flipped:** expected when the batch adds the
  function, and a regression otherwise.
- **gnulib starting or stopping a replacement:** for example, batch 03 made
  `REPLACE_QSORT_R` 0, and batch 04 made gnulib take `TIME_UTC` from
  `<time.h>`.
- **A FAIL:** it is a batch regression only if the same package passed in
  the previous label. A failure on `USE_TOOLS+=x:run` ("not supported in
  cross-compilation") is a pkgsrc packaging issue, not a libc one.

## Results so far

| label | batch | libc | result | notable |
|---|---|---|---|---|
| nb03 | 03 stdlib | 12.199 | 4/4 pass | python finds `qsort_r`; gnulib `REPLACE_QSORT_R=0` |
| nb04 | 04 gen | 12.200 | 4/4 pass | gnulib takes `TIME_UTC` from `<time.h>`; no `LOG_MAKEPRI` users; 0 implicit declarations |

## When a cross build is not enough

A batch that changes an ABI (struct layouts in `sys/`, the dynamic linker)
also needs the binaries run on Ixolo: see `minix/qemu-test/`.

## Pitfalls

- Check that `usr/lib/libc.so.12` in the destdir points at the minor the batch
  announces. An older `libc.so.12.*` may still be next to it.
- To wait for a run, watch for `=== done` in the driver output, not process
  names. A `pgrep -f`/`pkill -f` pattern that also appears in your own command
  line matches itself.
