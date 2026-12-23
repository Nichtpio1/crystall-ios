// Checks the parts of Steam streaming that Crystall brings itself (see scripts/steam_stream.sh)
#include <Security/Security.h>
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "crypto.h"
#include "pad.h"

uint64_t CrystallStreamGame = 1928870;

#define CHECK(what) do { if (!(what)) { printf("FAILED: %s (line %d)\n", #what, __LINE__); exit(1); } } while (0)

static void Save(const char *name, const uint8_t *data, size_t length) {
    FILE *file = fopen(name, "wb");
    fwrite(data, 1, length, file);
    fclose(file);
}

static volatile int found, finished, requested;
static void Discovered(IHS_Client *client, const IHS_HostInfo *host, void *context) {
    CHECK(strcmp(host->hostname, "PC") == 0 && host->clientId == 5);
    found = 1;
}
static void Finalized(IHS_Session *session, void *context) { finished = 1; }

void TestHost(void);
void TestSender(void);

static void TestRSA(const char *keyFile, const char *saved) {
    uint8_t publicKey[384], out[512];
    memset(publicKey, 0xa5, sizeof(publicKey)); // the library's buffer is bigger than the key
    FILE *file = fopen(keyFile, "rb");
    CHECK(file && fread(publicKey, 1, sizeof(publicKey), file) > 0);
    fclose(file);
    size_t n = sizeof(out);
    CHECK(IHS_CryptoRSAEncrypt((const uint8_t *) "for the PC\n", 11, publicKey, sizeof(publicKey), out, &n) == 0 && n == 256);
    Save(saved, out, n);

    // Whether Apple's own encryption takes the key (for information)
    CFDataRef data = CFDataCreate(NULL, publicKey + 24, 4 + (publicKey[26] << 8 | publicKey[27]));
    CFDataRef plain = CFDataCreate(NULL, (const UInt8 *) "for the PC\n", 11);
    const void *names[] = {kSecAttrKeyType, kSecAttrKeyClass}, *values[] = {kSecAttrKeyTypeRSA, kSecAttrKeyClassPublic};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, names, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    SecKeyRef key = SecKeyCreateWithData(data, attributes, NULL);
    CFDataRef encrypted = key ? SecKeyCreateEncryptedData(key, kSecKeyAlgorithmRSAEncryptionOAEPSHA1, plain, NULL) : NULL;
    printf("::notice::Apple's encryption with %s: key %s, encryption %s\n", keyFile, key ? "taken" : "refused", encrypted ? "works" : "fails");
    if (encrypted) CFRelease(encrypted);
    if (key) CFRelease(key);
    CFRelease(attributes);
    CFRelease(plain);
    CFRelease(data);
}

int main(void) {
    uint8_t key[32], iv[16], out[512], back[512], data[100];
    memset(key, 7, sizeof(key));
    memset(iv, 9, sizeof(iv));
    for (int i = 0; i < 100; i++) data[i] = (uint8_t) i;
    for (size_t length = 0; length <= 100; length++) {
        size_t n = sizeof(out), m = sizeof(back);
        CHECK(IHS_CryptoSymmetricEncrypt(data, length, key, 32, out, &n) == 0);
        CHECK(n == 16 + (length / 16 + 1) * 16);
        CHECK(IHS_CryptoSymmetricDecrypt(out, n, key, 32, back, &m) == 0);
        CHECK(m == length && memcmp(back, data, length) == 0);
    }
    // The device token has to fit exactly
    size_t n = 32;
    CHECK(IHS_CryptoSymmetricEncrypt(data, 8, key, 32, out, &n) == 0 && n == 32);
    n = 31;
    CHECK(IHS_CryptoSymmetricEncrypt(data, 8, key, 32, out, &n) != 0);
    n = sizeof(out);
    CHECK(IHS_CryptoSymmetricEncryptWithIV((const uint8_t *) "a message\n", 10, iv, 16, key, 32, false, out, &n) == 0);
    Save("aes.bin", out, n);
    out[n - 1] ^= 1;
    size_t m = sizeof(back);
    CHECK(IHS_CryptoSymmetricDecryptWithIV(out, n, iv, 16, key, 32, back, &m) != 0);

    // A usual key, and one with the exponent of Steam's
    TestRSA("public.der", "rsa.bin");
    TestRSA("public17.der", "rsa17.bin");

    // A stand-in for the PC: answers the question for PCs, then takes the request to stream
    int pc = socket(AF_INET, SOCK_DGRAM, 0);
    struct sockaddr_in here = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)}, from;
    CHECK(bind(pc, (struct sockaddr *) &here, sizeof(here)) == 0);
    socklen_t size = sizeof(here);
    getsockname(pc, (struct sockaddr *) &here, &size);
    struct timeval wait = {5, 0};
    setsockopt(pc, SOL_SOCKET, SO_RCVTIMEO, &wait, sizeof(wait));

    IHS_Init();
    IHS_ClientConfig config = {.deviceId = 1234, .secretKey = key, .deviceName = "Test"};
    static const IHS_ClientDiscoveryCallbacks discovery = {.discovered = Discovered};
    IHS_Client *client = IHS_ClientCreate(&config);
    IHS_ClientSetDiscoveryCallbacks(client, &discovery, NULL);
    usleep(200000);
    IHS_SocketAddress address = {.port = ntohs(here.sin_port)};
    address.ip.v4.family = IHS_IPAddressFamilyIPv4;
    memcpy(address.ip.v4.data, &here.sin_addr, 4);
    CHECK(AskHost(client, &address));
    size = sizeof(from);
    CHECK(recvfrom(pc, back, sizeof(back), 0, (struct sockaddr *) &from, &size) > 12);
    // client_id 5, "status"; version 8, hostname "PC"
    const uint8_t answer[] = {0xff, 0xff, 0xff, 0xff, 0x21, 0x4c, 0x5f, 0xa0, 4, 0, 0, 0, 0x08, 5, 0x10, 1,
                              6, 0, 0, 0, 0x08, 8, 0x22, 2, 'P', 'C'};
    sendto(pc, answer, sizeof(answer), 0, (struct sockaddr *) &from, size);
    for (int i = 0; i < 100 && !found; i++) usleep(20000);
    CHECK(found);

    // The request has to name the game (field "gameid")
    IHS_HostInfo host = {.clientId = 5, .address = address, .universe = IHS_SteamUniversePublic};
    IHS_StreamingRequest request = {.streamingEnable = {true, true, true}, .audioChannelCount = 2};
    CHECK(IHS_ClientStreamingRequest(client, &host, &request));
    ssize_t length = recvfrom(pc, back, sizeof(back), 0, NULL, NULL);
    CHECK(length > 12);
    const uint8_t game[] = {0xa6, 0xdd, 0x75}; // 1928870 as a protobuf number
    CHECK(memmem(back, length, game, sizeof(game)) != NULL);
    IHS_ClientStop(client);
    IHS_ClientThreadedJoin(client);
    IHS_ClientDestroy(client);

    // A session with a PC that never answers can be ended
    IHS_SessionInfo info = {.address = address, .sessionKeyLen = 32, .steamId = 1};
    static const IHS_StreamSessionCallbacks callbacks = {.finalized = Finalized};
    IHS_Session *session = IHS_SessionCreate(&config, &info);
    IHS_SessionSetSessionCallbacks(session, &callbacks, NULL);
    IHS_HIDProvider *pads = PadProviderCreate();
    IHS_SessionHIDAddProvider(session, pads);
    CHECK(IHS_SessionConnect(session));
    CHECK(recvfrom(pc, back, sizeof(back), 0, NULL, NULL) > 0);
    PadSet((PadState) {.lx = 1, .buttons = 1 << PAD_A});
    IHS_SessionHIDNotifyDeviceChange(session);
    usleep(500000);
    IHS_SessionDisconnect(session);
    usleep(500000);
    if (!finished) StopSession(session);
    for (int i = 0; i < 250 && !finished; i++) usleep(20000);
    CHECK(finished);
    IHS_SessionThreadedJoin(session);
    IHS_SessionDestroy(session);
    PadProviderDestroy(pads);
    TestHost();
    TestSender();
    printf("All checks passed\n");
    return 0;
}
