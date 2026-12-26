#pragma once
#include <netdb.h>

// Minecraft 1.14 to 1.19, told at its start to join a server, joins while it still loads, and stops when it has to draw
// a world without its shaders. So its connecting thread waits for the server's address until the game has loaded.
// Plain C: mods/crystall-servers/test.py plays with the same code on Linux.
typedef int (*crystall_getaddrinfo_t)(const char *, const char *, const struct addrinfo *, struct addrinfo **);

// The host a server given as a number gets, so that its address is asked for at all
#define CRYSTALL_JOIN_HOST "join.crystall"

void CrystallJoinNoteLog(const char *text);
int CrystallJoinGetaddrinfo(crystall_getaddrinfo_t original, const char *host, const char *service, const struct addrinfo *hints, struct addrinfo **result);
