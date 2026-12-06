package org.crystall.sound;

import java.util.LinkedHashSet;
import java.util.Set;
import javax.sound.sampled.Mixer;
import javax.sound.sampled.spi.MixerProvider;

/**
 * Gives Java Sound a mixer on iOS, where the JDK has none.
 * Registered in META-INF/services; Java Sound creates it with whatever class loader the
 * calling thread has. The working mixer lives in the class loader that loaded GLFW (and with
 * it the launcher binary), which under Fabric or Forge is the game's loader, so look for it.
 */
public final class CrystallMixerProvider extends MixerProvider {
    private static final String BACKEND = "org.crystall.sound.IOSAudio";
    private static final long RETRY_NANOS = 2_000_000_000L;

    private static volatile Mixer mixer;
    private static long lastTry;
    private static boolean tried;

    public CrystallMixerProvider() {
    }

    @Override
    public Mixer.Info[] getMixerInfo() {
        Mixer m = mixer();
        return m == null ? new Mixer.Info[0] : new Mixer.Info[]{m.getMixerInfo()};
    }

    @Override
    public Mixer getMixer(Mixer.Info info) {
        Mixer m = mixer();
        if (m != null && (info == null || m.getMixerInfo().equals(info))) {
            return m;
        }
        throw new IllegalArgumentException("Mixer not supported: " + info);
    }

    private static Mixer mixer() {
        Mixer m = mixer;
        if (m != null) {
            return m;
        }
        synchronized (CrystallMixerProvider.class) {
            if (mixer != null) {
                return mixer;
            }
            long now = System.nanoTime();
            // Before the game has loaded GLFW there is nothing to find; don't scan on every call
            if (tried && now - lastTry < RETRY_NANOS) {
                return null;
            }
            tried = true;
            lastTry = now;
            mixer = find();
            return mixer;
        }
    }

    private static Mixer find() {
        Set<ClassLoader> loaders = new LinkedHashSet<>();
        add(loaders, CrystallMixerProvider.class.getClassLoader());
        add(loaders, Thread.currentThread().getContextClassLoader());
        add(loaders, ClassLoader.getSystemClassLoader());
        for (Thread thread : allThreads()) {
            try {
                add(loaders, thread.getContextClassLoader());
            } catch (SecurityException e) {
                // skip
            }
        }
        for (ClassLoader loader : loaders) {
            try {
                Class<?> backend = Class.forName(BACKEND, true, loader);
                Object m = backend.getMethod("mixerIfReady").invoke(null);
                if (m instanceof Mixer) {
                    return (Mixer) m;
                }
            } catch (Throwable e) {
                // not in this loader
            }
        }
        return null;
    }

    private static void add(Set<ClassLoader> loaders, ClassLoader loader) {
        if (loader != null) {
            loaders.add(loader);
        }
    }

    private static Thread[] allThreads() {
        ThreadGroup group = Thread.currentThread().getThreadGroup();
        while (group != null && group.getParent() != null) {
            group = group.getParent();
        }
        if (group == null) {
            return new Thread[0];
        }
        Thread[] threads = new Thread[group.activeCount() + 32];
        int count = group.enumerate(threads, true);
        Thread[] result = new Thread[count];
        System.arraycopy(threads, 0, result, 0, count);
        return result;
    }
}
