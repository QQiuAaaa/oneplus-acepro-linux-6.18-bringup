#ifndef _COMPAT_MINIDUMP_H
#define _COMPAT_MINIDUMP_H
#define MAX_NAME_LENGTH 16
struct md_region { char name[MAX_NAME_LENGTH]; u32 id; u64 virt_addr; u64 phys_addr; u64 size; };
static inline int msm_minidump_add_region(const struct md_region *entry) { return 0; }
static inline int msm_minidump_remove_region(const struct md_region *entry) { return 0; }
static inline bool msm_minidump_enabled(void) { return false; }
#endif
