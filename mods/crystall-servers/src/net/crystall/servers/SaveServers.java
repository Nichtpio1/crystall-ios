// Crystall Servers: keeps what you saw on a server, for the World Viewer.
// Copyright (C) 2026 Nichtpino1. GPL-3.0-or-later, see LICENSE in the repository.
package net.crystall.servers;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.lang.reflect.Modifier;
import java.util.IdentityHashMap;
import java.util.Map;
import java.util.concurrent.Executor;
import java.util.concurrent.atomic.AtomicReferenceArray;
import net.fabricmc.api.ClientModInitializer;

/**
 * Bobby saves a chunk when it goes out of sight. The ones around you when you leave the server were never out of
 * sight, so they would be missing. This asks Bobby to save them too, a few at a time, while you play.
 *
 * Nothing here has one of Minecraft's names: they are different in every version. What is needed is found by its shape,
 * so the same file works from 1.16 on.
 */
public final class SaveServers implements ClientModInitializer {
    private static final long SETTLE = 3_000, AGAIN = 120_000;

    private Object game;
    private Field levelField, sourceField, storageField, chunksField;
    private Method managerMethod, save, storageOf, serialize, store, lightOf, positionOf;
    /** When a chunk was first seen or last saved. */
    private Map<Object, Long> known = new IdentityHashMap<>();
    private Object lastManager;
    private int saved;
    private boolean broken;

    @Override
    public void onInitializeClient() {
        Thread t = new Thread(this::run, "Crystall Servers");
        t.setDaemon(true);
        t.setPriority(Thread.MIN_PRIORITY);
        t.start();
    }

    private void run() {
        try {
            Class<?> loader = Class.forName("net.fabricmc.loader.api.FabricLoader");
            Object instance = loader.getMethod("getInstance").invoke(null);
            Method get = loader.getMethod("getGameInstance");
            while (game == null) {
                Thread.sleep(1000);
                game = get.invoke(instance);
            }
            while (!broken) {
                Thread.sleep(250);
                // Chunks belong to the game's own thread
                ((Executor) game).execute(this::some);
            }
        } catch (InterruptedException e) {
            // The game ends
        } catch (Throwable e) {
            System.out.println("[Crystall Servers] does not work here: " + e);
        }
    }

    /** Saves a few chunks. */
    private void some() {
        if (broken) return;
        try {
            Object manager = manager();
            if (manager != lastManager) {
                if (lastManager != null) System.out.println("[Crystall Servers] kept " + saved + " chunks");
                lastManager = manager;
                known = new IdentityHashMap<>();
                saved = 0;
            }
            if (manager == null) return;
            AtomicReferenceArray<?> chunks = (AtomicReferenceArray<?>) chunksField.get(storageField.get(source()));
            long now = System.currentTimeMillis();
            Map<Object, Long> still = new IdentityHashMap<>();
            int left = 6;
            for (int i = 0; i < chunks.length(); i++) {
                Object chunk = chunks.get(i);
                if (chunk == null) continue;
                Long at = known.get(chunk);
                // New ones wait a moment, their neighbours and last changes are still on the way
                if (at == null) at = now + SETTLE;
                if (at <= now && left > 0) {
                    left--;
                    save(manager, chunk);
                    saved++;
                    at = now + AGAIN;
                }
                still.put(chunk, at);
            }
            known = still;
        } catch (Throwable e) {
            broken = true;
            System.out.println("[Crystall Servers] does not work with this version: " + e);
        }
    }

    private Object source() throws Exception {
        Object level = levelField.get(game);
        return level == null ? null : sourceField.get(level);
    }

    /** Bobby's part of the world one plays in; null in one's own worlds and in the menus. */
    private Object manager() throws Exception {
        if (levelField == null) {
            for (Class<?> c = game.getClass(); c != null && levelField == null; c = c.getSuperclass()) {
                for (Field f : c.getDeclaredFields()) {
                    Field source = Modifier.isStatic(f.getModifiers()) ? null : sourceIn(f.getType());
                    if (source == null) continue;
                    levelField = open(f);
                    sourceField = open(source);
                    break;
                }
            }
            if (levelField == null) throw new IllegalStateException("no world");
        }
        Object source = source();
        if (source == null) return null;
        Object manager = managerMethod.invoke(source);
        if (manager != null && storageField == null) look(source, manager);
        return manager;
    }

    /** The field with the chunks of a world: its type is the one that Bobby gave a method of its own. */
    private Field sourceIn(Class<?> type) {
        if (type.isPrimitive() || type.isArray() || type.getName().startsWith("java.")) return null;
        try {
            for (Field f : type.getDeclaredFields()) {
                if (Modifier.isStatic(f.getModifiers()) || f.getType().isPrimitive() || f.getType().isInterface()) continue;
                for (Method m : f.getType().getMethods()) {
                    if (m.getParameterCount() != 0 || !m.getReturnType().getName().endsWith(".bobby.FakeChunkManager")) continue;
                    managerMethod = m;
                    m.setAccessible(true);
                    return f;
                }
            }
        } catch (LinkageError e) {
            // A class of something that is not installed
        }
        return null;
    }

    private void look(Object source, Object manager) throws Exception {
        for (Class<?> c = source.getClass(); c != null; c = c.getSuperclass()) {
            for (Field f : c.getDeclaredFields()) {
                if (Modifier.isStatic(f.getModifiers()) || f.getType().isPrimitive()) continue;
                for (Field g : f.getType().getDeclaredFields()) {
                    if (g.getType() != AtomicReferenceArray.class || chunksField != null) continue;
                    storageField = open(f);
                    chunksField = open(g);
                }
            }
        }
        if (storageField == null) throw new IllegalStateException("no chunks");
        for (Method m : manager.getClass().getMethods()) {
            if (m.getName().equals("save") && m.getParameterCount() == 1) save = open(m);
            if (m.getName().equals("getStorage") && m.getParameterCount() == 0) storageOf = open(m);
        }
        if (save != null) return;
        // Bobby 1 to 3: the same in two steps
        Class<?> storage = storageOf.getReturnType();
        for (Method m : storage.getDeclaredMethods()) {
            if (m.getName().equals("serialize") && m.getParameterCount() == 2) serialize = open(m);
        }
        for (Method m : storage.getDeclaredMethods()) {
            if (m.getName().equals("save") && m.getParameterCount() == 2 && m.getParameterTypes()[1] == serialize.getReturnType()) store = open(m);
        }
        for (Method m : source.getClass().getMethods()) {
            if (m.getParameterCount() == 0 && m.getReturnType() == serialize.getParameterTypes()[1]) lightOf = open(m);
        }
    }

    private void save(Object manager, Object chunk) throws Exception {
        if (save != null) {
            save.invoke(manager, chunk);
            return;
        }
        if (positionOf == null) {
            for (Method m : chunk.getClass().getMethods()) {
                if (m.getParameterCount() == 0 && m.getReturnType() == store.getParameterTypes()[0]) positionOf = open(m);
            }
        }
        Object storage = storageOf.invoke(manager);
        store.invoke(storage, positionOf.invoke(chunk), serialize.invoke(storage, chunk, lightOf.invoke(source())));
    }

    private static Field open(Field f) { f.setAccessible(true); return f; }
    private static Method open(Method m) { m.setAccessible(true); return m; }
}
