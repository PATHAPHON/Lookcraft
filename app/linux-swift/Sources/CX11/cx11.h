#ifndef CX11_SHIM_H
#define CX11_SHIM_H

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/scrnsaver.h>
#include <stdint.h>
#include <stdlib.h>

static inline uint64_t lc_x11_idle_seconds(void) {
    Display *dpy = XOpenDisplay(NULL);
    if (!dpy) return 0;
    XScreenSaverInfo *info = XScreenSaverAllocInfo();
    if (!info) {
        XCloseDisplay(dpy);
        return 0;
    }
    uint64_t secs = 0;
    if (XScreenSaverQueryInfo(dpy, DefaultRootWindow(dpy), info)) {
        secs = (uint64_t)(info->idle / 1000UL);
    }
    XFree(info);
    XCloseDisplay(dpy);
    return secs;
}

#endif
