// Java Sound output for iOS.
//
// The iOS JDK has no Java Sound device, so mods that play audio through
// javax.sound.sampled.SourceDataLine (MP3 players, video players, voice
// mods...) could not open a line. This plays such lines through an iOS
// Audio Queue. The Java side is JavaApp/src/lwjgl/org/crystall/sound.
//
// Each line has a ring buffer: Java writes 16-bit signed PCM into it and the
// queue's own thread pulls from it, filling gaps with silence.

#import <Foundation/Foundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/time.h>
#include "jni.h"

#define CA_QUEUE_BUFFERS 4
#define CA_CHUNK 16384

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    AudioQueueRef queue;
    uint8_t *ring;
    int64_t capacity;   // bytes, a whole number of frames
    int64_t readPos;    // total bytes taken by the queue
    int64_t writePos;   // total bytes written by Java
    int frameBytes;
    int64_t framesQueued; // real (non-silence) frames handed to the queue
    int64_t framesDone;   // real frames the queue has finished playing
    int running;
    int closed;
    int flushGen;
} CrystallAudioLine;

static void ca_wait(CrystallAudioLine *line, int ms) {
    struct timeval now;
    gettimeofday(&now, NULL);
    struct timespec until;
    long nsec = now.tv_usec * 1000L + (long)ms * 1000000L;
    until.tv_sec = now.tv_sec + nsec / 1000000000L;
    until.tv_nsec = nsec % 1000000000L;
    pthread_cond_timedwait(&line->cond, &line->lock, &until);
}

// Runs on the audio queue's thread whenever it needs the next buffer.
static void ca_callback(void *userData, AudioQueueRef queue, AudioQueueBufferRef buffer) {
    CrystallAudioLine *line = (CrystallAudioLine *)userData;
    pthread_mutex_lock(&line->lock);
    // The buffer coming back has finished playing
    line->framesDone += (int64_t)(intptr_t)buffer->mUserData;
    buffer->mUserData = NULL;
    if (line->closed) {
        pthread_cond_broadcast(&line->cond);
        pthread_mutex_unlock(&line->lock);
        return;
    }

    uint8_t *out = (uint8_t *)buffer->mAudioData;
    int64_t size = buffer->mAudioDataBytesCapacity;
    int64_t take = line->writePos - line->readPos;
    if (take > size) take = size;
    take -= take % line->frameBytes;
    if (take > 0) {
        int64_t start = line->readPos % line->capacity;
        int64_t first = line->capacity - start;
        if (first > take) first = take;
        memcpy(out, line->ring + start, (size_t)first);
        if (take > first) {
            memcpy(out + first, line->ring, (size_t)(take - first));
        }
        line->readPos += take;
    }
    if (take < size) {
        memset(out + take, 0, (size_t)(size - take));
    }
    buffer->mAudioDataByteSize = (UInt32)size;
    buffer->mUserData = (void *)(intptr_t)(take / line->frameBytes);
    line->framesQueued += take / line->frameBytes;
    AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
}

static CrystallAudioLine *ca_line(jlong handle) {
    return (CrystallAudioLine *)(intptr_t)handle;
}

JNIEXPORT jboolean JNICALL Java_org_crystall_sound_IOSAudio_nReady(JNIEnv *env, jclass clazz) {
    return JNI_TRUE;
}

JNIEXPORT jlong JNICALL Java_org_crystall_sound_IOSAudio_nOpen(JNIEnv *env, jclass clazz, jfloat sampleRate, jint channels, jint bufferBytes) {
    if (sampleRate <= 0 || channels < 1 || channels > 2) {
        return 0;
    }
    CrystallAudioLine *line = calloc(1, sizeof(CrystallAudioLine));
    if (!line) return 0;
    line->frameBytes = 2 * channels;
    int64_t capacity = bufferBytes > 0 ? bufferBytes : (int64_t)(sampleRate / 2) * line->frameBytes;
    if (capacity < 1024 * line->frameBytes) capacity = 1024 * line->frameBytes;
    capacity -= capacity % line->frameBytes;
    line->capacity = capacity;
    line->ring = malloc((size_t)capacity);
    if (!line->ring) {
        free(line);
        return 0;
    }
    pthread_mutex_init(&line->lock, NULL);
    pthread_cond_init(&line->cond, NULL);

    AudioStreamBasicDescription format;
    memset(&format, 0, sizeof(format));
    format.mSampleRate = sampleRate;
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked;
    format.mBytesPerPacket = line->frameBytes;
    format.mFramesPerPacket = 1;
    format.mBytesPerFrame = line->frameBytes;
    format.mChannelsPerFrame = channels;
    format.mBitsPerChannel = 16;

    // No run loop: callbacks come on the queue's own thread
    OSStatus err = AudioQueueNewOutput(&format, ca_callback, line, NULL, NULL, 0, &line->queue);
    if (err != noErr) {
        NSLog(@"[Audio] AudioQueueNewOutput failed: %d (%.0f Hz, %d channels)", (int)err, sampleRate, (int)channels);
        free(line->ring);
        free(line);
        return 0;
    }

    // About 20 ms per buffer
    UInt32 bufferFrames = (UInt32)(sampleRate / 50);
    if (bufferFrames < 256) bufferFrames = 256;
    for (int i = 0; i < CA_QUEUE_BUFFERS; i++) {
        AudioQueueBufferRef buffer = NULL;
        err = AudioQueueAllocateBuffer(line->queue, bufferFrames * line->frameBytes, &buffer);
        if (err != noErr || !buffer) {
            NSLog(@"[Audio] AudioQueueAllocateBuffer failed: %d", (int)err);
            AudioQueueDispose(line->queue, true);
            free(line->ring);
            free(line);
            return 0;
        }
        // Start with silence; the callback refills it from the ring
        memset(buffer->mAudioData, 0, buffer->mAudioDataBytesCapacity);
        buffer->mAudioDataByteSize = buffer->mAudioDataBytesCapacity;
        buffer->mUserData = NULL;
        AudioQueueEnqueueBuffer(line->queue, buffer, 0, NULL);
    }
    return (jlong)(intptr_t)line;
}

// Blocks until everything is written, like Java Sound does, but only while the
// line runs. A stopped line takes what fits and returns.
JNIEXPORT jint JNICALL Java_org_crystall_sound_IOSAudio_nWrite(JNIEnv *env, jclass clazz, jlong handle, jbyteArray data, jint off, jint len) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line || len <= 0) return 0;
    uint8_t chunk[CA_CHUNK];
    int fb = line->frameBytes;

    pthread_mutex_lock(&line->lock);
    int gen = line->flushGen;
    pthread_mutex_unlock(&line->lock);

    jint written = 0;
    while (written < len) {
        int chunkLen = len - written;
        if (chunkLen > CA_CHUNK) chunkLen = CA_CHUNK;
        chunkLen -= chunkLen % fb;
        if (chunkLen <= 0) break;
        // Copy out of the Java array before taking the lock, so a GC pause
        // here cannot stall the audio thread
        (*env)->GetByteArrayRegion(env, data, off + written, chunkLen, (jbyte *)chunk);
        if ((*env)->ExceptionCheck(env)) break;

        int done = 0;
        pthread_mutex_lock(&line->lock);
        while (done < chunkLen) {
            if (line->closed || line->flushGen != gen) break;
            int64_t space = line->capacity - (line->writePos - line->readPos);
            space -= space % fb;
            if (space > 0) {
                int64_t n = chunkLen - done;
                if (n > space) n = space;
                int64_t start = line->writePos % line->capacity;
                int64_t first = line->capacity - start;
                if (first > n) first = n;
                memcpy(line->ring + start, chunk + done, (size_t)first);
                if (n > first) {
                    memcpy(line->ring, chunk + done + first, (size_t)(n - first));
                }
                line->writePos += n;
                done += (int)n;
                continue;
            }
            if (!line->running) break;
            ca_wait(line, 100);
        }
        int stoppedEarly = done < chunkLen;
        pthread_mutex_unlock(&line->lock);
        written += done;
        if (stoppedEarly) break;
    }
    return written;
}

JNIEXPORT jint JNICALL Java_org_crystall_sound_IOSAudio_nAvailable(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return 0;
    pthread_mutex_lock(&line->lock);
    int64_t space = line->closed ? 0 : line->capacity - (line->writePos - line->readPos);
    pthread_mutex_unlock(&line->lock);
    return (jint)(space - space % line->frameBytes);
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nStart(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return;
    pthread_mutex_lock(&line->lock);
    if (line->closed || line->running) {
        pthread_mutex_unlock(&line->lock);
        return;
    }
    line->running = 1;
    AudioQueueRef queue = line->queue;
    pthread_mutex_unlock(&line->lock);
    OSStatus err = AudioQueueStart(queue, NULL);
    if (err != noErr) {
        NSLog(@"[Audio] AudioQueueStart failed: %d", (int)err);
    }
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nStop(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return;
    pthread_mutex_lock(&line->lock);
    if (line->closed || !line->running) {
        pthread_mutex_unlock(&line->lock);
        return;
    }
    line->running = 0;
    AudioQueueRef queue = line->queue;
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
    // Pause keeps the buffered sound for when the line starts again
    AudioQueuePause(queue);
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nFlush(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return;
    pthread_mutex_lock(&line->lock);
    line->readPos = line->writePos;
    line->flushGen++;
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nDrain(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return;
    pthread_mutex_lock(&line->lock);
    int gen = line->flushGen;
    // Wait until the ring is empty and the last real sound has played
    while (!line->closed && line->running && line->flushGen == gen &&
           (line->writePos > line->readPos || line->framesDone < line->framesQueued)) {
        ca_wait(line, 50);
    }
    pthread_mutex_unlock(&line->lock);
}

JNIEXPORT jlong JNICALL Java_org_crystall_sound_IOSAudio_nFramePosition(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return 0;
    pthread_mutex_lock(&line->lock);
    int64_t frames = line->framesDone;
    pthread_mutex_unlock(&line->lock);
    return (jlong)frames;
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nSetVolume(JNIEnv *env, jclass clazz, jlong handle, jfloat volume) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return;
    pthread_mutex_lock(&line->lock);
    AudioQueueRef queue = line->closed ? NULL : line->queue;
    pthread_mutex_unlock(&line->lock);
    if (queue) {
        AudioQueueSetParameter(queue, kAudioQueueParam_Volume, volume < 0 ? 0 : (volume > 1 ? 1 : volume));
    }
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nClose(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallAudioLine *line = ca_line(handle);
    if (!line) return;
    pthread_mutex_lock(&line->lock);
    if (line->closed) {
        pthread_mutex_unlock(&line->lock);
        return;
    }
    line->closed = 1;
    line->running = 0;
    AudioQueueRef queue = line->queue;
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);

    // Both are synchronous: no callback runs after this
    AudioQueueStop(queue, true);
    AudioQueueDispose(queue, true);

    pthread_mutex_lock(&line->lock);
    free(line->ring);
    line->ring = NULL;
    line->queue = NULL;
    pthread_mutex_unlock(&line->lock);
    // The small struct itself is kept: another Java thread may still be on
    // its way in with this handle, and it will just see `closed`.
}
