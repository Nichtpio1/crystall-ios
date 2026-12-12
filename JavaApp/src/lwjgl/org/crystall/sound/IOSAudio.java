package org.crystall.sound;

/**
 * Bridge to the iOS Audio Queue output in the launcher binary (Natives/crystall_audio.m).
 *
 * The binary is loaded by GLFW (System.load in org.lwjgl.glfw.GLFW), and Java binds
 * native methods per class loader. So this class only works in the class loader
 * that also holds GLFW; {@link CrystallMixerProvider} finds that copy.
 * Lines always get 16-bit signed little-endian PCM, 1 or 2 channels.
 */
public final class IOSAudio {
    private static volatile boolean ready;

    private IOSAudio() {
    }

    static boolean isReady() {
        if (!ready) {
            try {
                ready = nReady();
            } catch (UnsatisfiedLinkError e) {
                // Natives are not bound in this class loader (yet)
            }
        }
        return ready;
    }

    /** Called by reflection from {@link CrystallMixerProvider}, maybe from another class loader. */
    public static Object mixerIfReady() {
        return isReady() ? IOSMixer.get() : null;
    }

    static native boolean nReady();

    /** @return a handle, or 0 if iOS could not open the output */
    static native long nOpen(float sampleRate, int channels, int bufferBytes);

    static native int nWrite(long handle, byte[] data, int off, int len);

    static native int nAvailable(long handle);

    static native void nStart(long handle);

    static native void nStop(long handle);

    static native void nFlush(long handle);

    static native void nDrain(long handle);

    static native long nFramePosition(long handle);

    static native void nSetVolume(long handle, float volume);

    static native void nClose(long handle);

    // The microphone (input Audio Queue)

    /** @return a handle, or 0 if iOS could not open the microphone */
    static native long nMicOpen(float sampleRate, int channels, int bufferBytes);

    static native boolean nMicStart(long handle);

    static native void nMicStop(long handle);

    static native int nMicRead(long handle, byte[] data, int off, int len);

    static native int nMicAvailable(long handle);

    static native void nMicFlush(long handle);

    static native long nMicFramePosition(long handle);

    static native void nMicClose(long handle);
}
