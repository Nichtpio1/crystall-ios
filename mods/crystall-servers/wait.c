// For the test on Linux: puts Crystall's waiting (Natives/crystall_join.c) into the game, as main_hook.m does on iOS
#define _GNU_SOURCE
#include <dlfcn.h>
#include <string.h>
#include <unistd.h>
#include "../../Natives/crystall_join.c"

int getaddrinfo(const char *host, const char *service, const struct addrinfo *hints, struct addrinfo **result) {
    static crystall_getaddrinfo_t original;
    if (!original) original = (crystall_getaddrinfo_t)dlsym(RTLD_NEXT, "getaddrinfo");
    return CrystallJoinGetaddrinfo(original, host, service, hints, result);
}

ssize_t write(int fd, const void *data, size_t size) {
    static ssize_t (*original)(int, const void *, size_t);
    if (!original) original = (ssize_t (*)(int, const void *, size_t))dlsym(RTLD_NEXT, "write");
    if (fd == 1 && size) {
        char text[8193];
        size_t n = size < 8192 ? size : 8192;
        memcpy(text, data, n);
        text[n] = 0;
        CrystallJoinNoteLog(text);
    }
    return original(fd, data, size);
}
