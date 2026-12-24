package net.crystall.bench;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/** What Crystall asks for (plan.json) and what comes out of it (result.json, next to it). */
final class Plan {
    static final class Test {
        String id;
        String name;
        /** View distance in chunks, 0: as the player has it. */
        int view;
        /** Clouds, shadows, smooth light and leaves: null leaves them as they are. */
        Boolean fancy;
        /** The file in shaderpacks, "" for none; null leaves it as it is. */
        String pack;
    }

    static final class Result {
        String id;
        String name;
        double fps;
        /** The slowest hundredth of the frames. */
        double low;
        /** The screen shows no more than this. */
        int limit;
        /** 0 cool to 3 critical, -1 not known. */
        int heat;
    }

    static final class Report {
        String minecraft;
        long date;
        boolean done;
        /** The test that was going on: a game that ends in the middle leaves it here. */
        String running;
        /** The id of the test whose settings the player took. */
        String taken;
        List<Result> results = new ArrayList<>();
    }

    private static final Gson GSON = new GsonBuilder().disableHtmlEscaping().create();

    int seconds = 20;
    List<Test> tests = new ArrayList<>();
    Map<String, String> words = Map.of();

    static Plan read(Path file) throws IOException {
        Plan plan = GSON.fromJson(Files.readString(file), Plan.class);
        if (plan == null || plan.tests == null || plan.tests.isEmpty()) {
            throw new IOException("no tests in " + file);
        }
        plan.seconds = Math.clamp(plan.seconds, 5, 120);
        return plan;
    }

    String word(String key, String standard) {
        return this.words == null ? standard : this.words.getOrDefault(key, standard);
    }

    static void write(Path file, Report report) {
        try {
            Path part = file.resolveSibling(file.getFileName() + ".part");
            Files.writeString(part, GSON.toJson(report));
            Files.move(part, file, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException e) {
            Bench.LOGGER.warn("Can't write {}", file, e);
        }
    }
}
