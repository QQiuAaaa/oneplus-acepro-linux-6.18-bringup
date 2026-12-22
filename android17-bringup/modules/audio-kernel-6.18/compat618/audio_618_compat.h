#ifndef _AUDIO_618_COMPAT_H
#define _AUDIO_618_COMPAT_H
#include <linux/version.h>
#include <linux/string.h>
#ifndef strlcpy
#define strlcpy strscpy
#endif
struct soc_multi_mixer_control {
	int min, max, platform_max, count;
	unsigned int reg, rreg, shift, rshift, invert;
};
#endif
