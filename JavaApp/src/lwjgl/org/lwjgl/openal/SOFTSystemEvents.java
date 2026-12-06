package org.lwjgl.openal;

/**
 * ALC_SOFT_system_events stand-in (Minecraft 26.3 uses it to follow audio device changes).
 * The bundled OpenAL does not expose it, so every event reports "not supported" and Minecraft
 * falls back to polling the device list.
 */
public final class SOFTSystemEvents {
    private SOFTSystemEvents() {}

    public static final int
        ALC_PLAYBACK_DEVICE_SOFT = 0x19D4,
        ALC_CAPTURE_DEVICE_SOFT = 0x19D5,
        ALC_EVENT_TYPE_DEFAULT_DEVICE_CHANGED_SOFT = 0x19D6,
        ALC_EVENT_TYPE_DEVICE_ADDED_SOFT = 0x19D7,
        ALC_EVENT_TYPE_DEVICE_REMOVED_SOFT = 0x19D8,
        ALC_EVENT_SUPPORTED_SOFT = 0x19D9,
        ALC_EVENT_NOT_SUPPORTED_SOFT = 0x19DA;

    public static int alcEventIsSupportedSOFT(int eventType, int deviceType) {
        return ALC_EVENT_NOT_SUPPORTED_SOFT;
    }

    public static boolean alcEventControlSOFT(int[] events, boolean enable) {
        return false;
    }

    public static boolean alcEventControlSOFT(java.nio.IntBuffer events, boolean enable) {
        return false;
    }

    public static void alcEventCallbackSOFT(SOFTSystemEventProcI callback, long userParam) {}
}
