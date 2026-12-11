// API of MCEF Modern by DimasKama (LGPL-2.1, https://github.com/DimasKama/mcef-modern), kept with the
// same signatures so that mods built for MCEF Modern work with Crystall's iOS web views.
package net.dimaskama.mcef.api;

import java.util.concurrent.CompletableFuture;
import net.crystall.mcef.CrystallMCEF;

public interface MCEFApi {

    static Initialization initialize() {
        return CrystallMCEF.initialize();
    }

    static CompletableFuture<MCEFApi> getInstanceFuture() {
        return initialize().getFuture();
    }

    static MCEFApi getInstance() {
        return getInstanceFuture().join();
    }

    MCEFBrowser createBrowser(String url, boolean transparent);

    interface Initialization {

        Stage getStage();

        float getPercentage();

        CompletableFuture<MCEFApi> getFuture();

        default boolean isDone() {
            return getFuture().isDone();
        }

        enum Stage {
            NOT_STARTED,
            DOWNLOADING,
            EXTRACTING,
            INSTALL,
            INITIALIZING,
            DONE
        }
    }
}
