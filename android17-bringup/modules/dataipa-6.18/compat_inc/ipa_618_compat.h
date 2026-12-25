#ifndef _IPA_618_COMPAT_H
#define _IPA_618_COMPAT_H

#include <linux/version.h>
#include <linux/string.h>
#include <linux/types.h>

#ifndef strlcpy
#define strlcpy strscpy
#endif

#ifndef wakeup_source_remove
#define wakeup_source_remove(ws) do { (void)(ws); } while (0)
#endif

#ifndef IPC_LOG_H
static inline void *ipc_log_context_create(int max_num_pages, const char *modname, uint16_t user_version)
{
	return NULL;
}
static inline int ipc_log_context_destroy(void *ctxt)
{
	return 0;
}
#define ipc_log_string(ctxt, fmt, ...) do {} while (0)
#endif

#endif
