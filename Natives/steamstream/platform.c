// What IHSlib needs from the system, for iOS: threads (pthread) and encryption (CommonCrypto, Security)
#define __STDC_WANT_LIB_EXT1__ 1 // memset_s
#include "crypto.h"
#include "ihs_thread.h"

#include <CommonCrypto/CommonCrypto.h>
#include <Security/Security.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

// The picture the PC is asked for. scripts/steam_stream.sh puts these into the library's negotiation
int CrystallStreamWidth = 1920, CrystallStreamHeight = 1080, CrystallStreamRate = 60, CrystallStreamKbps = 30000;

#pragma mark - Threads

struct IHS_Thread {
    pthread_t thread;
    IHS_ThreadFunction *function;
    void *context;
    char name[32];
};

static void *RunThread(void *argument) {
    IHS_Thread *thread = argument;
    pthread_setname_np(thread->name);
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
    thread->function(thread->context);
    return NULL;
}

IHS_Thread *IHS_ThreadCreate(IHS_ThreadFunction *function, const char *name, void *context) {
    IHS_Thread *thread = calloc(1, sizeof(IHS_Thread));
    thread->function = function;
    thread->context = context;
    strlcpy(thread->name, name ? name : "IHS", sizeof(thread->name));
    if (pthread_create(&thread->thread, NULL, RunThread, thread) != 0) {
        free(thread);
        return NULL;
    }
    return thread;
}

void IHS_ThreadJoin(IHS_Thread *thread) {
    if (!thread) return;
    pthread_join(thread->thread, NULL);
    free(thread);
}

// Called by the thread itself: nobody waits for it. See scripts/steam_stream_fix.py
void CrystallThreadForget(IHS_Thread *thread) {
    pthread_detach(thread->thread);
    free(thread);
}

// Recursive, like the SDL mutexes the library is written for
IHS_Mutex *IHS_MutexCreate() {
    pthread_mutex_t *mutex = malloc(sizeof(pthread_mutex_t));
    pthread_mutexattr_t attributes;
    pthread_mutexattr_init(&attributes);
    pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(mutex, &attributes);
    pthread_mutexattr_destroy(&attributes);
    return (IHS_Mutex *) mutex;
}

void IHS_MutexDestroy(IHS_Mutex *mutex) {
    pthread_mutex_destroy((pthread_mutex_t *) mutex);
    free(mutex);
}

bool IHS_MutexLock(IHS_Mutex *mutex) { return pthread_mutex_lock((pthread_mutex_t *) mutex) == 0; }

bool IHS_MutexUnlock(IHS_Mutex *mutex) { return pthread_mutex_unlock((pthread_mutex_t *) mutex) == 0; }

IHS_Cond *IHS_CondCreate() {
    pthread_cond_t *cond = malloc(sizeof(pthread_cond_t));
    pthread_cond_init(cond, NULL);
    return (IHS_Cond *) cond;
}

void IHS_CondDestroy(IHS_Cond *cond) {
    pthread_cond_destroy((pthread_cond_t *) cond);
    free(cond);
}

void IHS_CondSignal(IHS_Cond *cond) { pthread_cond_signal((pthread_cond_t *) cond); }

bool IHS_CondWait(IHS_Cond *cond, IHS_Mutex *mutex) {
    return pthread_cond_wait((pthread_cond_t *) cond, (pthread_mutex_t *) mutex) == 0;
}

#pragma mark - Encryption

static int AES(CCOperation operation, CCOptions options, const uint8_t *in, size_t inLen, const uint8_t *iv,
               const uint8_t *key, size_t keyLen, uint8_t *out, size_t *outLen) {
    size_t written = 0;
    CCCryptorStatus status = CCCrypt(operation, kCCAlgorithmAES, options, key, keyLen, iv, in, inLen, out, *outLen, &written);
    if (status != kCCSuccess) return status;
    *outLen = written;
    return 0;
}

int IHS_CryptoSymmetricEncrypt(const uint8_t *in, size_t inLen, const uint8_t *key, size_t keyLen, uint8_t *out,
                               size_t *outLen) {
    uint8_t iv[16];
    arc4random_buf(iv, sizeof(iv));
    return IHS_CryptoSymmetricEncryptWithIV(in, inLen, iv, 16, key, keyLen, true, out, outLen);
}

int IHS_CryptoSymmetricEncryptWithIV(const uint8_t *in, size_t inLen, const uint8_t *iv, size_t ivLen,
                                     const uint8_t *key, size_t keyLen, bool withIV, uint8_t *out, size_t *outLen) {
    size_t offset = 0;
    if (withIV) {
        size_t block = 16;
        if (*outLen < 16) return -1;
        int result = AES(kCCEncrypt, kCCOptionECBMode, iv, ivLen, NULL, key, keyLen, out, &block);
        if (result != 0) return result;
        offset = 16;
    }
    size_t length = *outLen - offset;
    int result = AES(kCCEncrypt, kCCOptionPKCS7Padding, in, inLen, iv, key, keyLen, out + offset, &length);
    if (result == 0) *outLen = offset + length;
    return result;
}

int IHS_CryptoSymmetricDecrypt(const uint8_t *in, size_t inLen, const uint8_t *key, size_t keyLen, uint8_t *out,
                               size_t *outLen) {
    if (inLen < 32) return -1;
    uint8_t iv[16];
    size_t block = 16;
    int result = AES(kCCDecrypt, kCCOptionECBMode, in, 16, NULL, key, keyLen, iv, &block);
    if (result != 0) return result;
    return IHS_CryptoSymmetricDecryptWithIV(in + 16, inLen - 16, iv, 16, key, keyLen, out, outLen);
}

int IHS_CryptoSymmetricDecryptWithIV(const uint8_t *in, size_t inLen, const uint8_t *iv, size_t ivLen,
                                     const uint8_t *key, size_t keyLen, uint8_t *out, size_t *outLen) {
    (void) ivLen;
    if (inLen == 0 || inLen % 16 != 0 || *outLen < inLen) return -1;
    // The padding is checked here: CommonCrypto accepts a wrong one
    size_t length = *outLen;
    int result = AES(kCCDecrypt, 0, in, inLen, iv, key, keyLen, out, &length);
    if (result != 0) return result;
    uint8_t pad = out[inLen - 1];
    if (pad > 16) return -1;
    for (uint8_t i = 1; i <= pad; i++) {
        if (out[inLen - i] != pad) return -1;
    }
    *outLen = inLen - pad;
    return 0;
}

// The key is a SubjectPublicKeyInfo; Security wants the RSA key in it: the content of its bit string
static const uint8_t *RSAKey(const uint8_t *key, size_t *length) {
    static const uint8_t oid[] = {0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03};
    const uint8_t *found = memmem(key, *length, oid, sizeof(oid));
    if (!found) return key;
    const uint8_t *p = found + sizeof(oid), *end = key + *length;
    if (p >= end) return NULL;
    p += (*p & 0x80) ? 1 + (*p & 0x7f) : 1; // the length
    p++;                                    // unused bits: 0
    if (p >= end) return NULL;
    *length = end - p;
    return p;
}

int IHS_CryptoRSAEncrypt(const uint8_t *in, size_t inLen, const uint8_t *key, size_t keyLen, uint8_t *out,
                         size_t *outLen) {
    // The library passes the size of its buffer: the key's own size is in its first bytes (30 82 hh ll)
    if (keyLen > 4 && key[0] == 0x30 && key[1] == 0x82) {
        size_t own = 4 + ((size_t) key[2] << 8 | key[3]);
        if (own < keyLen) keyLen = own;
    } else if (keyLen > 3 && key[0] == 0x30 && key[1] == 0x81) {
        size_t own = 3 + (size_t) key[2];
        if (own < keyLen) keyLen = own;
    }
    key = RSAKey(key, &keyLen);
    if (!key) return -1;
    int result = -1;
    CFDataRef keyData = CFDataCreate(NULL, key, keyLen), plain = CFDataCreate(NULL, in, inLen);
    const void *names[] = {kSecAttrKeyType, kSecAttrKeyClass};
    const void *values[] = {kSecAttrKeyTypeRSA, kSecAttrKeyClassPublic};
    CFDictionaryRef attributes = CFDictionaryCreate(NULL, names, values, 2, &kCFTypeDictionaryKeyCallBacks,
                                                    &kCFTypeDictionaryValueCallBacks);
    SecKeyRef rsa = SecKeyCreateWithData(keyData, attributes, NULL);
    if (rsa) {
        CFDataRef encrypted = SecKeyCreateEncryptedData(rsa, kSecKeyAlgorithmRSAEncryptionOAEPSHA1, plain, NULL);
        if (encrypted) {
            size_t length = CFDataGetLength(encrypted);
            if (length <= *outLen) {
                memcpy(out, CFDataGetBytePtr(encrypted), length);
                *outLen = length;
                result = 0;
            }
            CFRelease(encrypted);
        }
        CFRelease(rsa);
    }
    CFRelease(attributes);
    CFRelease(plain);
    CFRelease(keyData);
    if (result != 0) *outLen = 0; // the library sends what is there
    return result;
}

uint32_t IHS_CryptoRandomUInt32() { return arc4random(); }

int IHS_CryptoRandomBytes(uint8_t *out, size_t len) {
    arc4random_buf(out, len);
    return 0;
}

int IHS_CryptoSHA256(const uint8_t *in, size_t inLen, uint8_t out[IHS_CRYPTO_SHA256_SIZE]) {
    CC_SHA256(in, (CC_LONG) inLen, out);
    return 0;
}

// X25519 (RFC 7748), which iOS only has for Swift. After TweetNaCl (public domain): a number modulo 2^255 - 19 is
// 16 pieces of 16 bits, the lowest first, and nothing depends on the secret but the values.
typedef int64_t Field[16];

static void Carry(Field o) {
    for (int i = 0; i < 16; i++) {
        o[i] += 65536;
        int64_t c = o[i] >> 16;
        if (i < 15) o[i + 1] += c - 1;
        else o[0] += 38 * (c - 1);
        o[i] -= c * 65536;
    }
}

static void Swap(Field p, Field q, int64_t swap) {
    int64_t mask = -swap;
    for (int i = 0; i < 16; i++) {
        int64_t t = mask & (p[i] ^ q[i]);
        p[i] ^= t;
        q[i] ^= t;
    }
}

static void Add(Field o, const Field a, const Field b) { for (int i = 0; i < 16; i++) o[i] = a[i] + b[i]; }

static void Minus(Field o, const Field a, const Field b) { for (int i = 0; i < 16; i++) o[i] = a[i] - b[i]; }

static void Times(Field o, const Field a, const Field b) {
    int64_t t[31] = {0};
    for (int i = 0; i < 16; i++) for (int j = 0; j < 16; j++) t[i + j] += a[i] * b[j];
    for (int i = 0; i < 15; i++) t[i] += 38 * t[i + 16];
    memcpy(o, t, sizeof(Field));
    Carry(o);
    Carry(o);
}

static void Unpack(Field o, const uint8_t *in) {
    for (int i = 0; i < 16; i++) o[i] = in[2 * i] + ((int64_t) in[2 * i + 1] << 8);
    o[15] &= 0x7fff;
}

static void Pack(uint8_t *out, const Field in) {
    Field t, m;
    memcpy(t, in, sizeof(t));
    Carry(t);
    Carry(t);
    Carry(t);
    for (int pass = 0; pass < 2; pass++) {
        m[0] = t[0] - 0xffed;
        for (int i = 1; i < 15; i++) {
            m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1);
            m[i - 1] &= 0xffff;
        }
        m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1);
        int64_t below = (m[15] >> 16) & 1;
        m[14] &= 0xffff;
        Swap(t, m, 1 - below);
    }
    for (int i = 0; i < 16; i++) {
        out[2 * i] = (uint8_t) (t[i] & 0xff);
        out[2 * i + 1] = (uint8_t) (t[i] >> 8);
    }
}

static int X25519(const uint8_t *privateKey, const uint8_t *point, uint8_t *out) {
    static const Field a24 = {0xdb41, 1};
    uint8_t scalar[32];
    memcpy(scalar, privateKey, 32);
    scalar[0] &= 248;
    scalar[31] = (scalar[31] & 127) | 64;
    Field x, a = {1}, b, c = {0}, d = {1}, e, f;
    Unpack(x, point);
    memcpy(b, x, sizeof(b));
    for (int i = 254; i >= 0; i--) {
        int64_t bit = (scalar[i >> 3] >> (i & 7)) & 1;
        Swap(a, b, bit);
        Swap(c, d, bit);
        Add(e, a, c);
        Minus(a, a, c);
        Add(c, b, d);
        Minus(b, b, d);
        Times(d, e, e);
        Times(f, a, a);
        Times(a, c, a);
        Times(c, b, e);
        Add(e, a, c);
        Minus(a, a, c);
        Times(b, a, a);
        Minus(c, d, f);
        Times(a, c, a24);
        Add(a, a, d);
        Times(c, c, a);
        Times(a, d, f);
        Times(d, b, x);
        Times(b, e, e);
        Swap(a, b, bit);
        Swap(c, d, bit);
    }
    // a / c: c to the power of p - 2
    Field inverse;
    memcpy(inverse, c, sizeof(c));
    for (int i = 253; i >= 0; i--) {
        Times(inverse, inverse, inverse);
        if (i != 2 && i != 4) Times(inverse, inverse, c);
    }
    Times(a, a, inverse);
    Pack(out, a);
    memset_s(scalar, sizeof(scalar), 0, sizeof(scalar));
    uint8_t any = 0;
    for (int i = 0; i < 32; i++) any |= out[i];
    return any ? 0 : -1; // all zeros: the other side's key is no real one
}

int IHS_CryptoX25519PublicKey(const uint8_t privateKey[IHS_CRYPTO_X25519_KEY_SIZE],
                              uint8_t publicKey[IHS_CRYPTO_X25519_KEY_SIZE]) {
    static const uint8_t base[32] = {9};
    return X25519(privateKey, base, publicKey);
}

int IHS_CryptoKeyExchange(const uint8_t privateKey[IHS_CRYPTO_X25519_KEY_SIZE],
                          const uint8_t peerPublicKey[IHS_CRYPTO_X25519_KEY_SIZE],
                          uint8_t secret[IHS_CRYPTO_SHA256_SIZE]) {
    uint8_t shared[32];
    int result = X25519(privateKey, peerPublicKey, shared);
    if (result == 0) result = IHS_CryptoSHA256(shared, sizeof(shared), secret);
    memset_s(shared, sizeof(shared), 0, sizeof(shared));
    return result;
}
