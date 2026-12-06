package org.lwjgl.openal;

/** ALC_SOFT_system_events callback (LWJGL 3.4 API). */
@FunctionalInterface
public interface SOFTSystemEventProcI {
    void invoke(int eventType, int deviceType, long device, int length, long message, long userParam);
}
