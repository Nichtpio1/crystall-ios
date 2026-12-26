package net.crystall.mod.gui;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.List;
import net.crystall.mod.Config;
import net.crystall.mod.Crystall;
import net.crystall.mod.Words;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.multiplayer.ConnectScreen;
import net.minecraft.client.gui.screen.world.WorldIcon;
import net.minecraft.client.network.ServerAddress;
import net.minecraft.client.network.ServerInfo;
import net.minecraft.client.option.ServerList;
import net.minecraft.client.texture.NativeImage;
import net.minecraft.util.Identifier;
import net.minecraft.world.level.storage.LevelSummary;

/** The world or server that was played last */
public final class LastPlayed {
    public final String name;
    public final long when;
    private final String world;
    private final String address;
    private final Path icon;

    private LastPlayed(String name, long when, String world, String address, Path icon) {
        this.name = name;
        this.when = when;
        this.world = world;
        this.address = address;
        this.icon = icon;
    }

    /** Called for every server one joins */
    public static void joined(ServerInfo info) {
        if (info != null && !info.isRealm() && !info.isLocal()) {
            Config.set("server.name", info.name);
            Config.set("server.address", info.address);
            Config.set("server.when", "" + System.currentTimeMillis());
        }
    }

    /** Reads the worlds in the background and calls back on the game's thread; null when there is nothing yet */
    public static void find(java.util.function.Consumer<LastPlayed> then) {
        MinecraftClient client = MinecraftClient.getInstance();
        LastPlayed server = null;
        String address = Config.get("server.address", "");
        if (!address.isEmpty()) {
            long when = 0;
            try {
                when = Long.parseLong(Config.get("server.when", "0"));
            } catch (NumberFormatException e) {
                // not written by this mod
            }
            server = new LastPlayed(Config.get("server.name", address), when, null, address, null);
        }
        LastPlayed other = server;
        try {
            client.getLevelStorage().loadSummaries(client.getLevelStorage().getLevelList()).whenComplete((List<LevelSummary> all, Throwable error) -> client.execute(() -> {
                LastPlayed world = error != null ? null : all.stream().filter(s -> !s.isUnavailable() && !s.isLocked() && s.isVersionAvailable()).max(Comparator.comparingLong(LevelSummary::getLastPlayed))
                    .map(s -> new LastPlayed(s.getDisplayName(), s.getLastPlayed(), s.getName(), null, s.getIconPath())).orElse(null);
                then.accept(world == null || other != null && other.when > world.when ? other : world);
            }));
        } catch (Exception e) {
            Crystall.LOGGER.warn("The worlds could not be listed: {}", e.toString());
            then.accept(other);
        }
    }

    public Identifier picture() {
        if (icon == null || !Files.isRegularFile(icon)) {
            return null;
        }
        try (InputStream in = Files.newInputStream(icon)) {
            WorldIcon picture = WorldIcon.forWorld(MinecraftClient.getInstance().getTextureManager(), "crystall_" + world.toLowerCase().replaceAll("[^a-z0-9]", "_"));
            picture.load(NativeImage.read(in));
            return picture.getTextureId();
        } catch (IOException | IllegalArgumentException e) {
            return null;
        }
    }

    public String details() {
        return Words.of(world != null ? "world" : "server") + ", " + ago(when);
    }

    private static String ago(long when) {
        long minutes = (System.currentTimeMillis() - when) / 60000;
        if (minutes < 2) {
            return Words.of("now");
        }
        if (minutes < 60) {
            return Words.of("minutes", minutes);
        }
        if (minutes < 24 * 60) {
            return Words.of("hours", minutes / 60);
        }
        long days = minutes / 60 / 24;
        return days == 1 ? Words.of("yesterday") : Words.of("days", days);
    }

    public void play(Screen from) {
        MinecraftClient client = MinecraftClient.getInstance();
        if (world != null) {
            client.createIntegratedServerLoader().start(world, () -> client.setScreen(from));
            return;
        }
        ServerList list = new ServerList(client);
        list.loadFile();
        ServerInfo info = list.get(address);
        if (info == null) {
            info = new ServerInfo(name, address, ServerInfo.ServerType.OTHER);
        }
        ConnectScreen.connect(from, client, ServerAddress.parse(address), info, false, null);
    }
}
