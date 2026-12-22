#ifndef _COMPAT_KERNEL_FB_H
#define _COMPAT_KERNEL_FB_H
#include <linux/types.h>
#define FB_SENSOR 0
static inline int oplus_kevent_fb(int fb_id, const char *event_id, unsigned char *payload) { return 0; }
#endif
