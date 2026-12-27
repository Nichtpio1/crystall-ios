// The chunks the mod Bobby kept of a server, as a world of the game needs them. Its versions for Minecraft before 1.19 or
// so leave out that a chunk is finished ("Status"), and the game skips such a chunk. Everything else stays as it is.
// Plain C with zlib, so that mods/crystall-servers/world.py can try it with the real game
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>
#include "worldfix.h"

#define SECTOR 4096
#define MOST (64u << 20) // no chunk is larger than this once unpacked

static uint32_t be32(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static void put32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }

static const uint8_t *find(const uint8_t *in, size_t n, const char *what, size_t len) {
    for (const uint8_t *p = in, *end = in + n; (size_t)(end - p) >= len; p++) {
        p = memchr(p, what[0], end - p - len + 1);
        if (!p) return NULL;
        if (!memcmp(p, what, len)) return p;
    }
    return NULL;
}

static uint8_t *unpack(const uint8_t *in, size_t n, size_t *size) {
    size_t room = n * 8 + 65536;
    uint8_t *out = malloc(room);
    z_stream z = {0};
    if (!out || inflateInit2(&z, 15 + 32) != Z_OK) { free(out); return NULL; }
    z.next_in = (Bytef *)in;
    z.avail_in = (uInt)n;
    int state = Z_OK;
    while (state == Z_OK) {
        if (z.total_out == room) {
            uint8_t *more = room < MOST ? realloc(out, room * 2) : NULL;
            if (!more) break;
            out = more;
            room *= 2;
        }
        z.next_out = out + z.total_out;
        z.avail_out = (uInt)(room - z.total_out);
        state = inflate(&z, Z_NO_FLUSH);
    }
    *size = z.total_out;
    inflateEnd(&z);
    if (state != Z_STREAM_END) { free(out); return NULL; }
    return out;
}

// The chunk with what it lacks, packed as its first five bytes say; NULL when it needs nothing (or cannot be read)
static uint8_t *finished(const uint8_t *chunk, uint32_t length, size_t *size) {
    int how = chunk[4];
    if (length < 2 || (how != 1 && how != 2)) return NULL;
    size_t n;
    uint8_t *nbt = unpack(chunk + 5, length - 1, &n);
    if (!nbt) return NULL;
    static const char STATUS[] = "\x08\x00\x06Status", LEVEL[] = "\x0a\x00\x05Level", LIT[] = "\x01\x00\x09isLightOn", SKY[] = "SkyLight";
    uint8_t *out = NULL;
    // Root compound: 10, the length of its (empty) name. Before 1.18 everything is inside "Level"
    if (n > 4 && nbt[0] == 10 && !find(nbt, n, STATUS, 9)) {
        const uint8_t *level = find(nbt, n, LEVEL, 8);
        size_t at = level ? (size_t)(level - nbt) + 8 : 3 + (nbt[1] << 8 | nbt[2]), more = 0;
        uint8_t add[40];
        memcpy(add, "\x08\x00\x06Status\x00\x04" "full", more = 15);
        // Light that was kept is used; without it the game works it out
        if (!find(nbt, n, LIT, 12) && find(nbt, n, SKY, 8)) { memcpy(add + more, "\x01\x00\x09isLightOn\x01", 13); more += 13; }
        uint8_t *whole = at < n ? malloc(n + more) : NULL;
        if (whole) {
            memcpy(whole, nbt, at);
            memcpy(whole + at, add, more);
            memcpy(whole + at + more, nbt + at, n - at);
            uLongf packed = compressBound(n + more);
            out = malloc(packed + 5);
            if (out && compress2(out + 5, &packed, whole, n + more, 4) == Z_OK) {
                put32(out, (uint32_t)packed + 1);
                out[4] = 2;
                *size = packed + 5;
            } else { free(out); out = NULL; }
            free(whole);
        }
    }
    free(nbt);
    return out;
}

int crystall_world_region(const char *from, const char *to) {
    FILE *f = fopen(from, "rb");
    if (!f) return -1;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    rewind(f);
    uint8_t *in = size > 0 ? malloc(size) : NULL;
    int good = !size || (in && fread(in, 1, size, f) == (size_t)size), changed = 0;
    fclose(f);
    f = good ? fopen(to, "wb") : NULL;
    if (!f) { free(in); return -1; }
    if (size < 2 * SECTOR) { // empty, or never finished: as it is
        good = !size || fwrite(in, 1, size, f) == (size_t)size;
    } else {
        static const uint8_t nothing[SECTOR];
        uint8_t head[2 * SECTOR] = {0};
        uint32_t next = 2;
        memcpy(head + SECTOR, in + SECTOR, SECTOR);
        good = fwrite(head, 1, sizeof head, f) == sizeof head;
        for (int i = 0; i < 1024 && good; i++) {
            size_t at = (size_t)(be32(in + i * 4) >> 8) * SECTOR;
            if (at < 2 * SECTOR || at + 5 > (size_t)size) continue;
            uint32_t length = be32(in + at);
            if (!length || length > (size_t)size - at - 4) continue;
            size_t n = (size_t)length + 4;
            uint8_t *new = finished(in + at, length, &n);
            uint32_t sectors = (uint32_t)((n + SECTOR - 1) / SECTOR);
            if (new && sectors > 255) { // too large for this kind of file: rather the old one
                free(new);
                new = NULL;
                n = (size_t)length + 4;
                sectors = (uint32_t)((n + SECTOR - 1) / SECTOR);
            }
            if (sectors <= 255) {
                size_t rest = (size_t)sectors * SECTOR - n;
                good = fwrite(new ? new : in + at, 1, n, f) == n && fwrite(nothing, 1, rest, f) == rest;
                put32(head + i * 4, next << 8 | sectors);
                next += sectors;
                changed += new != NULL;
            }
            free(new);
        }
        rewind(f);
        good = good && fwrite(head, 1, sizeof head, f) == sizeof head;
    }
    free(in);
    if (fclose(f)) good = 0;
    return good ? changed : -1;
}

#ifdef WORLDFIX_MAIN
int main(int argc, char **argv) {
    int n = argc == 3 ? crystall_world_region(argv[1], argv[2]) : -1;
    printf("%d chunks finished\n", n);
    return n < 0;
}
#endif
