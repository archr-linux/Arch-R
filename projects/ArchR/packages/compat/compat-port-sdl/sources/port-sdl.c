// SPDX-License-Identifier: GPL-2.0
/* Ports that bring an SDL built without Wayland stop at "wayland not
 * available": the screen belongs to sway, and nothing else would do.
 *
 * SDL 2 and 3 let another SDL take over, even when theirs is inside the
 * program: they open what SDL_DYNAMIC_API (SDL3_DYNAMIC_API) names and hand
 * its SDL_DYNAPI_entry their table of functions. runemu.sh names this library
 * for ports. It gives the system's SDL to those that were told to use Wayland
 * and have no driver for it, and leaves every other port with its own. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <elf.h>
#include <fcntl.h>
#include <limits.h>
#include <link.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef int (*entry_fn)(uint32_t version, void *table, uint32_t size);

#ifndef SDL_BY_NAME
/* An address in this library. Not SDL_DYNAPI_entry's: the port's SDL exports
 * the same name, and the loader gives that one. */
static const char here[] = "port-sdl";
#endif

struct object {
  const void *inside; /* an address in it: what to look for */
  uintptr_t base;
  const char *name; /* "" for the program itself */
  const ElfW(Phdr) *ph;
  int phnum;
};

static int holds(struct dl_phdr_info *info, size_t len, void *data) {
  struct object *o = data;
  (void)len;
  for (int i = 0; i < info->dlpi_phnum; i++) {
    const ElfW(Phdr) *p = &info->dlpi_phdr[i];
    uintptr_t at = info->dlpi_addr + p->p_vaddr;
    if (p->p_type != PT_LOAD || (uintptr_t)o->inside - at >= p->p_memsz) continue;
    o->base = info->dlpi_addr;
    o->name = info->dlpi_name;
    o->ph = info->dlpi_phdr;
    o->phnum = info->dlpi_phnum;
    return 1;
  }
  return 0;
}

/* Is [addr, addr+size) of the object mapped and readable? */
static int mapped(const struct object *o, uintptr_t addr, size_t size) {
  for (int i = 0; i < o->phnum; i++) {
    const ElfW(Phdr) *p = &o->ph[i];
    if (p->p_type == PT_LOAD && (p->p_flags & PF_R) && addr >= p->p_vaddr &&
        size <= p->p_filesz && addr - p->p_vaddr <= p->p_filesz - size) return 1;
  }
  return 0;
}

/* SDL names its Wayland driver so since it has one. The constants are a small
 * part of a big program: its file says where they are. Without that (section
 * headers stripped), everything that cannot be written to is read. */
static int has_wayland(const struct object *o) {
  static const char driver[] = {'S','D','L',' ','W','a','y','l','a','n','d',' ',
                                'v','i','d','e','o',' ','d','r','i','v','e','r'};
  ElfW(Ehdr) eh;
  ElfW(Shdr) sh, names;
  char name[8];
  int seen = 0, found = 0;
  int fd = open(o->name[0] ? o->name : "/proc/self/exe", O_RDONLY | O_CLOEXEC);

  if (fd >= 0 && pread(fd, &eh, sizeof(eh), 0) == sizeof(eh) &&
      !memcmp(eh.e_ident, ELFMAG, SELFMAG) && eh.e_shentsize == sizeof(sh) &&
      pread(fd, &names, sizeof(names), eh.e_shoff + (off_t)eh.e_shstrndx * sizeof(sh)) == sizeof(names)) {
    for (int i = 0; i < eh.e_shnum && !seen; i++) {
      if (pread(fd, &sh, sizeof(sh), eh.e_shoff + (off_t)i * sizeof(sh)) != sizeof(sh)) break;
      if (pread(fd, name, sizeof(name), names.sh_offset + sh.sh_name) != sizeof(name) ||
          memcmp(name, ".rodata", sizeof(name)) || !mapped(o, sh.sh_addr, sh.sh_size)) continue;
      seen = 1;
      found = memmem((const char *)o->base + sh.sh_addr, sh.sh_size, driver, sizeof(driver)) != NULL;
    }
  }
  if (fd >= 0) close(fd);
  if (seen) return found;

  for (int i = 0; i < o->phnum; i++) {
    const ElfW(Phdr) *p = &o->ph[i];
    if (p->p_type == PT_LOAD && (p->p_flags & PF_R) && !(p->p_flags & PF_W) &&
        memmem((const char *)o->base + p->p_vaddr, p->p_filesz, driver, sizeof(driver))) return 1;
  }
  return 0;
}

static int told_wayland(uint32_t version) {
  const char *driver = version == 2 ? getenv("SDL_VIDEO_DRIVER") : NULL;
  if (!driver) driver = getenv("SDL_VIDEODRIVER");
  return driver && !strcmp(driver, "wayland");
}

/* /usr/lib/archr/port-sdl.so takes /usr/lib/libSDL2-2.0.so.0: the same with
 * /usr/lib32, and with /.host/usr in the Debian mode. */
static int system_lib(char *path, size_t room, const char *name) {
#ifdef SDL_BY_NAME
  /* An x86 program: box64 answers some names with the system's SDL. Its usual
   * name gives the port's own file when there is one (BOX64_PREFER_EMULATED,
   * BOX64_EMULATED_LIBS); .so.1 is a name nobody ships. */
  if (!strcmp(name, "libSDL2-2.0.so.0")) name = "libSDL2-2.0.so.1";
  return snprintf(path, room, "%s", name) < (int)room;
#else
  Dl_info me;
  size_t dir;

  if (!dladdr(here, &me) || !me.dli_fname) return 0;
  dir = strlen(me.dli_fname);
  for (int up = 0; up < 2; up++) {
    while (dir && me.dli_fname[dir - 1] != '/') dir--;
    if (!dir) return 0;
    dir--;
  }
  return snprintf(path, room, "%.*s/%s", (int)dir, me.dli_fname, name) < (int)room;
#endif
}

static int system_sdl(uint32_t version, void *table, uint32_t size) {
  char path[PATH_MAX];
  void *lib;
  entry_fn entry;

  if (!system_lib(path, sizeof(path), version == 2 ? "libSDL3.so.0" : "libSDL2-2.0.so.0")) return -1;
  lib = dlopen(path, RTLD_NOW | RTLD_LOCAL);
  entry = lib ? (entry_fn)dlsym(lib, "SDL_DYNAPI_entry") : NULL;
  return entry ? entry(version, table, size) : -1;
}

/* A refusal makes SDL print a warning: a library is given its own functions
 * instead. A program does not export its entry, so there it is the refusal. */
static int own_sdl(const struct object *o, uint32_t version, void *table, uint32_t size) {
  void *lib = dlopen(o->name[0] ? o->name : NULL, RTLD_NOW | RTLD_NOLOAD);
  entry_fn entry = lib ? (entry_fn)dlsym(lib, "SDL_DYNAPI_entry") : NULL;

  if (!entry) return -1;
  struct object from = {.inside = (const void *)entry};
  if (!dl_iterate_phdr(holds, &from) || from.base != o->base || from.ph != o->ph) return -1;
  return entry(version, table, size);
}

__attribute__((visibility("default")))
int SDL_DYNAPI_entry(uint32_t version, void *table, uint32_t size) {
  struct object port = {.inside = table};

  if ((version != 1 && version != 2) || !dl_iterate_phdr(holds, &port)) return -1;
  if (told_wayland(version) && !has_wayland(&port) && system_sdl(version, table, size) == 0) return 0;
  return own_sdl(&port, version, table, size);
}
