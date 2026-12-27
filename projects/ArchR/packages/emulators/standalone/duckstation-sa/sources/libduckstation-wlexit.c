// SPDX-License-Identifier: GPL-2.0
// Copyright (C) 2026-present ArchR (https://github.com/archr-linux/Arch-R)
//
// Ends the EGL display on a Wayland connection before the connection closes.
//
// DuckStation's OpenGL renderer destroys its EGL surface and context but
// leaves its EGLDisplay initialized. On the way out Qt disconnects the
// wl_display, and only then, from its library destructor at exit(), libmali
// runs eglTerminate on that display: it destroys its Wayland proxies on a
// connection already freed and segfaults in wl_proxy_destroy (NULL object
// map), so every game closed with the OpenGL renderer ended in SIGABRT.
//
// Preloaded by start_duckstation.sh, this takes wl_display_disconnect: the
// EGL display made on that connection is terminated first, while the
// connection is alive, and libmali's destructor finds nothing left to do.
// Without libEGL in the process it does nothing but the disconnect.

#define _GNU_SOURCE
#include <dlfcn.h>
#include <stddef.h>
#include <stdint.h>

struct wl_display;

typedef void *EGLDisplay;
typedef unsigned int EGLBoolean;
typedef unsigned int EGLenum;
typedef intptr_t EGLAttrib;
typedef int32_t EGLint;

#define EGL_NO_DISPLAY ((EGLDisplay)0)
#define EGL_PLATFORM_WAYLAND_KHR 0x31D8

static void terminate_egl_on(struct wl_display *display)
{
  // Only an EGL the process already loaded: never pull one in.
  void *egl = dlopen("libEGL.so.1", RTLD_LAZY | RTLD_NOLOAD);
  if (!egl)
    return;

  EGLDisplay (*get_platform)(EGLenum, void *, const EGLAttrib *) =
      (EGLDisplay (*)(EGLenum, void *, const EGLAttrib *))dlsym(egl, "eglGetPlatformDisplay");
  EGLDisplay (*get_platform_ext)(EGLenum, void *, const EGLint *) =
      (EGLDisplay (*)(EGLenum, void *, const EGLint *))dlsym(egl, "eglGetPlatformDisplayEXT");
  EGLBoolean (*terminate)(EGLDisplay) =
      (EGLBoolean (*)(EGLDisplay))dlsym(egl, "eglTerminate");

  if (terminate) {
    EGLDisplay dpy = EGL_NO_DISPLAY;
    if (get_platform)
      dpy = get_platform(EGL_PLATFORM_WAYLAND_KHR, display, NULL);
    if (dpy == EGL_NO_DISPLAY && get_platform_ext)
      dpy = get_platform_ext(EGL_PLATFORM_WAYLAND_KHR, display, NULL);
    // Terminating a display that was never initialized is a no-op.
    if (dpy != EGL_NO_DISPLAY)
      terminate(dpy);
  }
  dlclose(egl);
}

void wl_display_disconnect(struct wl_display *display)
{
  static void (*real_disconnect)(struct wl_display *);
  if (!real_disconnect)
    real_disconnect = (void (*)(struct wl_display *))dlsym(RTLD_NEXT, "wl_display_disconnect");

  if (display)
    terminate_egl_on(display);
  if (real_disconnect)
    real_disconnect(display);
}
