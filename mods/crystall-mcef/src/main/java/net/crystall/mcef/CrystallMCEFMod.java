package net.crystall.mcef;

import net.fabricmc.api.ClientModInitializer;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientLifecycleEvents;
import net.fabricmc.fabric.api.client.event.lifecycle.v1.ClientTickEvents;

public final class CrystallMCEFMod implements ClientModInitializer {
    @Override
    public void onInitializeClient() {
        ClientTickEvents.END_CLIENT_TICK.register(client -> CrystallMCEF.tick());
        ClientLifecycleEvents.CLIENT_STOPPING.register(client -> CrystallMCEF.closeAll());
    }
}
