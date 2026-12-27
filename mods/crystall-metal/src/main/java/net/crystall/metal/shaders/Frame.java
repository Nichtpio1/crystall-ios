package net.crystall.metal.shaders;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import net.crystall.metal.CM;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.network.ClientPlayerEntity;
import net.minecraft.client.render.Camera;
import net.minecraft.client.render.GameRenderer;
import net.minecraft.client.render.state.SkyRenderState;
import net.minecraft.entity.effect.StatusEffects;
import net.minecraft.item.BlockItem;
import net.minecraft.item.ItemStack;
import net.minecraft.util.Hand;
import net.minecraft.util.math.BlockPos;
import net.minecraft.util.math.Vec3d;
import net.minecraft.world.LightType;
import org.joml.Matrix4f;
import org.joml.Vector3f;
import org.joml.Vector4f;

/** The values of the uniforms, once per frame. */
public final class Frame {
    public record Input(Camera camera0, Vec3d camera, Matrix4f view, Matrix4f projection, Vector4f fogColor, SkyRenderState sky, float tick) {
    }

    private record Custom(String name, boolean uniform, int size, Expression value) {
    }

    private final UniformBlock u;
    private final List<Custom> customs = new ArrayList<>();
    private final Map<String, double[]> variables = new HashMap<>();
    private final float sunPath, shadowDistance, shadowInterval, renderMultiplier;
    private final float wetTime, dryTime, eyeTime, centerTime, ambient;
    private final Matrix4f shadowView = new Matrix4f(), drawnShadowView = new Matrix4f();
    /** Where the camera was when the shadow map was drawn; null: there is none yet */
    private @org.jspecify.annotations.Nullable Vec3d shadowCamera;
    private boolean shadowOld;
    private final Matrix4f previousView = new Matrix4f(), previousProjection = new Matrix4f();
    private Vec3d previousCamera;
    // Far from the middle of the world a place as floats only steps in centimetres: the smoothed picture smears, waves and
    // clouds break into stripes. As OptiFine and Iris do, shader packs get x and z counted from a round place nearby
    private double shiftX, shiftZ;
    private long lastNanos;
    private float counter, wetness, centerSmooth;
    private float eyeBlock, eyeSky;
    private int frames;
    private boolean warned;

    public Frame(ShaderPack pack, UniformBlock block, Map<String, String> settings) {
        this.u = block;
        this.sunPath = number(settings, "sunPathRotation", 0);
        this.shadowDistance = number(settings, "shadowDistance", 160);
        this.shadowInterval = number(settings, "shadowIntervalSize", 2);
        this.renderMultiplier = number(settings, "shadowDistanceRenderMul", -1);
        this.wetTime = number(settings, "wetnessHalflife", 600) * 0.05F;
        this.dryTime = number(settings, "drynessHalflife", 200) * 0.05F;
        this.eyeTime = number(settings, "eyeBrightnessHalflife", 10) * 0.05F;
        this.centerTime = number(settings, "centerDepthHalflife", 1) * 0.05F;
        this.ambient = number(settings, "ambientOcclusionLevel", 1);
        pack.properties.forEach((k, v) -> {
            String[] p = k.split("\\.");
            if (p.length == 3 && (p[0].equals("uniform") || p[0].equals("variable"))) {
                try {
                    int size = p[1].contains("vec") ? p[1].charAt(p[1].length() - 1) - '0' : 1;
                    this.customs.add(new Custom(p[2], p[0].equals("uniform"), size, new Expression(v)));
                } catch (RuntimeException e) {
                    CM.LOGGER.warn("Shader pack {}: can't read {} = {}: {}", pack.name, k, v, e.getMessage());
                }
            }
        });
    }

    private static float number(Map<String, String> m, String k, float standard) {
        try {
            return m.containsKey(k) ? Float.parseFloat(m.get(k).replaceAll("[fF]$", "")) : standard;
        } catch (NumberFormatException e) {
            return standard;
        }
    }

    private static float smooth(float have, float want, float halfLife, float seconds) {
        return halfLife <= 0 ? want : want + (have - want) * (float) Math.pow(0.5, seconds / halfLife);
    }

    private void vector(String name, Vector3f v) {
        this.u.set(name, v.x, v.y, v.z);
    }

    private void vector(String name, Vec3d v) {
        this.u.set(name, v.x, v.y, v.z);
    }

    /** Whether a chunk section around a point (seen from the camera) can throw a shadow into the map */
    public boolean inShadow(double x, double y, double z) {
        float r = this.shadowDistance + 14;
        if (this.renderMultiplier > 0) {
            float m = this.shadowDistance * this.renderMultiplier + 14;
            if (x * x + y * y + z * z > m * m) {
                return false;
            }
        }
        Matrix4f m = this.shadowView;
        double sx = m.m00() * x + m.m10() * y + m.m20() * z + m.m30();
        double sy = m.m01() * x + m.m11() * y + m.m21() * z + m.m31();
        return Math.abs(sx) < r && Math.abs(sy) < r;
    }

    /**
     * Minecraft shakes the picture (walking, being hurt) in its projection matrix. Packs take single numbers out of that
     * matrix to get from depth to distance, so it has to be a plain one; the movement belongs to the view matrix.
     */
    static Matrix4f withoutBobbing(Matrix4f p, Matrix4f bob) {
        // p = plain * bob. The last row of a plain projection is 0, 0, -1, 0 and the first two have one number each
        float a = (float) Math.sqrt(p.m00() * p.m00() + p.m10() * p.m10() + p.m20() * p.m20());
        float b = (float) Math.sqrt(p.m01() * p.m01() + p.m11() * p.m11() + p.m21() * p.m21());
        float l = p.m03() * p.m03() + p.m13() * p.m13() + p.m23() * p.m23();
        if (Math.abs(l - 1) > 0.01F || a == 0 || b == 0) {
            bob.identity();
            return p;
        }
        bob.set(
            p.m00() / a, p.m01() / b, -p.m03(), 0,
            p.m10() / a, p.m11() / b, -p.m13(), 0,
            p.m20() / a, p.m21() / b, -p.m23(), 0,
            p.m30() / a, p.m31() / b, -p.m33(), 1
        );
        float c = -(p.m02() * p.m03() + p.m12() * p.m13() + p.m22() * p.m23()) / l;
        float d = p.m32() + c * p.m33();
        return new Matrix4f(a, 0, 0, 0, 0, b, 0, 0, 0, 0, c, -1, 0, 0, d, 0);
    }

    /**
     * @param shadows whether a shadow map can be drawn in this frame
     * @return whether it has to be. Every second frame uses the last one again: the sun hardly moves, and the camera's movement is added here.
     */
    public boolean fill(Input in, int width, int height, float centerDepth, boolean shadows) {
        MinecraftClient mc = MinecraftClient.getInstance();
        ClientPlayerEntity player = mc.player;
        long now = System.nanoTime();
        float dt = this.lastNanos == 0 ? 0.016F : Math.min(1, (now - this.lastNanos) / 1e9F);
        this.lastNanos = now;
        this.counter = (this.counter + dt) % 3600;
        this.frames = (this.frames + 1) % 720720;
        boolean first = this.previousCamera == null;
        Matrix4f bob = new Matrix4f();
        Matrix4f projection = withoutBobbing(in.projection, bob);
        Matrix4f view = bob.mul(in.view, new Matrix4f());
        if (first) {
            this.previousCamera = in.camera;
            this.previousView.set(view);
            this.previousProjection.set(projection);
        }
        this.u.set("viewBobbing", bob);
        this.u.set("viewBobbingInverse", bob.invert(new Matrix4f()));
        this.u.set("gbufferModelView", view);
        this.u.set("gbufferModelViewInverse", view.invert(new Matrix4f()));
        this.u.set("gbufferPreviousModelView", this.previousView);
        this.u.set("gbufferProjection", projection);
        this.u.set("gbufferProjectionInverse", projection.invert(new Matrix4f()));
        this.u.set("gbufferPreviousProjection", this.previousProjection);
        if (Math.abs(in.camera.x + this.shiftX) > 30000 || Math.abs(in.camera.z + this.shiftZ) > 30000) {
            this.shiftX = -30000 * Math.rint(in.camera.x / 30000);
            this.shiftZ = -30000 * Math.rint(in.camera.z / 30000);
        }
        this.vector("cameraPosition", in.camera.add(this.shiftX, 0, this.shiftZ));
        this.vector("previousCameraPosition", this.previousCamera.add(this.shiftX, 0, this.shiftZ));
        this.position("cameraPosition", in.camera);
        this.position("previousCameraPosition", this.previousCamera);
        this.previousView.set(view);
        this.previousProjection.set(projection);
        this.previousCamera = in.camera;

        // The sun: angle 0 is noon in Minecraft, 0.25 for shader packs
        float sky = in.sky.sunAngle / (float) (Math.PI * 2);
        sky -= (float) Math.floor(sky);
        float sunAngle = sky < 0.75F ? sky + 0.25F : sky - 0.75F;
        boolean day = sunAngle <= 0.5F;
        float shadowAngle = day ? sunAngle : sunAngle - 0.5F;
        this.u.set("sunAngle", sunAngle);
        this.u.set("shadowAngle", shadowAngle);
        Matrix4f celestial = new Matrix4f(view).rotateY((float) Math.toRadians(-90)).rotateZ((float) Math.toRadians(this.sunPath))
            .rotateX(sky * (float) (Math.PI * 2));
        Vector3f sun = celestial.transformDirection(new Vector3f(0, 100, 0));
        Vector3f moon = new Vector3f(sun).negate();
        this.vector("sunPosition", sun);
        this.vector("moonPosition", moon);
        this.vector("shadowLightPosition", day ? sun : moon);
        this.vector("upPosition", view.transformDirection(new Vector3f(0, 100, 0)));

        float shadowSky = shadowAngle < 0.25F ? shadowAngle + 0.75F : shadowAngle - 0.25F;
        this.shadowView.identity().translate(0, 0, -100).rotateX((float) Math.toRadians(90)).rotateZ((float) Math.toRadians(shadowSky * -360))
            .rotateX((float) Math.toRadians(this.sunPath));
        if (this.shadowInterval != 0) {
            // Moving in steps keeps the edges of shadows calm
            float half = this.shadowInterval / 2;
            this.shadowView.translate((float) (in.camera.x % this.shadowInterval) - half, (float) (in.camera.y % this.shadowInterval) - half,
                (float) (in.camera.z % this.shadowInterval) - half);
        }
        boolean shadow = shadows && (this.shadowCamera == null || this.shadowOld || in.camera.squaredDistanceTo(this.shadowCamera) > 16);
        if (shadow) {
            this.drawnShadowView.set(this.shadowView);
            this.shadowCamera = in.camera;
        } else if (this.shadowCamera != null) {
            this.shadowView.set(this.drawnShadowView).translate((float) (in.camera.x - this.shadowCamera.x), (float) (in.camera.y - this.shadowCamera.y),
                (float) (in.camera.z - this.shadowCamera.z));
        }
        this.shadowOld = !shadow;
        float near = 0.05F;
        float far = 256;
        Matrix4f shadowProjection = new Matrix4f().identity().m00(1 / this.shadowDistance).m11(1 / this.shadowDistance).m22(2 / (near - far)).m32(-(far + near) / (far - near));
        this.u.set("shadowModelView", this.shadowView);
        this.u.set("shadowModelViewInverse", this.shadowView.invert(new Matrix4f()));
        this.u.set("shadowProjection", shadowProjection);
        this.u.set("shadowProjectionInverse", shadowProjection.invert(new Matrix4f()));

        float distance = mc.options.getClampedViewDistance() * 16;
        this.u.set("near", 0.05);
        this.u.set("far", distance);
        this.u.set("viewWidth", width);
        this.u.set("viewHeight", height);
        this.u.set("aspectRatio", (double) width / height);
        this.u.set("frameTime", dt);
        this.u.set("frameTimeCounter", this.counter);
        this.u.set("frameCounter", this.frames);
        this.u.set("fogColor", in.fogColor.x, in.fogColor.y, in.fogColor.z);
        //#part skyColor
        int c = in.sky.skyColor;
        this.u.set("skyColor", (c >> 16 & 255) / 255.0, (c >> 8 & 255) / 255.0, (c & 255) / 255.0);
        //#end part
        this.u.set("fogStart", distance * 0.75);
        this.u.set("fogEnd", distance);
        this.u.set("fogDensity", 0);
        this.u.set("fogMode", 9729);
        this.u.set("alphaTestRef", 0.1);
        this.u.set("ambientLight", 0);
        this.u.set("cloudHeight", 192);
        this.u.set("renderStage", 0);
        this.u.set("isRightHanded", 1);
        this.u.set("heightLimit", mc.world.getHeight());
        this.u.set("logicalHeightLimit", mc.world.getDimension().logicalHeight());
        this.u.set("bedrockLevel", mc.world.getBottomY());
        this.u.set("seaLevel", mc.world.getSeaLevel());
        this.u.set("hasCeiling", mc.world.getDimension().hasCeiling() ? 1 : 0);
        this.u.set("hasSkylight", mc.world.getDimension().hasSkyLight() ? 1 : 0);
        this.u.set("moonPhase", in.sky.moonPhase == null ? 0 : in.sky.moonPhase.ordinal());
        long time = mc.world.getTimeOfDay();
        this.u.set("worldTime", Math.floorMod(time, 24000L));
        this.u.set("worldDay", Math.floorDiv(time, 24000L));

        float rain = mc.world.getRainGradient(in.tick);
        this.u.set("rainStrength", rain);
        this.u.set("thunderStrength", mc.world.getThunderGradient(in.tick));
        this.wetness = first ? rain : smooth(this.wetness, rain, rain > this.wetness ? this.wetTime : this.dryTime, dt);
        this.u.set("wetness", this.wetness);
        this.centerSmooth = first ? centerDepth : smooth(this.centerSmooth, centerDepth, this.centerTime, dt);
        this.u.set("centerDepthSmooth", this.centerSmooth);
        this.u.set("screenBrightness", mc.options.getGamma().getValue());
        this.u.set("hideGUI", mc.options.hudHidden ? 1 : 0);
        this.u.set("firstPersonCamera", mc.options.getPerspective().isFirstPerson() ? 1 : 0);

        this.u.set("isEyeInWater", switch (in.camera0.getSubmersionType()) {
            case WATER -> 1;
            case LAVA -> 2;
            case POWDER_SNOW -> 3;
            default -> 0;
        });
        BlockPos eye = BlockPos.ofFloored(player.getCameraPosVec(in.tick));
        float block = mc.world.getLightLevel(LightType.BLOCK, eye) * 16;
        float light = mc.world.getLightLevel(LightType.SKY, eye) * 16;
        this.eyeBlock = first ? block : smooth(this.eyeBlock, block, this.eyeTime, dt);
        this.eyeSky = first ? light : smooth(this.eyeSky, light, this.eyeTime, dt);
        this.u.set("eyeBrightness", block, light);
        this.u.set("eyeBrightnessSmooth", this.eyeBlock, this.eyeSky);
        this.u.set("eyeAltitude", player.getEyeY());
        this.vector("eyePosition", player.getCameraPosVec(in.tick));
        this.vector("relativeEyePosition", in.camera.subtract(player.getCameraPosVec(in.tick)));
        this.vector("playerLookVector", player.getRotationVec(in.tick));
        this.u.set("nightVision", player.hasStatusEffect(StatusEffects.NIGHT_VISION) ? GameRenderer.getNightVisionStrength(player, in.tick) : 0);
        this.u.set("blindness", player.hasStatusEffect(StatusEffects.BLINDNESS) ? 1 : 0);
        this.u.set("darknessFactor", player.getEffectFadeFactor(StatusEffects.DARKNESS, in.tick));
        this.u.set("is_sneaking", player.isInSneakingPose() ? 1 : 0);
        this.u.set("is_sprinting", player.isSprinting() ? 1 : 0);
        this.u.set("is_hurt", player.hurtTime > 0 ? 1 : 0);
        this.u.set("is_invisible", player.isInvisible() ? 1 : 0);
        this.u.set("is_burning", player.isOnFire() ? 1 : 0);
        this.u.set("is_on_ground", player.isOnGround() ? 1 : 0);
        this.u.set("isSpectator", player.isSpectator() ? 1 : 0);
        this.u.set("currentPlayerHealth", player.getHealth() / player.getMaxHealth());
        this.u.set("maxPlayerHealth", player.getMaxHealth());
        this.u.set("currentPlayerHunger", player.getHungerManager().getFoodLevel() / 20.0);
        this.u.set("maxPlayerHunger", 20);
        this.u.set("currentPlayerAir", Math.max(0, player.getAir()) / (double) player.getMaxAir());
        this.u.set("maxPlayerAir", player.getMaxAir());
        this.held("heldItemId", "heldBlockLightValue", player.getStackInHand(Hand.MAIN_HAND));
        this.held("heldItemId2", "heldBlockLightValue2", player.getStackInHand(Hand.OFF_HAND));
        var biome = mc.world.getBiome(BlockPos.ofFloored(in.camera));
        this.u.set("temperature", biome.value().getTemperature());
        this.u.set("biome", biome.getKey().map(k -> Values.biomeId(k.getValue().getPath())).orElse(-1));
        this.u.set("biome_precipitation", !biome.value().hasPrecipitation() ? 0 : biome.value().getTemperature() < 0.15F ? 2 : 1);
        this.u.set("rainfall", biome.value().hasPrecipitation() ? 0.5 : 0);
        LocalDateTime d = LocalDateTime.now();
        this.u.set("currentDate", d.getYear(), d.getMonthValue(), d.getDayOfMonth());
        this.u.set("currentTime", d.getHour(), d.getMinute(), d.getSecond());
        this.u.set("atlasSize", 1024, 1024);
        var atlas = mc.getTextureManager().getTexture(net.minecraft.client.texture.SpriteAtlasTexture.BLOCK_ATLAS_TEXTURE).getGlTexture();
        this.u.set("atlasSize", atlas.getWidth(0), atlas.getHeight(0));
        this.u.set("terrainTextureSize", atlas.getWidth(0), atlas.getHeight(0));
        this.custom(dt);
        return shadow;
    }

    private void position(String name, Vec3d p) {
        double x = Math.floor(p.x);
        double y = Math.floor(p.y);
        double z = Math.floor(p.z);
        this.u.set(name + "Int", x, y, z);
        this.u.set(name + "Fract", p.x - x, p.y - y, p.z - z);
    }

    private void held(String id, String light, ItemStack stack) {
        this.u.set(id, -1);
        this.u.set(light, stack.getItem() instanceof BlockItem b ? b.getBlock().getDefaultState().getLuminance() : 0);
    }

    private double[] value(String name) {
        double[] v = this.variables.get(name);
        if (v != null) {
            return v;
        }
        String t = this.u.type(name);
        if (t == null) {
            return null;
        }
        int n = t.charAt(t.length() - 1) - '0';
        boolean matrix = t.startsWith("mat");
        double[] r = new double[matrix ? n * n : t.contains("vec") ? n : 1];
        for (int i = 0; i < r.length; i++) {
            // Every column of a matrix takes the room of four numbers
            r[i] = this.u.get(name, matrix ? i / n * 4 + i % n : i);
        }
        return r;
    }

    private void custom(float dt) {
        Expression.frameTime = dt;
        for (Custom c : this.customs) {
            try {
                double[] v = c.value.eval(this::value);
                if (v.length < c.size) {
                    double[] w = new double[c.size];
                    java.util.Arrays.fill(w, v[v.length - 1]);
                    System.arraycopy(v, 0, w, 0, v.length);
                    v = w;
                }
                this.variables.put(c.name, v);
                if (c.uniform) {
                    this.u.set(c.name, v.length > c.size ? java.util.Arrays.copyOf(v, c.size) : v);
                }
            } catch (RuntimeException e) {
                if (!this.warned) {
                    this.warned = true;
                    CM.LOGGER.warn("The custom uniform {} can't be calculated", c.name, e);
                }
            }
        }
    }
}
