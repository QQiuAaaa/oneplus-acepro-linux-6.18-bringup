#ifndef _COMPAT_CLK_QCOM_H
#define _COMPAT_CLK_QCOM_H
#include <linux/clk.h>
enum clk_reset_action { CLK_RESET_DEASSERT = 0, CLK_RESET_ASSERT = 1 };
#define CLKFLAG_NO_RATE_CACHE 0x1
#define CLKFLAG_RETAIN_PERIPH 0x2
#define CLKFLAG_NORETAIN_PERIPH 0x4
#define CLKFLAG_RETAIN_MEM 0x8
#define CLKFLAG_NORETAIN_MEM 0x10
static inline int qcom_clk_set_flags(struct clk *clk, unsigned long flags) { return 0; }
static inline int qcom_clk_reset(struct clk *clk, enum clk_reset_action action) { return 0; }
static inline void qcom_clk_dump(struct clk *clk, void *regulator, bool calltrace) {}
#endif
