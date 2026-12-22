#ifndef _COMPAT_IPC_LOGGING_H
#define _COMPAT_IPC_LOGGING_H
static inline void *ipc_log_context_create(int max_num_pages, const char *modname, uint16_t user_version) { return NULL; }
static inline void ipc_log_context_destroy(void *ctxt) {}
#define ipc_log_string(ilctxt, fmt, ...) do {} while (0)
#endif
