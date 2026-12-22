#ifndef _COMPAT_MSM_ION_H
#define _COMPAT_MSM_ION_H
#include <linux/dma-buf.h>
#include <linux/dma-heap.h>
#define ION_FLAG_CACHED 1
#define ION_FLAG_SECURE (1 << 31)
#define ION_FLAG_CP_CAMERA (1 << 18)
#define ION_FLAG_CP_CAMERA_PREVIEW (1 << 20)
#define ION_FLAG_CP_CDSP (1 << 29)
#define ION_HEAP(bit) (1 << (bit))
#define ION_SYSTEM_HEAP_ID 25
#define ION_SECURE_CARVEOUT_HEAP_ID 15
#define ION_QSECOM_HEAP_ID 7
#endif
