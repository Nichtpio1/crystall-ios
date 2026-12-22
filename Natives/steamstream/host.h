// The sending half: Steam on the player's PC shows the game that runs on this iPad (see host.c)
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct Host Host;

typedef struct {
    int16_t lx, ly, rx, ry; // up is positive
    uint8_t lt, rt;
    uint16_t buttons;       // as XInput has them
} HostPad;

// What the PC may have (0: it did not say)
typedef struct {
    int width, height, framerate, kilobits;
    bool audio;
} HostWish;

// All are called on the host's own thread and must not wait
typedef struct {
    void (*started)(void *context, const HostWish *wish);
    void (*keyframe)(void *context);
    void (*key)(void *context, int virtualKey, bool down);
    void (*place)(void *context, float x, float y); // 0...1 of the picture
    void (*move)(void *context, int dx, int dy);
    void (*mouse)(void *context, unsigned flags, int data); // as Windows' MOUSEEVENTF_...
    void (*pad)(void *context, int index, const HostPad *pad); // NULL: it is gone
    void (*ended)(void *context);
} HostCallbacks;

typedef struct {
    uint8_t key[32];
    size_t keyLength;
    uint64_t game;
    const char *title;
    bool video, audio, input;
    uint16_t port; // 0: any
} HostConfig;

// NULL if there is no free port. After `ended` only HostDestroy is left to call (from another thread)
Host *HostCreate(const HostConfig *config, const HostCallbacks *callbacks, void *context);
uint16_t HostPort(const Host *host);
void HostDestroy(Host *host);

void HostStartVideo(Host *host, int width, int height);
void HostStartAudio(Host *host, int rate, int channels);
// One picture in H.264 with start codes; a keyframe brings its parameter sets along
void HostSendVideo(Host *host, const uint8_t *data, size_t length, bool keyframe);
void HostSendAudio(Host *host, const uint8_t *opus, size_t length);
// Whether the game shows its mouse pointer: the PC then points, otherwise it looks around
void HostSetPointer(Host *host, bool shown, float x, float y);
