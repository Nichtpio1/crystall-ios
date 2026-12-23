// IHSlib signs its messages with these few functions of Mbed TLS: here they are Apple's (CommonCrypto)
#pragma once
#include <CommonCrypto/CommonCrypto.h>

#define MBEDTLS_ERR_MD_BAD_INPUT_DATA (-0x5100)
typedef enum { MBEDTLS_MD_MD5 = kCCHmacAlgMD5, MBEDTLS_MD_SHA256 = kCCHmacAlgSHA256 } mbedtls_md_type_t;
typedef struct { CCHmacAlgorithm algorithm; unsigned char size; } mbedtls_md_info_t;

static inline const mbedtls_md_info_t *mbedtls_md_info_from_type(mbedtls_md_type_t type) {
    static const mbedtls_md_info_t md5 = {kCCHmacAlgMD5, 16}, sha256 = {kCCHmacAlgSHA256, 32};
    return type == MBEDTLS_MD_MD5 ? &md5 : &sha256;
}

static inline unsigned char mbedtls_md_get_size(const mbedtls_md_info_t *md) { return md->size; }

static inline int mbedtls_md_hmac(const mbedtls_md_info_t *md, const unsigned char *key, size_t keyLen,
                                  const unsigned char *in, size_t inLen, unsigned char *out) {
    CCHmac(md->algorithm, key, keyLen, in, inLen, out);
    return 0;
}
