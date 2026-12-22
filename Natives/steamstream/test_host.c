// The sending half against the receiving half, over a line that loses packets
#include <arpa/inet.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "host.h"
#include "pad.h"

#define CHECK(what) do { if (!(what)) { printf("FAILED: %s (test_host.c line %d)\n", #what, __LINE__); exit(1); } } while (0)
#define WAIT(what) do { for (int i_ = 0; i_ < 1000 && !(what); i_++) usleep(10000); CHECK(what); } while (0)

#pragma mark - The line: forwards between the receiver and the sender

static int line, hostPort;
static atomic_int lossy, dropPicture, lineEnds, lost;

static void *Line(void *unused) {
    struct sockaddr_in host = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK), .sin_port = htons(hostPort)}, client = {0};
    uint8_t packet[2048];
    unsigned number = 1;
    while (!lineEnds) {
        struct pollfd wait = {.fd = line, .events = POLLIN};
        if (poll(&wait, 1, 50) <= 0) continue;
        struct sockaddr_in from;
        socklen_t size = sizeof(from);
        ssize_t length = recvfrom(line, packet, sizeof(packet), 0, (struct sockaddr *) &from, &size);
        if (length <= 0) continue;
        bool fromHost = from.sin_port == host.sin_port;
        if (!fromHost) client = from;
        number = number * 1103515245 + 12345;
        if ((lossy && (number >> 16) % 4 == 0) || (dropPicture && fromHost && packet[4] == 4 && atomic_exchange(&dropPicture, 0))) {
            lost++;
            continue;
        }
        sendto(line, packet, (size_t) length, 0, (struct sockaddr *) (fromHost ? &client : &host), sizeof(host));
    }
    return NULL;
}

#pragma mark - What arrived

static atomic_int started, keyframes, ended, keyDown, keyUp, moves, presses, wheel, padSeen, padGone;
static _Atomic(float) placeX, placeY;
static HostWish wish;
static HostPad lastPad;
static pthread_mutex_t padLock = PTHREAD_MUTEX_INITIALIZER;

static void Started(void *c, const HostWish *w) { wish = *w; started = 1; }
static void Keyframe(void *c) { keyframes++; }
static void Key(void *c, int key, bool down) { if (down) keyDown = key; else keyUp = key; }
static void Place(void *c, float x, float y) { placeX = x; placeY = y; }
static void Move(void *c, int dx, int dy) { moves = dx * 1000 + dy; }
static void Mouse(void *c, unsigned flags, int data) { if (flags == 0x800) wheel = data; else presses = presses * 256 + (int) flags; }
static void Pad(void *c, int index, const HostPad *pad) {
    pthread_mutex_lock(&padLock);
    if (pad) lastPad = *pad;
    pthread_mutex_unlock(&padLock);
    if (pad) padSeen++; else padGone++;
}
static void Ended(void *c) { ended = 1; }

static HostPad CurrentPad(void) {
    pthread_mutex_lock(&padLock);
    HostPad pad = lastPad;
    pthread_mutex_unlock(&padLock);
    return pad;
}

static atomic_int connected, disconnected, finalized, videoStarted, audioStarted, pictures, sounds;
static uint8_t *picture, *sound;
static size_t pictureLength, soundLength;
static int pictureKey, width, height, rate;

static void Connected(IHS_Session *s, void *c) { connected = 1; }
static void Disconnected(IHS_Session *s, void *c) { disconnected = 1; }
static void Finalized(IHS_Session *s, void *c) { finalized = 1; }
static int VideoStart(IHS_Session *s, const IHS_StreamVideoConfig *config, void *c) {
    width = (int) config->width;
    height = (int) config->height;
    videoStarted = config->codec == IHS_StreamVideoCodecH264;
    return 0;
}
static IHS_StreamVideoSubmitResult VideoSubmit(IHS_Session *s, IHS_Buffer *data, IHS_StreamVideoFrameFlag flags, void *c) {
    free(picture);
    picture = malloc(data->size);
    memcpy(picture, data->data + data->offset, data->size);
    pictureLength = data->size;
    pictureKey = flags & IHS_StreamVideoFrameKeyFrame;
    pictures++;
    return IHS_StreamVideoSubmitOK;
}
static void Stop(IHS_Session *s, void *c) {}
static int AudioStart(IHS_Session *s, const IHS_StreamAudioConfig *config, void *c) {
    rate = (int) config->frequency;
    audioStarted = config->codec == IHS_StreamAudioCodecOpus && config->channels == 2;
    return 0;
}
static int AudioSubmit(IHS_Session *s, IHS_Buffer *data, void *c) {
    free(sound);
    sound = malloc(data->size);
    memcpy(sound, data->data + data->offset, data->size);
    soundLength = data->size;
    sounds++;
    return 0;
}

static const IHS_StreamSessionCallbacks sessionCallbacks = {.connected = Connected, .disconnected = Disconnected, .finalized = Finalized};
static const IHS_StreamVideoCallbacks videoCallbacks = {.start = VideoStart, .submit = VideoSubmit, .stop = Stop};
static const IHS_StreamAudioCallbacks audioCallbacks = {.start = AudioStart, .submit = AudioSubmit, .stop = Stop};
static const HostCallbacks hostCallbacks = {Started, Keyframe, Key, Place, Move, Mouse, Pad, Ended};

static IHS_Session *Receiver(const uint8_t *key, int port) {
    static uint8_t secret[32];
    static IHS_ClientConfig config = {.deviceId = 1234, .secretKey = secret, .deviceName = "Test"};
    IHS_SessionInfo info = {.sessionKeyLen = 32, .steamId = 76561197960265729};
    memcpy(info.sessionKey, key, 32);
    const uint8_t here[4] = {127, 0, 0, 1};
    info.address.ip.v4.family = IHS_IPAddressFamilyIPv4;
    memcpy(info.address.ip.v4.data, here, 4);
    info.address.port = (uint16_t) port;
    IHS_Session *session = IHS_SessionCreate(&config, &info);
    IHS_SessionSetSessionCallbacks(session, &sessionCallbacks, NULL);
    IHS_SessionSetVideoCallbacks(session, &videoCallbacks, NULL);
    IHS_SessionSetAudioCallbacks(session, &audioCallbacks, NULL);
    return session;
}

static void Finish(IHS_Session *session) {
    if (!finalized) StopSession(session);
    WAIT(finalized);
    IHS_SessionThreadedJoin(session);
    IHS_SessionDestroy(session);
}

void TestHost(void) {
    HostConfig config = {.keyLength = 32, .game = 1928870, .title = "Minecraft Legends", .video = true, .audio = true, .input = true};
    memset(config.key, 7, 32);

    // Someone without the key gets nothing
    Host *host = HostCreate(&config, &hostCallbacks, NULL);
    CHECK(host && HostPort(host));
    uint8_t wrong[32] = {1};
    IHS_Session *session = Receiver(wrong, HostPort(host));
    CHECK(IHS_SessionConnect(session));
    usleep(1000000);
    CHECK(!started && !connected && !ended);
    Finish(session);
    HostDestroy(host);
    finalized = disconnected = 0;

    host = HostCreate(&config, &hostCallbacks, NULL);
    CHECK(host);
    hostPort = HostPort(host);
    line = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in here = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    CHECK(bind(line, (struct sockaddr *) &here, sizeof(here)) == 0);
    socklen_t size = sizeof(here);
    getsockname(line, (struct sockaddr *) &here, &size);
    int large = 1 << 20;
    setsockopt(line, SOL_SOCKET, SO_RCVBUF, &large, sizeof(large));
    lossy = 1;
    pthread_t thread;
    pthread_create(&thread, NULL, Line, NULL);

    session = Receiver(config.key, ntohs(here.sin_port));
    IHS_HIDProvider *pads = PadProviderCreate();
    IHS_SessionHIDAddProvider(session, pads);
    CHECK(IHS_SessionConnect(session));
    WAIT(started && connected);
    printf("connected; %d packets lost on the way; the PC wishes %d x %d, %d fps, %d kbit/s, sound %d\n",
           (int) lost, wish.width, wish.height, wish.framerate, wish.kilobits, wish.audio);
    CHECK(wish.audio && wish.kilobits == 30000 && wish.framerate == 60);
    HostStartVideo(host, 1280, 720);
    HostStartAudio(host, 48000, 2);
    WAIT(videoStarted && audioStarted);
    CHECK(width == 1280 && height == 720 && rate == 48000);
    lossy = 0;
    usleep(300000);

    // Pictures of many sizes around the limits of a packet, and a large one
    static uint8_t data[300000];
    arc4random_buf(data, sizeof(data));
    const size_t sizes[] = {300000, 1, 15, 16, 1340, 1341, 1343, 1344, 1360, 1363, 1376, 1383, 2700, 2743, 2766, 40000};
    for (int i = 0; i < (int) (sizeof(sizes) / sizeof(*sizes)); i++) {
        int before = pictures;
        HostSendVideo(host, data, sizes[i], i == 0);
        WAIT(pictures == before + 1);
        CHECK(pictureLength == sizes[i] && memcmp(picture, data, sizes[i]) == 0 && !pictureKey == (i != 0));
    }
    for (int i = 0; i < 50; i++) {
        int before = sounds;
        HostSendAudio(host, data + i, (size_t) (20 + i * 13));
        WAIT(sounds == before + 1);
        CHECK(soundLength == (size_t) (20 + i * 13) && memcmp(sound, data + i, soundLength) == 0);
    }

    // The PC's keys, mouse and controller
    HostSetPointer(host, true, 0.5f, 0.5f);
    HostSetPointer(host, false, 0, 0);
    CHECK(IHS_SessionSendKeyDown(session, 0x04) && IHS_SessionSendKeyUp(session, 0x2c));
    WAIT(keyDown == 'A' && keyUp == 0x20);
    CHECK(IHS_SessionSendMousePosition(session, 0.25f, 0.75f));
    WAIT(placeX == 0.25f && placeY == 0.75f);
    CHECK(IHS_SessionSendMouseMovement(session, 5, -3));
    WAIT(moves == 4997);
    CHECK(IHS_SessionSendMouseDown(session, IHS_MOUSE_BUTTON_LEFT) && IHS_SessionSendMouseUp(session, IHS_MOUSE_BUTTON_LEFT));
    WAIT(presses == 0x204);
    CHECK(IHS_SessionSendMouseWheel(session, IHS_MOUSE_WHEEL_UP));
    WAIT(wheel == 120);
    PadSet((PadState) {.lx = 1, .rt = 1, .buttons = 1 << PAD_A});
    IHS_SessionHIDNotifyDeviceChange(session);
    WAIT(padSeen);
    WAIT(CurrentPad().buttons == 0x1000);
    CHECK(CurrentPad().lx == 32767 && CurrentPad().ly == 0 && CurrentPad().rt == 255 && CurrentPad().lt == 0);
    PadSet((PadState) {.ly = 1, .rx = -1, .buttons = 1 << PAD_RIGHT | 1 << PAD_START | 1 << PAD_RB});
    WAIT(CurrentPad().buttons == (0x8 | 0x10 | 0x200));
    CHECK(CurrentPad().lx == 0 && CurrentPad().ly == 32767 && CurrentPad().rx == -32767 && CurrentPad().rt == 0);

    // A lost packet: the PC asks for a new start
    keyframes = 0;
    dropPicture = 1;
    HostSendVideo(host, data, 50000, false);
    int before = pictures;
    for (int i = 0; i < 300 && !keyframes; i++) {
        HostSendVideo(host, data, 3000, false);
        usleep(16000);
    }
    CHECK(keyframes);
    HostSendVideo(host, data, 100000, true);
    WAIT(pictures > before && pictureKey && pictureLength == 100000);

    // The end, from here
    CHECK(!ended && !disconnected);
    HostDestroy(host);
    WAIT(disconnected);
    Finish(session);
    PadProviderDestroy(pads);

    // And from the PC
    started = connected = disconnected = finalized = 0;
    host = HostCreate(&config, &hostCallbacks, NULL);
    session = Receiver(config.key, HostPort(host));
    CHECK(IHS_SessionConnect(session));
    WAIT(started && connected);
    IHS_SessionDisconnect(session);
    WAIT(ended);
    Finish(session);
    HostDestroy(host);
    lineEnds = 1;
    pthread_join(thread, NULL);
    close(line);
    free(picture);
    free(sound);
    printf("The sender passed\n");
}
