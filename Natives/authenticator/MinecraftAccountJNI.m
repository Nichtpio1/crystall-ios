#import "BaseAuthenticator.h"
#include "jni.h"

JNIEXPORT jstring JNICALL Java_net_kdt_pojavlaunch_value_MinecraftAccount_getAccessTokenFromKeychain(JNIEnv *env, jclass clazz, jstring xuid) {
    (void)clazz;

    if (xuid == NULL) {
        return NULL;
    }

    const char *xuidUTF8 = (*env)->GetStringUTFChars(env, xuid, NULL);
    if (xuidUTF8 == NULL) {
        // The JVM has already raised an exception (normally OutOfMemoryError).
        return NULL;
    }

    NSString *profile = [NSString stringWithUTF8String:xuidUTF8];
    (*env)->ReleaseStringUTFChars(env, xuid, xuidUTF8);

    if (profile.length == 0) {
        return NULL;
    }

    // The JNI method can be called for more than one saved account. Do not
    // abort after the first lookup.
    NSString *accessToken = [MicrosoftAuthenticator tokenDataOfProfile:profile][@"accessToken"];
    if (![accessToken isKindOfClass:NSString.class] || accessToken.length == 0) {
        return NULL;
    }

    return (*env)->NewStringUTF(env, accessToken.UTF8String);
}
