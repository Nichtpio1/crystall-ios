#include "pad.h"
#include <os/lock.h>
#include <stdlib.h>
#include <string.h>
#include "client/client_pri.h"
#include "hid/device.h"
#include "hid/provider.h"
#include "ihs_buffer.h"
#include "ihs_enumeration.h"
#include "protobuf/pb_utils.h"
#include "session/session_pri.h"

static const char *const PATH = "crystall://pad";

// What the PC's Steam reads (the layout of SDL's controllers in Steam's streaming)
typedef struct __attribute__((__packed__)) {
    int16_t axes[6];
    uint32_t flags;
    uint16_t buttons;
    uint8_t padding1[9];
    uint8_t version;
    int16_t gyro[3], accel[3], touch[2];
    uint8_t padding2[4];
} Report;
_Static_assert(sizeof(Report) == 48, "");

typedef struct {
    IHS_HIDDevice base;
    Report previous;
    uint8_t version;
    bool started; // the PC has asked for reports
} Pad;

static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static PadState now;
static bool opened;

void PadSet(PadState state) {
    os_unfair_lock_lock(&lock);
    now = state;
    os_unfair_lock_unlock(&lock);
}

bool PadOpened(void) {
    os_unfair_lock_lock(&lock);
    bool is = opened;
    os_unfair_lock_unlock(&lock);
    return is;
}

static void SetOpened(bool is) {
    os_unfair_lock_lock(&lock);
    opened = is;
    os_unfair_lock_unlock(&lock);
}

static int16_t Axis(float value) {
    return (int16_t) ((value < -1 ? -1 : value > 1 ? 1 : value) * 32767);
}

static Report Current(const Pad *pad) {
    os_unfair_lock_lock(&lock);
    PadState s = now;
    os_unfair_lock_unlock(&lock);
    Report report = {.axes = {Axis(s.lx), Axis(-s.ly), Axis(s.rx), Axis(-s.ry), Axis(s.lt), Axis(s.rt)},
                     .buttons = (uint16_t) s.buttons, .version = pad->version};
    return report;
}

#pragma mark - The gamepad

static IHS_HIDDevice *Alloc(const IHS_HIDDeviceClass *cls) {
    Pad *pad = calloc(1, sizeof(Pad));
    pad->base.cls = cls;
    return &pad->base;
}

static void Free(IHS_HIDDevice *device) { free(device); }

static void Opened(IHS_HIDDevice *device) { (void) device; SetOpened(true); }

static void Close(IHS_HIDDevice *device) { (void) device; SetOpened(false); }

static int Write(IHS_HIDDevice *device, const uint8_t *data, size_t length) {
    // 9: how reports have to look. The rest (rumble, lights) has nothing to do here
    if (length >= 2 && data[0] == 0x09) ((Pad *) device)->version = data[1];
    return 0;
}

static int Read(IHS_HIDDevice *device, IHS_Buffer *out, size_t length, uint32_t timeout) {
    (void) device;
    (void) timeout;
    IHS_BufferFillMem(out, 0, 0, length);
    return (int) length;
}

static int SendFeature(IHS_HIDDevice *device, const uint8_t *data, size_t length) {
    (void) device;
    (void) data;
    (void) length;
    return -1;
}

static int GetFeature(IHS_HIDDevice *device, const uint8_t *number, size_t numberLength, IHS_Buffer *out, size_t length) {
    (void) device;
    (void) length;
    if (numberLength < 1) return -1;
    switch (number[0]) {
        case 0x02: { // battery: unknown
            const uint8_t answer[2] = {number[0], 0xff};
            IHS_BufferWriteMem(out, 0, answer, 2);
            return 0;
        }
        case 0x04: { // valid, not XInput, an Xbox 360 controller (31), no player number, not raw HID
            const uint8_t answer[21] = {number[0], 1, 0, 31, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 0};
            IHS_BufferWriteMem(out, 0, answer, sizeof(answer));
            return 0;
        }
        case 0x07: { // no serial number
            const uint8_t answer[2] = {number[0], 0};
            IHS_BufferWriteMem(out, 0, answer, 2);
            return 0;
        }
        default:
            return -1;
    }
}

static int Text(IHS_HIDDevice *device, IHS_Buffer *out) {
    (void) device;
    IHS_BufferWriteMem(out, 0, (const uint8_t *) "", 1);
    return 0;
}

static void SendFull(IHS_HIDDevice *device) {
    Pad *pad = (Pad *) device;
    IHS_HIDDeviceLock(device);
    Report report = Current(pad);
    IHS_HIDDeviceReportAddFull(device, (const uint8_t *) &report, sizeof(report));
    pad->previous = report;
    IHS_HIDDeviceUnlock(device);
}

static int StartReports(IHS_HIDDevice *device, size_t length) {
    (void) length;
    IHS_HIDDeviceLock(device);
    ((Pad *) device)->started = true;
    IHS_HIDDeviceUnlock(device);
    SendFull(device);
    return 0;
}

static int FullReport(IHS_HIDDevice *device) {
    SendFull(device);
    return 0;
}

static int Disconnect(IHS_HIDDevice *device, int method, const uint8_t *data, size_t length) {
    (void) device;
    (void) method;
    (void) data;
    (void) length;
    return 0;
}

// 125 times a second, with the device locked
static int Poll(IHS_HIDDevice *device) {
    Pad *pad = (Pad *) device;
    // The PC builds on a full report, which has to be the first one
    if (!pad->started) return 0;
    Report report = Current(pad);
    if (memcmp(&report, &pad->previous, sizeof(report)) == 0) return 0;
    IHS_HIDDeviceReportAddDelta(device, (const uint8_t *) &pad->previous, (const uint8_t *) &report, sizeof(report));
    pad->previous = report;
    return 1;
}

static const IHS_HIDDeviceClass PadClass = {
    .alloc = Alloc, .free = Free, .opened = Opened, .close = Close, .write = Write, .read = Read,
    .sendFeatureReport = SendFeature, .getFeatureReport = GetFeature,
    .getVendorString = Text, .getProductString = Text, .getSerialNumberString = Text,
    .startInputReports = StartReports, .requestFullReport = FullReport, .requestDisconnect = Disconnect,
    .poll = Poll,
};

#pragma mark - The list of gamepads: always this one

static IHS_HIDProvider *ProviderAlloc(const IHS_HIDProviderClass *cls) {
    IHS_HIDProvider *provider = calloc(1, sizeof(IHS_HIDProvider));
    provider->cls = cls;
    return provider;
}

static void ProviderFree(IHS_HIDProvider *provider) { free(provider); }

static bool Supports(IHS_HIDProvider *provider, const char *path) {
    (void) provider;
    return strcmp(path, PATH) == 0;
}

static IHS_HIDDevice *Open(IHS_HIDProvider *provider, const char *path) {
    return Supports(provider, path) ? IHS_HIDDeviceCreate(&PadClass) : NULL;
}

static bool HasChange(IHS_HIDProvider *provider) {
    (void) provider;
    return false;
}

static IHS_Enumeration *Enumerate(IHS_HIDProvider *provider) {
    (void) provider;
    static int one;
    return IHS_EnumerationArrayCreate(&one, sizeof(one), 1, NULL);
}

static void Info(IHS_HIDProvider *provider, IHS_Enumeration *enumeration, IHS_HIDDeviceInfo *info) {
    (void) provider;
    (void) enumeration;
    info->path = PATH;
    info->product_string = "Xbox 360 Controller";
    info->vendor_id = 0x045e;
    info->product_id = 0x028e;
    info->product_version = 0x0114;
}

static const IHS_HIDProviderClass ProviderClass = {
    .alloc = ProviderAlloc, .free = ProviderFree, .supportsDevice = Supports, .openDevice = Open,
    .hasChange = HasChange, .enumerateDevices = Enumerate, .deviceInfo = Info,
};

IHS_HIDProvider *PadProviderCreate(void) {
    SetOpened(false);
    PadSet((PadState) {0});
    return IHS_SessionHIDProviderCreate(&ProviderClass);
}

void PadProviderDestroy(IHS_HIDProvider *provider) { IHS_SessionHIDProviderDestroy(provider); }

#pragma mark - Finding the PC

bool AskHost(IHS_Client *client, const IHS_SocketAddress *address) {
    CMsgRemoteClientBroadcastDiscovery discovery = CMSG_REMOTE_CLIENT_BROADCAST_DISCOVERY__INIT;
    PROTOBUF_C_SET_VALUE(discovery, seq_num, 1);
    return IHS_ClientSend(client, *address, k_ERemoteClientBroadcastMsgDiscovery, (ProtobufCMessage *) &discovery);
}

void StopSession(IHS_Session *session) { IHS_SessionInterrupt(session); }
