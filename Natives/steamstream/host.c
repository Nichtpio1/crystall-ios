// The PC's side of a Steam stream, for a game that runs on this iPad: Steam on the player's PC connects to it by UDP.
// The packets are those IHSlib receives (its session/packet.c, session/channels), seen from the other end:
// a 13 byte header, CRC32C at the end; channel 0 connects, 1 has the messages (confirmed, repeated until they are), 3 the
// sound, 4 the picture. Messages after the sign-in and the picture are encrypted with the session's key.
#include "host.h"

#include <CommonCrypto/CommonCrypto.h>
#include <arpa/inet.h>
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include "crc32.h"
#include "crc32c.h"
#include "crypto.h"
#include "protobuf/hiddevices.pb-c.h"
#include "protobuf/remoteplay.pb-c.h"

enum { HEADER = 13, MTU = 1400, PIECE = MTU - HEADER - 4, WINDOW = 256, PADS = 4, SOUND = 3, PICTURE = 4 };
enum { UNCONNECTED, CONNECT, CONNECT_ACK, UNRELIABLE, UNRELIABLE_PART, RELIABLE, RELIABLE_PART, ACK, NACK, DISCONNECT };
typedef enum { WAITING, CONNECTED, SIGNED_IN, CONFIGURED, STREAMING, ENDED } Stage;

typedef struct Pending {
    struct Pending *next;
    uint64_t sent;
    int tries;
    size_t length;
    uint8_t data[MTU];
} Pending;

typedef struct {
    bool used, part;
    int16_t parts;
    uint16_t id;
    size_t length;
    uint8_t *data;
} Piece;

typedef struct {
    bool used, listed;
    enum { GENERIC, DUALSHOCK, DUALSENSE } kind;
    char *path;
    bool opened;
    uint32_t request, device;
    uint8_t report[128];
    size_t length;
} Controller;

struct Host {
    HostConfig config;
    HostCallbacks callbacks;
    void *context;
    char title[128];
    int socket;
    uint16_t port;
    pthread_t thread;
    atomic_bool stop;

    // Everything below: under the lock (the host's thread alone changes the stage)
    pthread_mutex_t lock;
    struct sockaddr_in peer;
    _Atomic(Stage) stage;
    uint8_t mine, theirs;
    uint16_t nextId[PICTURE + 1];
    uint64_t sealed;
    Pending *pending;
    bool audio, pointerKnown, pointerShown;
    uint16_t frame[PICTURE + 1], pictures;

    // The host's thread only
    uint64_t opened, heard;
    Piece window[WINDOW];
    uint16_t expected;
    uint32_t requests;
    HostWish wish;
    Controller pads[PADS];
};

static uint64_t Now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000; }

static uint32_t Stamp(void) {
    uint64_t now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    return (uint32_t) (now / 1000000000 * 65536 + now % 1000000000 * 65536 / 1000000000);
}

static void Put16(uint8_t *p, uint16_t v) { p[0] = (uint8_t) v; p[1] = (uint8_t) (v >> 8); }
static void Put32(uint8_t *p, uint32_t v) { Put16(p, (uint16_t) v); Put16(p + 2, (uint16_t) (v >> 16)); }
static uint16_t Get16(const uint8_t *p) { return (uint16_t) (p[0] | p[1] << 8); }
static uint32_t Get32(const uint8_t *p) { return Get16(p) | (uint32_t) Get16(p + 2) << 16; }

#pragma mark - Sending (with the lock)

static void Transmit(Host *host, const uint8_t *packet, size_t length) {
    for (int i = 0; i < 5; i++) {
        if (sendto(host->socket, packet, length, 0, (struct sockaddr *) &host->peer, sizeof(host->peer)) >= 0) return;
        if (errno != ENOBUFS && errno != EAGAIN) return;
        usleep(1000);
    }
}

static void Seal(uint8_t *packet, size_t length) { Put32(packet + length, IHS_CRC32C(packet, length)); }

static void SendPacket(Host *host, int type, int channel, int parts, uint16_t id, const uint8_t *body, size_t length) {
    Pending *keep = NULL;
    uint8_t local[MTU], *p = local;
    if (type == RELIABLE || type == RELIABLE_PART) {
        keep = calloc(1, sizeof(Pending));
        p = keep->data;
    }
    p[0] = (uint8_t) (0x80 | type);
    p[1] = 0;
    p[2] = type == UNCONNECTED ? 0 : host->mine;
    p[3] = type == UNCONNECTED ? 0 : host->theirs;
    p[4] = (uint8_t) channel;
    Put16(p + 5, (uint16_t) parts);
    Put16(p + 7, id);
    Put32(p + 9, Stamp());
    memcpy(p + HEADER, body, length);
    Seal(p, HEADER + length);
    if (keep) {
        keep->sent = Now();
        keep->length = HEADER + length + 4;
        Pending **end = &host->pending;
        while (*end) end = &(*end)->next;
        *end = keep;
    }
    Transmit(host, p, HEADER + length + 4);
}

// As many packets as it takes; the first says how many follow
static void SendFrame(Host *host, bool reliable, int channel, const uint8_t *body, size_t length) {
    int following = (int) ((length - 1) / PIECE);
    if (following > INT16_MAX) return;
    for (int i = 0; i <= following; i++) {
        size_t size = i == following ? length - (size_t) i * PIECE : PIECE;
        int type = (reliable ? RELIABLE : UNRELIABLE) + (i > 0);
        SendPacket(host, type, channel, i == 0 ? following : i - 1, host->nextId[channel]++, body + (size_t) i * PIECE, size);
        if (i % 16 == 15) usleep(400); // Wi-Fi drops what comes in one go
    }
}

static void SendMessage(Host *host, EStreamControlMessage type, const void *message) {
    size_t length = protobuf_c_message_get_packed_size(message);
    bool open = type == k_EStreamControlServerHandshake || type == k_EStreamControlAuthenticationResponse;
    // Type, signature (which is the initialization vector too), the number of the message and the message
    uint8_t *body = malloc(1 + 16 + 8 + length + 16), *plain = malloc(8 + length);
    size_t size = 1 + length;
    body[0] = (uint8_t) type;
    if (open) {
        protobuf_c_message_pack(message, body + 1);
    } else {
        Put32(plain, (uint32_t) host->sealed);
        Put32(plain + 4, (uint32_t) (host->sealed >> 32));
        host->sealed++;
        protobuf_c_message_pack(message, plain + 8);
        CCHmac(kCCHmacAlgMD5, host->config.key, host->config.keyLength, plain, 8 + length, body + 1);
        size_t sealed = 8 + length + 16;
        IHS_CryptoSymmetricEncryptWithIV(plain, 8 + length, body + 1, 16, host->config.key, host->config.keyLength, false,
                                         body + 17, &sealed);
        size = 17 + sealed;
    }
    SendFrame(host, true, 1, body, size);
    free(plain);
    free(body);
}

static void Say(Host *host, EStreamControlMessage type, const void *message) {
    pthread_mutex_lock(&host->lock);
    SendMessage(host, type, message);
    pthread_mutex_unlock(&host->lock);
}

static void Repeat(Host *host) {
    uint64_t now = Now();
    pthread_mutex_lock(&host->lock);
    for (Pending *p = host->pending; p; p = p->next) {
        if (now - p->sent < 100) continue;
        p->sent = now;
        p->tries++;
        p->data[1] = (uint8_t) p->tries;
        Seal(p->data, p->length - 4);
        Transmit(host, p->data, p->length);
    }
    pthread_mutex_unlock(&host->lock);
}

static void Confirmed(Host *host, int channel, uint16_t id) {
    pthread_mutex_lock(&host->lock);
    for (Pending **p = &host->pending; *p; p = &(*p)->next) {
        Pending *found = *p;
        if (found->data[4] != channel || Get16(found->data + 7) != id) continue;
        *p = found->next;
        free(found);
        break;
    }
    pthread_mutex_unlock(&host->lock);
}

#pragma mark - The PC's keyboard and mouse

// The keyboard's own numbers (USB HID, as SDL has them) to Windows' virtual keys
static int VirtualKey(uint32_t code) {
    static const uint8_t keys[] = {
        [0x28] = 0x0d, 0x1b, 0x08, 0x09, 0x20, 0xbd, 0xbb, 0xdb, 0xdd, 0xdc, 0xdc, 0xba, 0xde, 0xc0, 0xbc, 0xbe, 0xbf, 0x14,
        [0x46] = 0x2c, 0x91, 0x13, 0x2d, 0x24, 0x21, 0x2e, 0x23, 0x22, 0x27, 0x25, 0x28, 0x26,
        [0x53] = 0x90, 0x6f, 0x6a, 0x6d, 0x6b, 0x0d,
        [0x63] = 0x6e, 0xe2, 0x5d,
        [0xe0] = 0xa2, 0xa0, 0xa4, 0x5b, 0xa3, 0xa1, 0xa5, 0x5c,
    };
    if (code >= 0x04 && code <= 0x1d) return 'A' + (int) (code - 0x04);
    if (code >= 0x1e && code <= 0x26) return '1' + (int) (code - 0x1e);
    if (code == 0x27) return '0';
    if (code >= 0x3a && code <= 0x45) return 0x70 + (int) (code - 0x3a);
    if (code >= 0x59 && code <= 0x61) return 0x61 + (int) (code - 0x59);
    if (code == 0x62) return 0x60;
    return code < sizeof(keys) ? keys[code] : 0;
}

static void Button(Host *host, int button, bool down) {
    switch (button) {
        case 1: host->callbacks.mouse(host->context, down ? 0x2 : 0x4, 0); break;
        case 2: host->callbacks.mouse(host->context, down ? 0x8 : 0x10, 0); break;
        case 16: host->callbacks.mouse(host->context, down ? 0x20 : 0x40, 0); break;
        case 32: host->callbacks.mouse(host->context, down ? 0x80 : 0x100, 1); break;
        case 64: host->callbacks.mouse(host->context, down ? 0x80 : 0x100, 2); break;
        default: break;
    }
}

static float Part(float value) { return value > 0 ? value < 1 ? value : 1 : 0; } // NaN is 0

static void Place(Host *host, float x, float y) { host->callbacks.place(host->context, Part(x), Part(y)); }

#pragma mark - The PC's controllers

static int16_t Stick(int value) { return (int16_t) (value > 32767 ? 32767 : value < -32768 ? -32768 : value); }

// A Sony stick: 0...255, 128 in the middle
static int16_t SonyStick(uint8_t value, bool flip) { return Stick((flip ? 128 - value : value - 128) * 257); }

static bool ReadPad(const Controller *c, HostPad *pad) {
    static const uint16_t order[15] = {0x1000, 0x2000, 0x4000, 0x8000, 0x20, 0x400, 0x10, 0x40, 0x80, 0x100, 0x200, 1, 2, 4, 8};
    static const uint8_t hat[16] = {1, 1 | 8, 8, 2 | 8, 2, 2 | 4, 4, 1 | 4};
    const uint8_t *r = c->report;
    memset(pad, 0, sizeof(*pad));
    if (c->kind == GENERIC) {
        // Six axes, four bytes of flags, the buttons in SDL's order
        if (c->length < 18) return false;
        int16_t axes[6];
        for (int i = 0; i < 6; i++) axes[i] = (int16_t) Get16(r + 2 * i);
        uint16_t buttons = Get16(r + 16);
        pad->lx = axes[0];
        pad->ly = Stick(-axes[1]);
        pad->rx = axes[2];
        pad->ry = Stick(-axes[3]);
        pad->lt = (uint8_t) (axes[4] > 0 ? axes[4] >> 7 : 0);
        pad->rt = (uint8_t) (axes[5] > 0 ? axes[5] >> 7 : 0);
        for (int i = 0; i < 15; i++) if (buttons & 1 << i) pad->buttons |= order[i];
        return true;
    }
    // Sony's own reports, by cable or Bluetooth
    bool five = c->kind == DUALSENSE;
    if (r[0] == (five ? 0x31 : 0x11)) r += five ? 1 : 2;
    else if (r[0] != 0x01) return false;
    if (c->length < 14) return false;
    const uint8_t *b = r + (five ? 8 : 5);
    pad->lx = SonyStick(r[1], false);
    pad->ly = SonyStick(r[2], true);
    pad->rx = SonyStick(r[3], false);
    pad->ry = SonyStick(r[4], true);
    pad->lt = r[five ? 5 : 8];
    pad->rt = r[five ? 6 : 9];
    pad->buttons = hat[b[0] & 15];
    static const uint16_t first[4] = {0x4000, 0x1000, 0x2000, 0x8000}; // square, cross, circle, triangle
    static const uint16_t second[8] = {0x100, 0x200, 0, 0, 0x20, 0x10, 0x40, 0x80};
    for (int i = 0; i < 4; i++) if (b[0] & 0x10 << i) pad->buttons |= first[i];
    for (int i = 0; i < 8; i++) if (b[1] & 1 << i) pad->buttons |= second[i];
    if (b[2] & 1) pad->buttons |= 0x400;
    return true;
}

static uint32_t Ask(Host *host, CHIDMessageToRemote *message) {
    message->has_request_id = true;
    message->request_id = ++host->requests;
    size_t length = chidmessage_to_remote__get_packed_size(message);
    CRemoteHIDMsg outer = CREMOTE_HIDMSG__INIT;
    outer.has_data = true;
    outer.data.data = malloc(length + 1);
    outer.data.len = length;
    chidmessage_to_remote__pack(message, outer.data.data);
    Say(host, k_EStreamControlRemoteHID, &outer);
    free(outer.data.data);
    return message->request_id;
}

static void Forget(Host *host, int index) {
    Controller *c = &host->pads[index];
    if (c->opened) host->callbacks.pad(host->context, index, NULL);
    free(c->path);
    memset(c, 0, sizeof(*c));
}

static void Listed(Host *host, const CHIDMessageFromRemote__UpdateDeviceList *list) {
    for (int i = 0; i < PADS; i++) host->pads[i].listed = false;
    for (size_t d = 0; d < list->n_devices; d++) {
        CHIDDeviceInfo *info = list->devices[d];
        if (!info->path) continue;
        int kind;
        if (strstr(info->path, "sdl://") || strstr(info->path, "crystall://") || (info->has_is_generic_gamepad && info->is_generic_gamepad)) {
            kind = GENERIC;
        } else if (info->vendor_id == 0x054c && (info->product_id == 0x05c4 || info->product_id == 0x09cc || info->product_id == 0x0ba0)) {
            kind = DUALSHOCK;
        } else if (info->vendor_id == 0x054c && (info->product_id == 0x0ce6 || info->product_id == 0x0df2)) {
            kind = DUALSENSE;
        } else {
            continue;
        }
        Controller *empty = NULL, *known = NULL;
        for (int i = PADS - 1; i >= 0; i--) {
            if (!host->pads[i].used) empty = &host->pads[i];
            else if (strcmp(host->pads[i].path, info->path) == 0) known = &host->pads[i];
        }
        if (known) known->listed = true;
        if (known || !empty) continue;
        *empty = (Controller) {.used = true, .listed = true, .kind = kind, .path = strdup(info->path)};
        CHIDMessageToRemote message = CHIDMESSAGE_TO_REMOTE__INIT;
        CHIDMessageToRemote__DeviceOpen open = CHIDMESSAGE_TO_REMOTE__DEVICE_OPEN__INIT;
        open.info = info;
        message.command_case = CHIDMESSAGE_TO_REMOTE__COMMAND_DEVICE_OPEN;
        message.device_open = &open;
        empty->request = Ask(host, &message);
    }
    for (int i = 0; i < PADS; i++) if (host->pads[i].used && !host->pads[i].listed) Forget(host, i);
}

static void Opened(Host *host, const CHIDMessageFromRemote__RequestResponse *response) {
    for (int i = 0; i < PADS; i++) {
        Controller *c = &host->pads[i];
        if (!c->used || c->opened || c->request != response->request_id) continue;
        if (response->result < 0) {
            Forget(host, i);
            return;
        }
        c->opened = true;
        c->device = (uint32_t) response->result;
        CHIDMessageToRemote message = CHIDMESSAGE_TO_REMOTE__INIT;
        if (c->kind == GENERIC) {
            // Reports with everything in them (version 2)
            uint8_t version[16] = {0x09, 2};
            CHIDMessageToRemote__DeviceWrite write = CHIDMESSAGE_TO_REMOTE__DEVICE_WRITE__INIT;
            write.has_device = write.has_data = true;
            write.device = c->device;
            write.data = (ProtobufCBinaryData) {sizeof(version), version};
            message.command_case = CHIDMESSAGE_TO_REMOTE__COMMAND_DEVICE_WRITE;
            message.device_write = &write;
            Ask(host, &message);
        }
        CHIDMessageToRemote__DeviceStartInputReports start = CHIDMESSAGE_TO_REMOTE__DEVICE_START_INPUT_REPORTS__INIT;
        start.has_device = start.has_length = true;
        start.device = c->device;
        start.length = c->kind == GENERIC ? 48 : c->kind == DUALSHOCK ? 78 : 78;
        message.command_case = CHIDMESSAGE_TO_REMOTE__COMMAND_DEVICE_START_INPUT_REPORTS;
        message.device_start_input_reports = &start;
        Ask(host, &message);
        return;
    }
}

// A whole report, or which bytes changed (one bit for each) and what they are now
static bool Update(Controller *c, const CHIDDeviceInputReport *report) {
    if (report->has_full_report) {
        size_t length = report->full_report.len;
        if (length > sizeof(c->report)) length = sizeof(c->report);
        memcpy(c->report, report->full_report.data, length);
        c->length = length;
        return true;
    }
    if (!report->has_delta_report || !report->has_delta_report_size) return false;
    const uint8_t *delta = report->delta_report.data;
    size_t length = report->delta_report.len, size = report->delta_report_size;
    if (!c->length || size > sizeof(c->report)) return false;
    uint8_t next[sizeof(c->report)];
    memcpy(next, c->report, sizeof(next));
    // The bits cover the length asked for, which can be more than the report has
    size_t whole = c->kind == GENERIC ? 48 : 78, at = (whole + 7) >> 3;
    if (length < at) return false;
    for (size_t i = 0; i < whole; i++) {
        if (!(delta[i >> 3] & 1 << (i & 7))) continue;
        if (at >= length) return false;
        next[i] = delta[at++];
    }
    if (report->has_delta_report_crc && IHS_CRC32(next, size) != report->delta_report_crc) return false;
    memcpy(c->report, next, sizeof(next));
    c->length = size;
    return true;
}

static void Reports(Host *host, const CHIDMessageFromRemote__DeviceInputReports *reports) {
    for (size_t d = 0; d < reports->n_device_reports; d++) {
        const CHIDMessageFromRemote__DeviceInputReports__DeviceInputReport *device = reports->device_reports[d];
        for (int i = 0; i < PADS; i++) {
            Controller *c = &host->pads[i];
            if (!c->opened || c->device != device->device) continue;
            HostPad pad;
            for (size_t r = 0; r < device->n_reports; r++) {
                if (Update(c, device->reports[r])) {
                    if (ReadPad(c, &pad)) host->callbacks.pad(host->context, i, &pad);
                } else {
                    CHIDMessageToRemote message = CHIDMESSAGE_TO_REMOTE__INIT;
                    CHIDMessageToRemote__DeviceRequestFullReport full = CHIDMESSAGE_TO_REMOTE__DEVICE_REQUEST_FULL_REPORT__INIT;
                    full.has_device = true;
                    full.device = c->device;
                    message.command_case = CHIDMESSAGE_TO_REMOTE__COMMAND_DEVICE_REQUEST_FULL_REPORT;
                    message.device_request_full_report = &full;
                    Ask(host, &message);
                    break;
                }
            }
        }
    }
}

static void Controllers(Host *host, const CRemoteHIDMsg *outer) {
    if (!outer->has_data) return;
    CHIDMessageFromRemote *message = chidmessage_from_remote__unpack(NULL, outer->data.len, outer->data.data);
    if (!message) return;
    switch (message->command_case) {
        case CHIDMESSAGE_FROM_REMOTE__COMMAND_UPDATE_DEVICE_LIST: Listed(host, message->update_device_list); break;
        case CHIDMESSAGE_FROM_REMOTE__COMMAND_RESPONSE: Opened(host, message->response); break;
        case CHIDMESSAGE_FROM_REMOTE__COMMAND_REPORTS: Reports(host, message->reports); break;
        case CHIDMESSAGE_FROM_REMOTE__COMMAND_CLOSE_DEVICE:
            for (int i = 0; i < PADS; i++) {
                if (host->pads[i].opened && host->pads[i].device == message->close_device->device) Forget(host, i);
            }
            break;
        case CHIDMESSAGE_FROM_REMOTE__COMMAND_CLOSE_ALL_DEVICES:
            for (int i = 0; i < PADS; i++) Forget(host, i);
            break;
        default: break;
    }
    chidmessage_from_remote__free_unpacked(message, NULL);
}

#pragma mark - The messages

static void End(Host *host) {
    if (atomic_exchange(&host->stage, ENDED) == ENDED) return;
    for (int i = 0; i < PADS; i++) Forget(host, i);
    host->callbacks.ended(host->context);
}

static void SignIn(Host *host, const CAuthenticationRequestMsg *request) {
    static const char text[] = "Steam In-Home Streaming";
    uint8_t token[32], differs = 1;
    CCHmac(kCCHmacAlgSHA256, host->config.key, host->config.keyLength, text, sizeof(text) - 1, token);
    if (request->has_token && request->token.len == sizeof(token)) {
        differs = 0;
        for (size_t i = 0; i < sizeof(token); i++) differs |= token[i] ^ request->token.data[i];
    }
    CAuthenticationResponseMsg response = CAUTHENTICATION_RESPONSE_MSG__INIT;
    response.has_result = response.has_version = true;
    response.version = k_EStreamVersionCurrent;
    response.result = differs ? CAUTHENTICATION_RESPONSE_MSG__AUTHENTICATION_RESULT__FAILED
                              : CAUTHENTICATION_RESPONSE_MSG__AUTHENTICATION_RESULT__SUCCEEDED;
    if (!differs) host->stage = SIGNED_IN;
    Say(host, k_EStreamControlAuthenticationResponse, &response);
    if (differs) return;
    CNegotiationInitMsg offer = CNEGOTIATION_INIT_MSG__INIT;
    EStreamAudioCodec audio[] = {k_EStreamAudioCodecOpus};
    EStreamVideoCodec video[] = {k_EStreamVideoCodecH264};
    offer.has_reliable_data = offer.has_supports_remote_hid = offer.has_supports_touch_input = true;
    offer.n_supported_audio_codecs = offer.n_supported_video_codecs = 1;
    offer.supported_audio_codecs = audio;
    offer.supported_video_codecs = video;
    offer.supports_remote_hid = host->config.input;
    offer.supports_touch_input = false;
    Say(host, k_EStreamControlNegotiationInit, &offer);
}

static void Configure(Host *host, const CNegotiationSetConfigMsg *asked) {
    const CNegotiatedConfig *theirs = asked->config;
    const CStreamingClientConfig *client = asked->streaming_client_config;
    CNegotiatedConfig config = CNEGOTIATED_CONFIG__INIT;
    config.has_reliable_data = config.has_enable_remote_hid = config.has_enable_touch_input = true;
    config.enable_remote_hid = host->config.input;
    bool audio = host->config.audio && theirs && theirs->has_selected_audio_codec && theirs->selected_audio_codec == k_EStreamAudioCodecOpus;
    config.has_selected_audio_codec = config.has_selected_video_codec = true;
    config.selected_audio_codec = audio ? k_EStreamAudioCodecOpus : k_EStreamAudioCodecNone;
    config.selected_video_codec = k_EStreamVideoCodecH264;
    host->wish = (HostWish) {.audio = audio};
    if (client) {
        if (client->has_enable_audio_streaming && !client->enable_audio_streaming) host->wish.audio = false;
        host->wish.width = client->maximum_resolution_x < 16384 ? (int) client->maximum_resolution_x : 0;
        host->wish.height = client->maximum_resolution_y < 16384 ? (int) client->maximum_resolution_y : 0;
        if (client->maximum_framerate_denominator) {
            uint32_t rate = (client->maximum_framerate_numerator + client->maximum_framerate_denominator / 2) / client->maximum_framerate_denominator;
            host->wish.framerate = rate < 1000 ? (int) rate : 0;
        }
        host->wish.kilobits = client->maximum_bitrate_kbps > 0 ? client->maximum_bitrate_kbps : 0;
    }
    // What the PC asked for goes back to it, with fields this library does not know
    CNegotiationSetConfigMsg answer = CNEGOTIATION_SET_CONFIG_MSG__INIT;
    answer.config = &config;
    answer.streaming_client_config = asked->streaming_client_config;
    answer.streaming_client_caps = asked->streaming_client_caps;
    host->stage = CONFIGURED;
    Say(host, k_EStreamControlNegotiationSetConfig, &answer);
}

static void Start(Host *host) {
    host->stage = STREAMING;
    CSetActivityMsg activity = CSET_ACTIVITY_MSG__INIT;
    activity.has_activity = activity.has_appid = activity.has_gameid = true;
    activity.activity = k_EStreamActivityGame;
    activity.appid = (uint32_t) host->config.game;
    activity.gameid = host->config.game;
    activity.game_name = host->title;
    Say(host, k_EStreamControlSetActivity, &activity);
    CSetTitleMsg title = CSET_TITLE_MSG__INIT;
    title.text = host->title;
    Say(host, k_EStreamControlSetTitle, &title);
    host->callbacks.started(host->context, &host->wish);
}

#define READ(name, type, function, code) do { \
    type *name = function##__unpack(NULL, length, data); \
    if (name) { code; function##__free_unpacked(name, NULL); } \
} while (0)

static void Message(Host *host, int type, const uint8_t *data, size_t length) {
    Stage stage = host->stage;
    if (stage < SIGNED_IN) {
        if (stage == WAITING) return;
        if (type == k_EStreamControlClientHandshake) {
            CServerHandshakeMsg answer = CSERVER_HANDSHAKE_MSG__INIT;
            CStreamingServerHandshakeInfo info = CSTREAMING_SERVER_HANDSHAKE_INFO__INIT;
            info.has_mtu = true;
            info.mtu = MTU;
            answer.info = &info;
            Say(host, k_EStreamControlServerHandshake, &answer);
        } else if (type == k_EStreamControlAuthenticationRequest) {
            READ(request, CAuthenticationRequestMsg, cauthentication_request_msg, SignIn(host, request));
        }
        return;
    }
    if (stage == SIGNED_IN) {
        if (type == k_EStreamControlNegotiationSetConfig) READ(asked, CNegotiationSetConfigMsg, cnegotiation_set_config_msg, Configure(host, asked));
        return;
    }
    if (type == k_EStreamControlNegotiationComplete && stage == CONFIGURED) {
        Start(host);
        return;
    }
    if (type == k_EStreamControlQuitRequest || type == k_EStreamControlStopRequest) {
        End(host);
        return;
    }
    if (!host->config.input) return;
    switch (type) {
        case k_EStreamControlInputMouseMotion:
            READ(m, CInputMouseMotionMsg, cinput_mouse_motion_msg, {
                if (m->has_x_normalized || m->has_y_normalized) Place(host, m->x_normalized, m->y_normalized);
                else if (m->dx || m->dy) host->callbacks.move(host->context, m->dx, m->dy);
            });
            break;
        case k_EStreamControlInputMouseWheel:
            READ(m, CInputMouseWheelMsg, cinput_mouse_wheel_msg, {
                int way = (int) m->direction;
                if (way == 3 || way == 4) host->callbacks.mouse(host->context, 0x1000, way == 4 ? 120 : -120);
                else host->callbacks.mouse(host->context, 0x800, way < 0 ? -120 : 120);
            });
            break;
        case k_EStreamControlInputMouseDown:
            READ(m, CInputMouseDownMsg, cinput_mouse_down_msg, Button(host, (int) m->button, true));
            break;
        case k_EStreamControlInputMouseUp:
            READ(m, CInputMouseUpMsg, cinput_mouse_up_msg, Button(host, (int) m->button, false));
            break;
        case k_EStreamControlInputKeyDown:
            READ(m, CInputKeyDownMsg, cinput_key_down_msg, {
                int key = VirtualKey(m->scancode);
                if (key) host->callbacks.key(host->context, key, true);
            });
            break;
        case k_EStreamControlInputKeyUp:
            READ(m, CInputKeyUpMsg, cinput_key_up_msg, {
                int key = VirtualKey(m->scancode);
                if (key) host->callbacks.key(host->context, key, false);
            });
            break;
        case k_EStreamControlRemoteHID:
            READ(m, CRemoteHIDMsg, cremote_hidmsg, Controllers(host, m));
            break;
        default: break;
    }
}

static void Assembled(Host *host, uint8_t *data, size_t length) {
    if (length < 1) return;
    int type = data[0];
    if (type == k_EStreamControlClientHandshake || type == k_EStreamControlAuthenticationRequest) {
        Message(host, type, data + 1, length - 1);
        return;
    }
    // Nothing else counts before the sign-in or without the session's key. The packets are in order and each only once,
    // so the numbers inside have nothing to add but this: they never go back
    if (host->stage < SIGNED_IN || length < 1 + 16 + 16) return;
    uint8_t *plain = malloc(length), sign[16], differs = 0;
    size_t size = length;
    if (IHS_CryptoSymmetricDecryptWithIV(data + 17, length - 17, data + 1, 16, host->config.key, host->config.keyLength, plain, &size) == 0 && size >= 8) {
        CCHmac(kCCHmacAlgMD5, host->config.key, host->config.keyLength, plain, size, sign);
        for (int i = 0; i < 16; i++) differs |= sign[i] ^ data[1 + i];
        if (!differs) Message(host, type, plain + 8, size - 8);
    }
    free(plain);
}

#pragma mark - Receiving

static void Empty(Host *host) {
    for (int i = 0; i < WINDOW; i++) free(host->window[i].data);
    memset(host->window, 0, sizeof(host->window));
}

static void Control(Host *host, int type, int16_t parts, uint16_t id, const uint8_t *body, size_t length) {
    int16_t ahead = (int16_t) (id - host->expected);
    if (ahead >= WINDOW) return; // not confirmed: it comes again
    if (ahead >= 0 && !host->window[id % WINDOW].used) {
        Piece *piece = &host->window[id % WINDOW];
        *piece = (Piece) {.used = true, .part = type == RELIABLE_PART, .parts = parts, .id = id, .length = length, .data = malloc(length + 1)};
        memcpy(piece->data, body, length);
    }
    uint8_t stamp[4];
    Put32(stamp, Stamp());
    pthread_mutex_lock(&host->lock);
    SendPacket(host, ACK, 1, 0, id, stamp, sizeof(stamp));
    pthread_mutex_unlock(&host->lock);

    for (;;) {
        Piece *head = &host->window[host->expected % WINDOW];
        if (!head->used) return;
        int count = head->part || head->parts < 0 ? 1 : 1 + head->parts;
        if (count > WINDOW) count = 1;
        size_t total = 0;
        for (int i = 0; i < count; i++) {
            const Piece *piece = &host->window[(uint16_t) (host->expected + i) % WINDOW];
            if (!piece->used) return;
            total += piece->length;
        }
        bool whole = !head->part;
        uint8_t *data = malloc(total + 1);
        size_t at = 0;
        for (int i = 0; i < count; i++) {
            Piece *piece = &host->window[(uint16_t) (host->expected + i) % WINDOW];
            memcpy(data + at, piece->data, piece->length);
            at += piece->length;
            free(piece->data);
            memset(piece, 0, sizeof(*piece));
        }
        host->expected = (uint16_t) (host->expected + count);
        if (whole) Assembled(host, data, total);
        free(data);
        if (host->stage == ENDED) return;
    }
}

static void Ping(Host *host, const uint8_t *body, size_t length) {
    if (length < 5 || body[0] != k_EStreamDiscoveryPingRequest || Get32(body + 1) > length - 5) return;
    CDiscoveryPingRequest *request = cdiscovery_ping_request__unpack(NULL, Get32(body + 1), body + 5);
    if (!request) return;
    CDiscoveryPingResponse response = CDISCOVERY_PING_RESPONSE__INIT;
    response.has_sequence = response.has_packet_size_received = true;
    response.sequence = request->sequence;
    response.packet_size_received = (uint32_t) (HEADER + length);
    uint8_t answer[PIECE];
    memset(answer, 0xfe, sizeof(answer));
    answer[0] = k_EStreamDiscoveryPingResponse;
    size_t size = cdiscovery_ping_response__pack(&response, answer + 5);
    Put32(answer + 1, (uint32_t) size);
    size += 5;
    if (request->packet_size_requested > HEADER + size) {
        size = request->packet_size_requested - HEADER;
        if (size > sizeof(answer)) size = sizeof(answer);
    }
    pthread_mutex_lock(&host->lock);
    SendPacket(host, UNCONNECTED, 0, 0, 0, answer, size);
    pthread_mutex_unlock(&host->lock);
    cdiscovery_ping_request__free_unpacked(request, NULL);
}

static void Received(Host *host, const struct sockaddr_in *from, const uint8_t *p, size_t length) {
    if (length < HEADER) return;
    int type = p[0] & 0x7f, channel = p[4];
    size_t size = length - HEADER;
    if (p[0] & 0x80) {
        if (size < 4) return;
        size -= 4;
        if (IHS_CRC32C(p, HEADER + size) != Get32(p + HEADER + size)) return;
    }
    const uint8_t *body = p + HEADER;
    bool known = host->stage != WAITING && from->sin_addr.s_addr == host->peer.sin_addr.s_addr && from->sin_port == host->peer.sin_port;
    if (type == CONNECT) {
        // Anyone may knock until someone has signed in
        static const uint8_t knock[4] = {0xc7, 0x3d, 0x8f, 0x3c};
        if (size < 4 || memcmp(body, knock, 4) != 0 || (host->stage >= SIGNED_IN && !known)) return;
        pthread_mutex_lock(&host->lock);
        if (!known || host->theirs != p[2]) {
            if (host->stage >= SIGNED_IN) {
                pthread_mutex_unlock(&host->lock);
                return;
            }
            host->peer = *from;
            host->theirs = p[2];
            while (host->pending) {
                Pending *next = host->pending->next;
                free(host->pending);
                host->pending = next;
            }
            Empty(host);
            host->expected = 0;
            host->stage = CONNECTED;
        }
        uint8_t stamp[4];
        Put32(stamp, Stamp());
        SendPacket(host, CONNECT_ACK, 0, 0, Get16(p + 7), stamp, sizeof(stamp));
        pthread_mutex_unlock(&host->lock);
        host->heard = Now();
        return;
    }
    if (!known) return;
    if (type == UNCONNECTED) {
        host->heard = Now();
        Ping(host, body, size);
        return;
    }
    if (p[2] != host->theirs || p[3] != host->mine) return;
    host->heard = Now();
    if (type == DISCONNECT) {
        End(host);
    } else if (type == ACK) {
        Confirmed(host, channel, Get16(p + 7));
    } else if (type == RELIABLE || type == RELIABLE_PART) {
        if (channel == 1) {
            Control(host, type, (int16_t) Get16(p + 5), Get16(p + 7), body, size);
        } else {
            uint8_t stamp[4];
            Put32(stamp, Stamp());
            pthread_mutex_lock(&host->lock);
            SendPacket(host, ACK, channel, 0, Get16(p + 7), stamp, sizeof(stamp));
            pthread_mutex_unlock(&host->lock);
        }
    } else if (type == UNRELIABLE && channel == PICTURE && size >= 1 && body[0] == k_EStreamDataLost && host->stage == STREAMING) {
        host->callbacks.keyframe(host->context);
    }
}

static void *Run(void *argument) {
    Host *host = argument;
    pthread_setname_np("Steam stream host");
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
    uint8_t packet[2048];
    uint64_t alive = 0;
    while (!host->stop && host->stage != ENDED) {
        struct pollfd wait = {.fd = host->socket, .events = POLLIN};
        if (poll(&wait, 1, 20) > 0) {
            struct sockaddr_in from;
            socklen_t size = sizeof(from);
            ssize_t length = recvfrom(host->socket, packet, sizeof(packet), 0, (struct sockaddr *) &from, &size);
            if (length > 0 && size == sizeof(from)) Received(host, &from, packet, (size_t) length);
        }
        uint64_t now = Now();
        if (host->stage == ENDED) break;
        if (host->stage == WAITING ? now - host->opened > 45000 : now - host->heard > (host->stage == STREAMING ? 10000 : 20000)) {
            End(host);
            break;
        }
        if (host->stage != WAITING) Repeat(host);
        if (host->stage == STREAMING && now - alive >= 5000) {
            alive = now;
            CKeepAliveMsg message = CKEEP_ALIVE_MSG__INIT;
            Say(host, k_EStreamControlKeepAlive, &message);
        }
    }
    return NULL;
}

#pragma mark - For the rest of Crystall

Host *HostCreate(const HostConfig *config, const HostCallbacks *callbacks, void *context) {
    if (config->keyLength != 16 && config->keyLength != 32) return NULL;
    Host *host = calloc(1, sizeof(Host));
    host->config = *config;
    host->callbacks = *callbacks;
    host->context = context;
    strlcpy(host->title, config->title ?: "Crystall", sizeof(host->title));
    host->config.title = NULL;
    host->socket = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in here = {.sin_family = AF_INET, .sin_port = htons(config->port)};
    socklen_t size = sizeof(here);
    int large = 1 << 20, one = 1;
    if (host->socket < 0 || bind(host->socket, (struct sockaddr *) &here, sizeof(here)) != 0
        || getsockname(host->socket, (struct sockaddr *) &here, &size) != 0) {
        if (host->socket >= 0) close(host->socket);
        free(host);
        return NULL;
    }
    setsockopt(host->socket, SOL_SOCKET, SO_SNDBUF, &large, sizeof(large));
    setsockopt(host->socket, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    host->port = ntohs(here.sin_port);
    host->mine = (uint8_t) (1 + arc4random_uniform(255));
    host->opened = host->heard = Now();
    pthread_mutex_init(&host->lock, NULL);
    if (pthread_create(&host->thread, NULL, Run, host) != 0) {
        close(host->socket);
        free(host);
        return NULL;
    }
    return host;
}

uint16_t HostPort(const Host *host) { return host->port; }

void HostDestroy(Host *host) {
    host->stop = true;
    pthread_join(host->thread, NULL);
    if (host->stage != WAITING) {
        for (int i = 0; i < 3; i++) SendPacket(host, DISCONNECT, 0, 0, 0, (const uint8_t *) "", 0);
    }
    close(host->socket);
    Empty(host);
    for (int i = 0; i < PADS; i++) free(host->pads[i].path);
    while (host->pending) {
        Pending *next = host->pending->next;
        free(host->pending);
        host->pending = next;
    }
    pthread_mutex_destroy(&host->lock);
    free(host);
}

void HostStartVideo(Host *host, int width, int height) {
    if (host->stage != STREAMING) return;
    CStartVideoDataMsg message = CSTART_VIDEO_DATA_MSG__INIT;
    message.channel = PICTURE;
    message.has_codec = message.has_width = message.has_height = true;
    message.codec = k_EStreamVideoCodecH264;
    message.width = (uint32_t) width;
    message.height = (uint32_t) height;
    Say(host, k_EStreamControlStartVideoData, &message);
}

void HostStartAudio(Host *host, int rate, int channels) {
    if (host->stage != STREAMING) return;
    CStartAudioDataMsg message = CSTART_AUDIO_DATA_MSG__INIT;
    message.channel = SOUND;
    message.has_codec = message.has_frequency = message.has_channels = true;
    message.codec = k_EStreamAudioCodecOpus;
    message.frequency = (uint32_t) rate;
    message.channels = (uint32_t) channels;
    Say(host, k_EStreamControlStartAudioData, &message);
    pthread_mutex_lock(&host->lock);
    host->audio = true;
    pthread_mutex_unlock(&host->lock);
}

// What every piece of data starts with: its kind, number, time, and the input it answers (none)
static uint8_t *Data(Host *host, int channel, uint8_t *p) {
    memset(p, 0, 13);
    p[0] = k_EStreamDataPacket;
    Put16(p + 1, host->frame[channel]++);
    Put32(p + 3, Stamp());
    return p + 13;
}

void HostSendVideo(Host *host, const uint8_t *data, size_t length, bool keyframe) {
    if (host->stage != STREAMING || !length) return;
    static const uint8_t zero[16];
    uint8_t *body = malloc(13 + 7 + length + 16);
    size_t sealed = length + 16;
    if (IHS_CryptoSymmetricEncryptWithIV(data, length, zero, 16, host->config.key, host->config.keyLength, false, body + 20, &sealed) == 0) {
        pthread_mutex_lock(&host->lock);
        uint8_t *p = Data(host, PICTURE, body);
        // One part, which is the whole picture (0x04, 0x08), encrypted (0x20)
        Put16(p, host->pictures++);
        p[2] = (uint8_t) (0x2c | (keyframe ? 0x10 : 0));
        Put32(p + 3, 0);
        SendFrame(host, false, PICTURE, body, 20 + sealed);
        pthread_mutex_unlock(&host->lock);
    }
    free(body);
}

void HostSendAudio(Host *host, const uint8_t *opus, size_t length) {
    uint8_t body[PIECE];
    if (host->stage != STREAMING || !length || length > sizeof(body) - 13) return;
    pthread_mutex_lock(&host->lock);
    if (host->audio) {
        memcpy(Data(host, SOUND, body), opus, length);
        SendFrame(host, false, SOUND, body, 13 + length);
    }
    pthread_mutex_unlock(&host->lock);
}

void HostSetPointer(Host *host, bool shown, float x, float y) {
    if (host->stage != STREAMING) return;
    pthread_mutex_lock(&host->lock);
    bool same = host->pointerKnown && host->pointerShown == shown;
    host->pointerKnown = true;
    host->pointerShown = shown;
    if (!same && shown) {
        CShowCursorMsg message = CSHOW_CURSOR_MSG__INIT;
        message.has_x_normalized = message.has_y_normalized = true;
        message.x_normalized = Part(x);
        message.y_normalized = Part(y);
        SendMessage(host, k_EStreamControlShowCursor, &message);
    } else if (!same) {
        CHideCursorMsg message = CHIDE_CURSOR_MSG__INIT;
        SendMessage(host, k_EStreamControlHideCursor, &message);
    }
    pthread_mutex_unlock(&host->lock);
}
