package net.crystall.mcef;

import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CopyOnWriteArrayList;
import net.dimaskama.mcef.api.MCEFApi;
import net.dimaskama.mcef.api.MCEFBrowser;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/** MCEFApi backed by iOS web views. There is nothing to download, so it is ready at once. */
public final class CrystallMCEF implements MCEFApi {
    static final Logger LOGGER = LoggerFactory.getLogger("mcef-modern (Crystall)");
    static final List<CrystallBrowser> BROWSERS = new CopyOnWriteArrayList<>();

    private static final CrystallMCEF INSTANCE = new CrystallMCEF();
    private static volatile Init init;

    private CrystallMCEF() {
    }

    public static Initialization initialize() {
        Init current = init;
        if (current == null) {
            synchronized (CrystallMCEF.class) {
                if (init == null) init = new Init();
                current = init;
            }
        }
        return current;
    }

    @Override
    public MCEFBrowser createBrowser(String url, boolean transparent) {
        if (NativeWebView.LOAD_ERROR != null) {
            throw new IllegalStateException("Crystall's web view library is missing", NativeWebView.LOAD_ERROR);
        }
        CrystallBrowser browser = new CrystallBrowser(url, transparent);
        BROWSERS.add(browser);
        return browser;
    }

    static void tick() {
        for (CrystallBrowser browser : BROWSERS) {
            browser.pollEvents();
        }
    }

    static void closeAll() {
        for (CrystallBrowser browser : BROWSERS) {
            browser.close();
        }
    }

    private static final class Init implements Initialization {
        private final CompletableFuture<MCEFApi> future;

        Init() {
            if (NativeWebView.LOAD_ERROR == null) {
                LOGGER.info("Browser API ready (iOS web views instead of Chromium)");
                future = CompletableFuture.completedFuture(INSTANCE);
            } else {
                LOGGER.error("Could not load Crystall's web view library", NativeWebView.LOAD_ERROR);
                future = CompletableFuture.failedFuture(NativeWebView.LOAD_ERROR);
            }
        }

        @Override
        public Stage getStage() {
            return Stage.DONE;
        }

        @Override
        public float getPercentage() {
            return 1.0f;
        }

        @Override
        public CompletableFuture<MCEFApi> getFuture() {
            return future;
        }
    }
}
