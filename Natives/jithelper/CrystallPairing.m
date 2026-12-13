// CrystallPairing.framework: pairs the device with Crystall itself, so built-in JIT needs no computer
// (iOS 27 and newer: the device pairs with a "pairable host" it finds on the network, the way it
// pairs with a Mac).
//
// Crystall announces itself as such a host with Bonjour (_remotepairing-pairable-host._tcp, through
// iOS's own mDNSResponder, so only the Local Network permission is needed) and waits for the device
// to connect: the user taps Crystall in Settings > Privacy & Security > Developer Mode and types the
// 6-digit code. idevice (https://github.com/jkcoxson/idevice, MIT, the build StikJIT ships) runs the
// pairing itself and returns an RPPairing file, the kind StikJIT reads.
//
// Built by scripts/jit_helper.sh into Crystall.app/Frameworks and loaded by Natives/CrystallBuiltInJIT.m
// with dlopen only when pairing is asked for; if it could not be built, Crystall only lacks pairing.

#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <poll.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

// The few idevice functions used here (idevice.h from StikJIT's repository)
typedef struct IdeviceFfiError {
    int32_t code;
    int32_t sub_code;
    const char *message;
} IdeviceFfiError;
struct PairableHostHandle;
struct RpPairingFileHandle;
struct RpPairingPeerDeviceC;
extern IdeviceFfiError *pairable_host_prepare(const char *name, const char *model, bool allows_pinless_pairing,
    struct PairableHostHandle **out_handle, char **out_service_id, uint8_t **out_txt_data, uintptr_t *out_txt_len,
    uint8_t *out_host_alt_irk);
extern IdeviceFfiError *pairable_host_accept_fd(struct PairableHostHandle *handle, int32_t fd,
    void (*pin_cb)(const char *pin, void *context), void *ctx,
    struct RpPairingPeerDeviceC **out_peer_device, struct RpPairingFileHandle **out_pairing_file);
extern void pairable_host_free(struct PairableHostHandle *handle);
extern IdeviceFfiError *rp_pairing_file_to_bytes(struct RpPairingFileHandle *handle, uint8_t **out_data, uintptr_t *out_len);
extern void rp_pairing_file_free(struct RpPairingFileHandle *handle);
extern void idevice_string_free(char *string);
extern void idevice_data_free(uint8_t *data, uintptr_t len);
extern void idevice_error_free(IdeviceFfiError *err);

static NSString *CPTakeError(IdeviceFfiError *err, NSString *what) {
    if (!err) return what;
    NSString *detail = err->message ? [NSString stringWithUTF8String:err->message] : nil;
    NSString *text = [NSString stringWithFormat:@"%@ (%d%@%@)", what, err->code, detail.length ? @": " : @"", detail ?: @""];
    idevice_error_free(err);
    return text;
}

@interface CPServiceDelegate : NSObject <NSNetServiceDelegate>
@property(atomic, copy) NSString *failure;
@property(atomic) BOOL published;
@end
@implementation CPServiceDelegate
- (void)netServiceDidPublish:(NSNetService *)sender {
    self.published = YES;
}
- (void)netService:(NSNetService *)sender didNotPublish:(NSDictionary<NSString *, NSNumber *> *)errorDict {
    self.failure = [NSString stringWithFormat:@"Bonjour did not announce Crystall (error %@). Allow Crystall in Settings > Privacy & Security > Local Network.",
        errorDict[NSNetServicesErrorCode]];
}
@end

// Hands the PIN to Crystall's block
static void CPPinCallback(const char *pin, void *context) {
    void (^status)(NSString *) = (__bridge void (^)(NSString *))context;
    if (status && pin) status([NSString stringWithUTF8String:pin]);
}

// Blocks until the device paired, it failed, or cancelled() said so (checked twice a second while
// waiting for the device). pin(code) is called with the code the user types on the device; ready()
// once Crystall can be found. Returns the RPPairing file's bytes, or nil and *errorText.
__attribute__((visibility("default")))
NSData *CrystallPairingRun(NSString *name, void (^ready)(void), void (^pin)(NSString *code),
                           BOOL (^cancelled)(void), NSString **errorText) {
    NSString *failure = nil;
    struct PairableHostHandle *host = NULL;
    char *serviceId = NULL;
    uint8_t *txt = NULL;
    uintptr_t txtLen = 0;
    uint8_t altIrk[16] = {0};
    int listener = -1, client = -1;
    __block NSNetService *service = nil;
    CPServiceDelegate *delegate = [CPServiceDelegate new];
    NSData *result = nil;

    do {
        IdeviceFfiError *err = pairable_host_prepare(name.UTF8String, NULL, false, &host, &serviceId, &txt, &txtLen, altIrk);
        if (err || !host || !serviceId) {
            failure = CPTakeError(err, @"Could not create Crystall's pairing identity");
            break;
        }

        // A TCP port for the device to connect to, on every address (IPv4 and IPv6)
        listener = socket(AF_INET6, SOCK_STREAM, 0);
        if (listener < 0) { failure = [NSString stringWithFormat:@"No socket (%s)", strerror(errno)]; break; }
        int no = 0, yes = 1;
        setsockopt(listener, IPPROTO_IPV6, IPV6_V6ONLY, &no, sizeof(no));
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
        struct sockaddr_in6 addr = {0};
        addr.sin6_len = sizeof(addr);
        addr.sin6_family = AF_INET6;
        addr.sin6_addr = in6addr_any;
        addr.sin6_port = 0;
        if (bind(listener, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(listener, 2) != 0) {
            failure = [NSString stringWithFormat:@"Could not listen for the device (%s)", strerror(errno)];
            break;
        }
        socklen_t len = sizeof(addr);
        getsockname(listener, (struct sockaddr *)&addr, &len);
        int port = ntohs(addr.sin6_port);

        // The TXT records idevice wants published: a plist dictionary
        NSMutableDictionary<NSString *, NSData *> *records = [NSMutableDictionary new];
        if (txt && txtLen) {
            NSData *plist = [NSData dataWithBytes:txt length:txtLen];
            id parsed = [NSPropertyListSerialization propertyListWithData:plist options:0 format:NULL error:nil];
            if ([parsed isKindOfClass:NSDictionary.class]) {
                [(NSDictionary *)parsed enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
                    if (![key isKindOfClass:NSString.class]) return;
                    if ([value isKindOfClass:NSData.class]) records[key] = value;
                    else if ([value isKindOfClass:NSString.class]) records[key] = [value dataUsingEncoding:NSUTF8StringEncoding];
                    else if ([value isKindOfClass:NSNumber.class]) records[key] = [[value stringValue] dataUsingEncoding:NSUTF8StringEncoding];
                }];
            }
        }
        NSString *instance = [NSString stringWithUTF8String:serviceId];
        // NSNetService needs a run loop: the main one
        dispatch_sync(dispatch_get_main_queue(), ^{
            service = [[NSNetService alloc] initWithDomain:@"local." type:@"_remotepairing-pairable-host._tcp." name:instance port:port];
            service.delegate = delegate;
            if (records.count) [service setTXTRecordData:[NSNetService dataFromTXTRecordDictionary:records]];
            [service publish];
        });

        // Wait for the device (up to 10 minutes)
        BOOL announced = NO;
        for (int i = 0; i < 1200 && client < 0; i++) {
            if (delegate.failure) { failure = delegate.failure; break; }
            if (!announced && delegate.published) {
                announced = YES;
                if (ready) ready();
            }
            if (cancelled && cancelled()) { failure = @"Cancelled."; break; }
            struct pollfd p = { .fd = listener, .events = POLLIN };
            if (poll(&p, 1, 500) > 0 && (p.revents & POLLIN)) {
                client = accept(listener, NULL, NULL);
            }
        }
        if (failure) break;
        if (client < 0) { failure = @"The device did not connect within 10 minutes."; break; }

        struct RpPairingFileHandle *file = NULL;
        err = pairable_host_accept_fd(host, client, CPPinCallback, (__bridge void *)pin, NULL, &file);
        if (err || !file) {
            failure = CPTakeError(err, @"Pairing failed");
            break;
        }
        uint8_t *bytes = NULL;
        uintptr_t count = 0;
        err = rp_pairing_file_to_bytes(file, &bytes, &count);
        if (err || !bytes || !count) {
            failure = CPTakeError(err, @"The new pairing file could not be saved");
        } else {
            result = [NSData dataWithBytes:bytes length:count];
            idevice_data_free(bytes, count);
        }
        rp_pairing_file_free(file);
    } while (0);

    if (service) {
        // Its delegate property does not keep the delegate alive: let go of it first
        NSNetService *done = service;
        dispatch_async(dispatch_get_main_queue(), ^{
            done.delegate = nil;
            [done stop];
        });
    }
    if (client >= 0) close(client);
    if (listener >= 0) close(listener);
    if (txt) idevice_data_free(txt, txtLen);
    if (serviceId) idevice_string_free(serviceId);
    if (host) pairable_host_free(host);
    if (!result && errorText) *errorText = failure ?: @"Pairing failed.";
    return result;
}
