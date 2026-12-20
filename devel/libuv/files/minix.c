/* Copyright libuv project contributors. All rights reserved.
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to
 * deal in the Software without restriction, including without limitation the
 * rights to use, copy, modify, merge, publish, distribute, sublicense, and/or
 * sell copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in
 * all copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 * FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS
 * IN THE SOFTWARE.
 */

#include "uv.h"
#include "internal.h"

#include <dlfcn.h>
#include <errno.h>
#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/exec_elf.h>
#include <time.h>
#include <unistd.h>

int uv_exepath(char* buffer, size_t* size) {
  char resolved[PATH_MAX];
#ifdef _LP64
  const Aux64Info* aux;
#else
  const Aux32Info* aux;
#endif
  const char* execname = NULL;
  const char* path;
  size_t len;
  ssize_t n;

  if (buffer == NULL || size == NULL || *size == 0)
    return UV_EINVAL;

#ifdef _LP64
  aux = (const Aux64Info*)_dlauxinfo();
#else
  aux = (const Aux32Info*)_dlauxinfo();
#endif
  if (aux != NULL) {
    for (; aux->a_type != AT_NULL; aux++) {
      if (aux->a_type == AT_SUN_EXECNAME && aux->a_v != 0) {
        execname = (const char*)(uintptr_t)aux->a_v;
        break;
      }
    }
  }

  if (execname != NULL && execname[0] != '\0') {
    path = realpath(execname, resolved);
    if (path == NULL)
      path = execname;
    len = strlen(path);
    if (len >= *size)
      len = *size - 1;
    memcpy(buffer, path, len);
    buffer[len] = '\0';
    *size = len;
    return 0;
  }

  n = (ssize_t)(*size - 1);
  if (n > 0)
    n = readlink("/proc/self/exe", buffer, (size_t)n);

  if (n == -1)
    return UV__ERR(errno);

  buffer[n] = '\0';
  *size = (size_t)n;
  return 0;
}

int uv_resident_set_memory(size_t* rss) {
  if (rss != NULL)
    *rss = 0;
  return UV_ENOSYS;
}

uint64_t uv_get_free_memory(void) {
#ifdef _SC_AVPHYS_PAGES
  long pages = sysconf(_SC_AVPHYS_PAGES);
  long psize = sysconf(_SC_PAGESIZE);
  if (pages > 0 && psize > 0)
    return (uint64_t)pages * (uint64_t)psize;
#endif
  return 0;
}

uint64_t uv_get_total_memory(void) {
#ifdef _SC_PHYS_PAGES
  long pages = sysconf(_SC_PHYS_PAGES);
  long psize = sysconf(_SC_PAGESIZE);
  if (pages > 0 && psize > 0)
    return (uint64_t)pages * (uint64_t)psize;
#endif
  return 0;
}

uint64_t uv_get_constrained_memory(void) {
  return uv__get_rlimit_max_memory();
}

uint64_t uv_get_available_memory(void) {
  return uv_get_free_memory();
}

int uv_uptime(double* uptime) {
  struct timespec ts;

  if (uptime == NULL)
    return UV_EINVAL;
  if (clock_gettime(CLOCK_MONOTONIC, &ts) == 0) {
    *uptime = (double)ts.tv_sec + (double)ts.tv_nsec * 1e-9;
    return 0;
  }
  return UV__ERR(errno);
}

void uv_loadavg(double avg[3]) {
  avg[0] = avg[1] = avg[2] = 0.0;
  (void)getloadavg(avg, 3);
}

int uv_cpu_info(uv_cpu_info_t** cpu_infos, int* count) {
  uv_cpu_info_t* info;
  long ncpu = 1;
  long i;

#ifdef _SC_NPROCESSORS_ONLN
  ncpu = sysconf(_SC_NPROCESSORS_ONLN);
  if (ncpu < 1)
    ncpu = 1;
#endif

  info = uv__calloc((size_t)ncpu, sizeof(*info));
  if (info == NULL)
    return UV_ENOMEM;

  for (i = 0; i < ncpu; i++) {
    info[i].model = uv__strdup("unknown");
    if (info[i].model == NULL) {
      uv_free_cpu_info(info, (int)i);
      return UV_ENOMEM;
    }
  }

  *cpu_infos = info;
  *count = (int)ncpu;
  return 0;
}
