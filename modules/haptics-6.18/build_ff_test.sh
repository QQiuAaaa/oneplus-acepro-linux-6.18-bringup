#!/usr/bin/env bash
set -euo pipefail
NDK_CC=/opt/ndk/android-ndk-r23b/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android31-clang
cat > /dev/shm/ff_vib_test.c <<'EOF'
#include <stdio.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include <linux/input.h>

int main(int argc, char **argv) {
    const char *dev = argc > 1 ? argv[1] : "/dev/input/event1";
    int fd = open(dev, O_RDWR);
    if (fd < 0) { perror("open"); return 1; }
    struct ff_effect eff;
    memset(&eff, 0, sizeof(eff));
    eff.type = FF_CONSTANT;
    eff.id = -1;
    eff.u.constant.level = 0x7fff;
    eff.replay.length = 300;
    eff.replay.delay = 0;
    if (ioctl(fd, EVIOCSFF, &eff) < 0) { perror("EVIOCSFF"); return 1; }
    struct input_event play = { .type = EV_FF, .code = eff.id, .value = 1 };
    if (write(fd, &play, sizeof(play)) != sizeof(play)) { perror("write play"); return 1; }
    printf("VIBRATING 300ms on %s (effect id=%d)...\n", dev, eff.id);
    usleep(350000);
    struct input_event stop = { .type = EV_FF, .code = eff.id, .value = 0 };
    write(fd, &stop, sizeof(stop));
    ioctl(fd, EVIOCRMFF, eff.id);
    close(fd);
    printf("VIBRATE_DONE\n");
    return 0;
}
EOF
"$NDK_CC" -O2 -static /dev/shm/ff_vib_test.c -o /mnt/c/op618_work/display_66align_20261213/ff_vib_test
rm -f /dev/shm/ff_vib_test.c
ls -lh /mnt/c/op618_work/display_66align_20261213/ff_vib_test
