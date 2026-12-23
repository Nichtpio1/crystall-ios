// What IHSlib needs from the system, for iOS: threads (pthread) and encryption (CommonCrypto)
#include "crypto.h"
#include "ihs_thread.h"

#include <CommonCrypto/CommonCrypto.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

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

// The key is a SubjectPublicKeyInfo: this is the RSA key in it, the content of its bit string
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

// RSA with OAEP and SHA-1, written out: Steam's key has the exponent 17, which Security may refuse, and the library
// would then send whatever was in its buffer. Numbers are 32 bits a piece, the lowest first.
enum { RSAWords = 64, RSABytes = RSAWords * 4 };

static bool NotBelow(const uint32_t *a, const uint32_t *b) {
    for (int i = RSAWords - 1; i >= 0; i--) {
        if (a[i] != b[i]) return a[i] > b[i];
    }
    return true;
}

static void Subtract(uint32_t *a, const uint32_t *b) {
    uint64_t borrow = 0;
    for (int i = 0; i < RSAWords; i++) {
        uint64_t d = (uint64_t) a[i] - b[i] - borrow;
        a[i] = (uint32_t) d;
        borrow = d >> 63;
    }
}

// a = (a + b) mod n, with a and b below n
static void AddMod(uint32_t *a, const uint32_t *b, const uint32_t *n) {
    uint64_t carry = 0;
    for (int i = 0; i < RSAWords; i++) {
        carry += (uint64_t) a[i] + b[i];
        a[i] = (uint32_t) carry;
        carry >>= 32;
    }
    if (carry || NotBelow(a, n)) Subtract(a, n);
}

static void MultiplyMod(uint32_t *out, const uint32_t *a, const uint32_t *b, const uint32_t *n) {
    uint32_t r[RSAWords] = {0}, twice[RSAWords];
    for (int bit = RSAWords * 32 - 1; bit >= 0; bit--) {
        memcpy(twice, r, sizeof(r));
        AddMod(r, twice, n);
        if (a[bit / 32] >> (bit % 32) & 1) AddMod(r, b, n);
    }
    memcpy(out, r, sizeof(r));
}

static void ReadNumber(uint32_t *out, const uint8_t *in) {
    for (int i = 0; i < RSAWords; i++) {
        const uint8_t *p = in + RSABytes - 4 - i * 4;
        out[i] = (uint32_t) p[0] << 24 | (uint32_t) p[1] << 16 | (uint32_t) p[2] << 8 | p[3];
    }
}

static void Mask(uint8_t *data, size_t length, const uint8_t *seed, size_t seedLength) {
    uint8_t block[CC_SHA1_DIGEST_LENGTH], in[RSABytes + 4];
    memcpy(in, seed, seedLength);
    for (size_t at = 0; at < length; at++) {
        size_t n = at / sizeof(block);
        if (at % sizeof(block) == 0) {
            in[seedLength] = in[seedLength + 1] = in[seedLength + 2] = 0;
            in[seedLength + 3] = (uint8_t) n;
            CC_SHA1(in, (CC_LONG) seedLength + 4, block);
        }
        data[at] ^= block[at % sizeof(block)];
    }
}

// The number at p, a DER INTEGER: its bytes without zeros in front
static const uint8_t *ReadInteger(const uint8_t **p, const uint8_t *end, size_t *length) {
    if (end - *p < 2 || *(*p)++ != 0x02) return NULL;
    size_t n = *(*p)++;
    if (n & 0x80) {
        size_t bytes = n & 0x7f;
        if (bytes > 2 || (size_t) (end - *p) < bytes) return NULL;
        for (n = 0; bytes; bytes--) n = n << 8 | *(*p)++;
    }
    if ((size_t) (end - *p) < n) return NULL;
    const uint8_t *number = *p;
    *p += n;
    while (n && *number == 0) number++, n--;
    *length = n;
    return number;
}

int IHS_CryptoRSAEncrypt(const uint8_t *in, size_t inLen, const uint8_t *key, size_t keyLen, uint8_t *out,
                         size_t *outLen) {
    // The library passes the size of its buffer: the key's own size is in its first bytes (30 82 hh ll)
    if (keyLen > 4 && key[0] == 0x30 && key[1] == 0x82) {
        size_t own = 4 + ((size_t) key[2] << 8 | key[3]);
        if (own < keyLen) keyLen = own;
    }
    size_t given = *outLen;
    *outLen = 0; // nothing is sent if this fails
    key = RSAKey(key, &keyLen);
    if (!key || keyLen < 4 || key[0] != 0x30) return -1;
    const uint8_t *p = key + ((key[1] & 0x80) ? 2 + (key[1] & 0x7f) : 2), *end = key + keyLen;
    size_t modulusLength = 0, exponentLength = 0;
    const uint8_t *modulus = p < end ? ReadInteger(&p, end, &modulusLength) : NULL;
    const uint8_t *exponentBytes = modulus ? ReadInteger(&p, end, &exponentLength) : NULL;
    enum { Hash = CC_SHA1_DIGEST_LENGTH };
    if (!exponentBytes || modulusLength != RSABytes || exponentLength < 1 || exponentLength > 4 || given < RSABytes
        || inLen > RSABytes - 2 * Hash - 2) return -1;
    uint32_t exponent = 0;
    for (size_t i = 0; i < exponentLength; i++) exponent = exponent << 8 | exponentBytes[i];

    // 0, the seed, then: the hash of no label, zeros, 1, the message
    uint8_t padded[RSABytes] = {0};
    uint8_t *seed = padded + 1, *block = seed + Hash;
    size_t blockLength = RSABytes - Hash - 1;
    arc4random_buf(seed, Hash);
    CC_SHA1("", 0, block);
    block[blockLength - inLen - 1] = 1;
    memcpy(block + blockLength - inLen, in, inLen);
    Mask(block, blockLength, seed, Hash);
    Mask(seed, Hash, block, blockLength);

    uint32_t n[RSAWords], base[RSAWords], result[RSAWords];
    ReadNumber(n, modulus);
    ReadNumber(base, padded);
    memcpy(result, base, sizeof(base));
    int bit = 31;
    while (bit > 0 && !(exponent >> bit & 1)) bit--;
    while (--bit >= 0) {
        MultiplyMod(result, result, result, n);
        if (exponent >> bit & 1) MultiplyMod(result, result, base, n);
    }
    for (int i = 0; i < RSAWords; i++) {
        uint8_t *to = out + RSABytes - 4 - i * 4;
        to[0] = (uint8_t) (result[i] >> 24);
        to[1] = (uint8_t) (result[i] >> 16);
        to[2] = (uint8_t) (result[i] >> 8);
        to[3] = (uint8_t) result[i];
    }
    *outLen = RSABytes;
    return 0;
}

uint32_t IHS_CryptoRandomUInt32() { return arc4random(); }
