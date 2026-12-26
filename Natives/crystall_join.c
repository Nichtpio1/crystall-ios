#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "crystall_join.h"

static _Atomic long loadedAt;

static long seconds(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (long)now.tv_sec + 1;
}

// The pictures of the status effects are the last thing the game puts together; the shaders are there by then
void CrystallJoinNoteLog(const char *text) {
    if (atomic_load(&loadedAt) || !text || !strstr(text, "mob_effects.png") || !getenv("CRYSTALL_JOIN_WAIT")) return;
    long none = 0;
    atomic_compare_exchange_strong(&loadedAt, &none, seconds());
}

int CrystallJoinGetaddrinfo(crystall_getaddrinfo_t original, const char *host, const char *service, const struct addrinfo *hints, struct addrinfo **result) {
    char name[64] = "", number[256];
    if (host && getenv("CRYSTALL_JOIN_WAIT")) {
        pthread_getname_np(pthread_self(), name, sizeof(name));
        // Linux keeps 15 letters of a name
        if (!strncmp(name, "Server Connecto", 15)) {
            // Never for good: some mod may change what is loaded, or how it is written down
            for (int i = 0; i < 1200 && !(atomic_load(&loadedAt) && seconds() - atomic_load(&loadedAt) >= 3); i++) usleep(200000);
        }
        const char *server = getenv("CRYSTALL_QUICKPLAY_SERVER");
        if (!strcmp(host, CRYSTALL_JOIN_HOST) && server) {
            // "1.2.3.4:25565" or "[::1]:25565"
            const char *start = server[0] == '[' ? server + 1 : server;
            size_t length = strcspn(start, server[0] == '[' ? "]" : ":");
            if (length < sizeof(number)) {
                snprintf(number, sizeof(number), "%.*s", (int)length, start);
                host = number;
            }
        }
    }
    return original(host, service, hints, result);
}
