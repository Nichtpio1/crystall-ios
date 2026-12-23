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
#include <dlfcn.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <sys/time.h>
#include "jni.h"
#include "external/fishhook/fishhook.h"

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

// Queues in use, so that they can be started again after iPadOS stopped them
static pthread_mutex_t liveLock = PTHREAD_MUTEX_INITIALIZER;
static struct { AudioQueueRef queue; const int *running; } liveQueues[64];

static void ca_live(AudioQueueRef queue, const int *running, int add) {
    pthread_mutex_lock(&liveLock);
    for (int i = 0; i < 64; i++) {
        if (liveQueues[i].queue != (add ? NULL : queue)) continue;
        liveQueues[i].queue = add ? queue : NULL;
        liveQueues[i].running = add ? running : NULL;
        break;
    }
    pthread_mutex_unlock(&liveLock);
}

// A call, Siri or an alarm stops all sound output, and nothing starts it again by itself
void CrystallResumeGameAudio(void) {
    NSString *path = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/libopenal.dylib"];
    void *openal = dlopen(path.fileSystemRepresentation, RTLD_LAZY | RTLD_NOLOAD);
    if (openal) {
        void *(*currentContext)(void) = dlsym(openal, "alcGetCurrentContext");
        void *(*contextsDevice)(void *) = dlsym(openal, "alcGetContextsDevice");
        void (*pauseDevice)(void *) = dlsym(openal, "alcDevicePauseSOFT");
        void (*resumeDevice)(void *) = dlsym(openal, "alcDeviceResumeSOFT");
        void *context = currentContext ? currentContext() : NULL;
        void *device = context && contextsDevice ? contextsDevice(context) : NULL;
        if (device && pauseDevice && resumeDevice) {
            pauseDevice(device);
            resumeDevice(device);
        }
        dlclose(openal);
    }
    pthread_mutex_lock(&liveLock);
    for (int i = 0; i < 64; i++) {
        if (liveQueues[i].queue && *liveQueues[i].running) AudioQueueStart(liveQueues[i].queue, NULL);
    }
    pthread_mutex_unlock(&liveLock);
    NSLog(@"[Audio] Sound started again after an interruption");
}

#pragma mark - What Minecraft plays, for a stream

// Minecraft's sounds come from OpenAL Soft, which hands Core Audio a function that mixes the next piece. That
// function is put behind this one, which gives the piece to a stream too (and silence to this device, if the stream says so)
typedef void (*GameTap)(const float *samples, uint32_t frames, uint32_t channels, uint32_t rate);
static _Atomic(GameTap) gameTap;
typedef struct { AudioUnit unit; AURenderCallbackStruct real; _Atomic(uint32_t) kind, channels, rate; } GameSound; // kind: 32 float, 16 integer
static GameSound gameSounds[8];
static int gameSoundCount;
static OSStatus (*realSetProperty)(AudioUnit, AudioUnitPropertyID, AudioUnitScope, AudioUnitElement, const void *, UInt32);

void CrystallTapGameSound(GameTap tap) { gameTap = tap; }

static OSStatus gameRender(void *context, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time, UInt32 bus, UInt32 frames, AudioBufferList *data) {
    GameSound *sound = context;
    OSStatus status = sound->real.inputProc(sound->real.inputProcRefCon, flags, time, bus, frames, data);
    GameTap tap = gameTap;
    uint32_t kind = sound->kind, channels = sound->channels;
    if (!tap || status != noErr || !kind || !data || data->mNumberBuffers != 1 || !data->mBuffers[0].mData) return status;
    uint32_t most = data->mBuffers[0].mDataByteSize / (kind / 8 * channels);
    if (frames > most) frames = most;
    if (kind == 32) {
        tap(data->mBuffers[0].mData, frames, channels, sound->rate);
        return status;
    }
    int16_t *samples = data->mBuffers[0].mData;
    float part[1024];
    uint32_t atOnce = 1024 / channels;
    for (uint32_t at = 0; at < frames; at += atOnce) {
        uint32_t count = frames - at < atOnce ? frames - at : atOnce;
        int16_t *these = samples + at * channels;
        for (uint32_t i = 0; i < count * channels; i++) part[i] = these[i] / 32768.0f;
        tap(part, count, channels, sound->rate);
        for (uint32_t i = 0; i < count * channels; i++) these[i] = (int16_t)(part[i] * 32767.0f);
    }
    return status;
}

static void gameFormat(GameSound *sound) {
    AudioStreamBasicDescription format = {0};
    UInt32 size = sizeof(format);
    uint32_t kind = 0;
    if (AudioUnitGetProperty(sound->unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, &size) == noErr
        && format.mFormatID == kAudioFormatLinearPCM && format.mChannelsPerFrame >= 1 && format.mChannelsPerFrame <= 8
        && !(format.mFormatFlags & (kAudioFormatFlagIsNonInterleaved | kAudioFormatFlagIsBigEndian))) {
        if (format.mFormatFlags & kAudioFormatFlagIsFloat) kind = format.mBitsPerChannel == 32 ? 32 : 0;
        else if (format.mFormatFlags & kAudioFormatFlagIsSignedInteger) kind = format.mBitsPerChannel == 16 ? 16 : 0;
        if (format.mBytesPerFrame != kind / 8 * format.mChannelsPerFrame) kind = 0;
    }
    sound->kind = 0;
    sound->channels = format.mChannelsPerFrame;
    sound->rate = (uint32_t)format.mSampleRate;
    sound->kind = kind;
}

static OSStatus gameSetProperty(AudioUnit unit, AudioUnitPropertyID what, AudioUnitScope scope, AudioUnitElement element, const void *data, UInt32 size) {
    AURenderCallbackStruct ours;
    GameSound *sound = NULL;
    Dl_info from;
    if (what == kAudioUnitProperty_SetRenderCallback && data && size >= sizeof(ours)) {
        const AURenderCallbackStruct *real = data;
        if (real->inputProc && dladdr((void *)real->inputProc, &from) && from.dli_fname && strstr(from.dli_fname, "libopenal")) {
            pthread_mutex_lock(&liveLock);
            for (int i = 0; i < gameSoundCount && !sound; i++) if (gameSounds[i].unit == unit) sound = &gameSounds[i];
            if (!sound && gameSoundCount < 8) sound = &gameSounds[gameSoundCount++];
            pthread_mutex_unlock(&liveLock);
        }
        if (sound) {
            sound->unit = unit;
            sound->real = *real;
            gameFormat(sound);
            ours = (AURenderCallbackStruct){gameRender, sound};
            data = &ours;
        }
    }
    OSStatus status = realSetProperty(unit, what, scope, element, data, size);
    if (what == kAudioUnitProperty_StreamFormat) {
        pthread_mutex_lock(&liveLock);
        for (int i = 0; i < gameSoundCount; i++) if (gameSounds[i].unit == unit) gameFormat(&gameSounds[i]);
        pthread_mutex_unlock(&liveLock);
    }
    return status;
}

// Before Java starts, so that OpenAL finds it when it is loaded
void CrystallHearGameSound(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        realSetProperty = AudioUnitSetProperty;
        struct rebinding one = {"AudioUnitSetProperty", gameSetProperty, NULL};
        rebind_symbols(&one, 1);
    });
}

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
    ca_live(line->queue, &line->running, 1);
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
    ca_live(queue, NULL, 0);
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

// ---------------------------------------------------------------------------
// Java Sound input (TargetDataLine) for iOS: the microphone through an input
// Audio Queue. Voice chat mods that record through Java Sound read from here
// (Simple Voice Chat's "Java microphone implementation", for example).
// The queue's thread writes into a ring; Java reads from it. When Java is too
// slow the oldest sound is dropped, so the voice never lags behind.

#define CM_QUEUE_BUFFERS 3

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t cond;
    AudioQueueRef queue;
    uint8_t *ring;
    int64_t capacity;
    int64_t readPos;
    int64_t writePos;
    int frameBytes;
    int64_t framesRead;
    int running;
    int closed;
} CrystallMicLine;

static CrystallMicLine *cm_line(jlong handle) {
    return (CrystallMicLine *)(intptr_t)handle;
}

static void cm_callback(void *userData, AudioQueueRef queue, AudioQueueBufferRef buffer,
                        const AudioTimeStamp *start, UInt32 packets, const AudioStreamPacketDescription *desc) {
    CrystallMicLine *line = (CrystallMicLine *)userData;
    pthread_mutex_lock(&line->lock);
    if (line->closed) {
        pthread_mutex_unlock(&line->lock);
        return;
    }
    int64_t len = buffer->mAudioDataByteSize;
    len -= len % line->frameBytes;
    const uint8_t *src = (const uint8_t *)buffer->mAudioData;
    if (len > line->capacity) {
        src += len - line->capacity;
        len = line->capacity;
    }
    for (int64_t done = 0; done < len;) {
        int64_t at = line->writePos % line->capacity;
        int64_t chunk = MIN(len - done, line->capacity - at);
        memcpy(line->ring + at, src + done, (size_t)chunk);
        line->writePos += chunk;
        done += chunk;
    }
    if (line->writePos - line->readPos > line->capacity) {
        line->readPos = line->writePos - line->capacity;
    }
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
    AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
}

JNIEXPORT jlong JNICALL Java_org_crystall_sound_IOSAudio_nMicOpen(JNIEnv *env, jclass clazz, jfloat sampleRate, jint channels, jint bufferBytes) {
    if (sampleRate <= 0 || channels < 1 || channels > 2) {
        return 0;
    }
    CrystallMicLine *line = calloc(1, sizeof(CrystallMicLine));
    if (!line) return 0;
    line->frameBytes = 2 * channels;
    int64_t capacity = bufferBytes > 0 ? bufferBytes : (int64_t)(sampleRate / 2) * line->frameBytes;
    if (capacity < 2048 * line->frameBytes) capacity = 2048 * line->frameBytes;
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

    OSStatus err = AudioQueueNewInput(&format, cm_callback, line, NULL, NULL, 0, &line->queue);
    if (err != noErr) {
        NSLog(@"[Audio] AudioQueueNewInput failed: %d (%.0f Hz, %d channels). Is the microphone allowed?", (int)err, sampleRate, (int)channels);
        free(line->ring);
        free(line);
        return 0;
    }
    UInt32 bufferFrames = (UInt32)(sampleRate / 50);   // 20 ms
    if (bufferFrames < 256) bufferFrames = 256;
    for (int i = 0; i < CM_QUEUE_BUFFERS; i++) {
        AudioQueueBufferRef buffer = NULL;
        err = AudioQueueAllocateBuffer(line->queue, bufferFrames * line->frameBytes, &buffer);
        if (err != noErr || !buffer) {
            NSLog(@"[Audio] AudioQueueAllocateBuffer (input) failed: %d", (int)err);
            AudioQueueDispose(line->queue, true);
            free(line->ring);
            free(line);
            return 0;
        }
        AudioQueueEnqueueBuffer(line->queue, buffer, 0, NULL);
    }
    ca_live(line->queue, &line->running, 1);
    return (jlong)(intptr_t)line;
}

JNIEXPORT jboolean JNICALL Java_org_crystall_sound_IOSAudio_nMicStart(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallMicLine *line = cm_line(handle);
    pthread_mutex_lock(&line->lock);
    line->running = 1;
    pthread_mutex_unlock(&line->lock);
    OSStatus err = AudioQueueStart(line->queue, NULL);
    if (err != noErr) {
        NSLog(@"[Audio] Microphone could not start: %d", (int)err);
        return JNI_FALSE;
    }
    return JNI_TRUE;
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nMicStop(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallMicLine *line = cm_line(handle);
    // Pause keeps the buffers queued, so start works again
    AudioQueuePause(line->queue);
    pthread_mutex_lock(&line->lock);
    line->running = 0;
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
}

static void cm_wait(CrystallMicLine *line, int ms) {
    struct timeval now;
    gettimeofday(&now, NULL);
    struct timespec until;
    long nsec = now.tv_usec * 1000L + (long)ms * 1000000L;
    until.tv_sec = now.tv_sec + nsec / 1000000000L;
    until.tv_nsec = nsec % 1000000000L;
    pthread_cond_timedwait(&line->cond, &line->lock, &until);
}

// Blocks until len bytes came in, like Java Sound, while the line runs.
// A stopped line returns what it has.
JNIEXPORT jint JNICALL Java_org_crystall_sound_IOSAudio_nMicRead(JNIEnv *env, jclass clazz, jlong handle, jbyteArray data, jint off, jint len) {
    CrystallMicLine *line = cm_line(handle);
    len -= len % line->frameBytes;
    if (len <= 0) return 0;
    uint8_t *tmp = malloc((size_t)len);
    if (!tmp) return 0;
    int got = 0;
    pthread_mutex_lock(&line->lock);
    while (got < len && !line->closed) {
        int64_t available = line->writePos - line->readPos;
        if (available <= 0) {
            if (!line->running) break;
            cm_wait(line, 50);
            continue;
        }
        int64_t at = line->readPos % line->capacity;
        int64_t chunk = MIN(MIN(available, (int64_t)(len - got)), line->capacity - at);
        memcpy(tmp + got, line->ring + at, (size_t)chunk);
        line->readPos += chunk;
        got += (int)chunk;
    }
    line->framesRead += got / line->frameBytes;
    pthread_mutex_unlock(&line->lock);
    if (got > 0) {
        (*env)->SetByteArrayRegion(env, data, off, got, (const jbyte *)tmp);
    }
    free(tmp);
    return got;
}

JNIEXPORT jint JNICALL Java_org_crystall_sound_IOSAudio_nMicAvailable(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallMicLine *line = cm_line(handle);
    pthread_mutex_lock(&line->lock);
    int64_t available = line->writePos - line->readPos;
    pthread_mutex_unlock(&line->lock);
    return (jint)MIN(available, (int64_t)INT32_MAX);
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nMicFlush(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallMicLine *line = cm_line(handle);
    pthread_mutex_lock(&line->lock);
    line->readPos = line->writePos;
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
}

JNIEXPORT jlong JNICALL Java_org_crystall_sound_IOSAudio_nMicFramePosition(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallMicLine *line = cm_line(handle);
    pthread_mutex_lock(&line->lock);
    jlong frames = line->framesRead;
    pthread_mutex_unlock(&line->lock);
    return frames;
}

JNIEXPORT void JNICALL Java_org_crystall_sound_IOSAudio_nMicClose(JNIEnv *env, jclass clazz, jlong handle) {
    CrystallMicLine *line = cm_line(handle);
    pthread_mutex_lock(&line->lock);
    line->closed = 1;
    line->running = 0;
    pthread_cond_broadcast(&line->cond);
    pthread_mutex_unlock(&line->lock);
    // Stopping waits for the queue's thread, so callbacks are over after this
    ca_live(line->queue, NULL, 0);
    AudioQueueStop(line->queue, true);
    AudioQueueDispose(line->queue, true);
    pthread_mutex_destroy(&line->lock);
    pthread_cond_destroy(&line->cond);
    free(line->ring);
    free(line);
}
