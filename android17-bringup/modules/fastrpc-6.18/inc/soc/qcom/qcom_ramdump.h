#ifndef _COMPAT_QCOM_RAMDUMP_H
#define _COMPAT_QCOM_RAMDUMP_H
#include <soc/qcom/ramdump.h>
struct qcom_dump_segment {
	struct list_head node;
	dma_addr_t da;
	void *va;
	size_t size;
};
static inline bool dump_enabled(void) { return false; }
static inline int qcom_elf_dump(struct list_head *segs, struct device *dev, unsigned char class) { return 0; }
#endif
