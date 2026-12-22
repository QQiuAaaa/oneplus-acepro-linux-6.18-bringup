#ifndef _VIDC_618_COMPAT_H
#define _VIDC_618_COMPAT_H
#include <linux/iosys-map.h>
#include <linux/string.h>
#define dma_buf_map iosys_map
#define dma_buf_map_set_vaddr iosys_map_set_vaddr
#define dma_buf_map_clear iosys_map_clear
#define dma_buf_map_is_null iosys_map_is_null
#ifndef strlcpy
#define strlcpy strscpy
#endif
#endif
