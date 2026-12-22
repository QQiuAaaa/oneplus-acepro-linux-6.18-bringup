#ifndef _COMPAT_QTI_REGMAP_DEBUGFS_H
#define _COMPAT_QTI_REGMAP_DEBUGFS_H
#include <linux/regmap.h>
static inline int devm_regmap_qti_debugfs_register(struct device *dev, struct regmap *map) { return 0; }
static inline void devm_regmap_qti_debugfs_unregister(struct device *dev, struct regmap *map) {}
#endif
