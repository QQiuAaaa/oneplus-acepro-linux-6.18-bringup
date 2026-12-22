#ifndef _COMPAT_RAMDUMP_H
#define _COMPAT_RAMDUMP_H
struct ramdump_segment { unsigned long address; unsigned long size; void *v_address; };
static inline void *create_ramdump_device(const char *dev_name, struct device *parent) { return NULL; }
static inline void destroy_ramdump_device(void *dev) {}
static inline int do_ramdump(void *handle, struct ramdump_segment *segments, int nsegments) { return 0; }
static inline int do_elf_ramdump(void *handle, struct ramdump_segment *segments, int nsegments) { return 0; }
#endif
