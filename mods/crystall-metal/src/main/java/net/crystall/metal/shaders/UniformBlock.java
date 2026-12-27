package net.crystall.metal.shaders;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.LinkedHashMap;
import java.util.Map;
import org.joml.Matrix4f;

/** All plain uniforms of a shader pack in one block: written once per frame, shared by every program. */
public final class UniformBlock {
    private record Member(String type, String array, int offset) {
    }

    private final Map<String, Member> members = new LinkedHashMap<>();
    private int size;
    private ByteBuffer data;

    public UniformBlock() {
        for (String line : STANDARD.strip().split("\\s*;\\s*")) {
            String[] p = line.strip().split("\\s+", 2);
            for (String name : p[1].split("\\s*,\\s*")) {
                this.add(p[0], name, "");
            }
        }
    }

    private static final String STANDARD = """
        mat4 gbufferModelView, gbufferModelViewInverse, gbufferPreviousModelView, gbufferProjection, gbufferProjectionInverse, gbufferPreviousProjection;
        mat4 viewBobbing, viewBobbingInverse;
        mat4 shadowModelView, shadowModelViewInverse, shadowProjection, shadowProjectionInverse;
        vec3 cameraPosition, previousCameraPosition, fogColor, skyColor, sunPosition, moonPosition, shadowLightPosition, upPosition;
        vec3 eyePosition, relativeEyePosition, playerLookVector, playerBodyVector, cameraPositionFract, previousCameraPositionFract;
        ivec3 cameraPositionInt, previousCameraPositionInt, currentDate, currentTime;
        vec4 lightningBoltPosition, spriteBounds;
        ivec4 blendFunc;
        vec2 crystallLarge;
        ivec2 eyeBrightness, eyeBrightnessSmooth, atlasSize, terrainTextureSize, currentYearTime;
        float frameTime, frameTimeCounter, sunAngle, shadowAngle, rainStrength, wetness, thunderStrength, aspectRatio, viewWidth, viewHeight, near, far;
        float eyeAltitude, nightVision, blindness, darknessFactor, darknessLightFactor, screenBrightness, centerDepthSmooth, playerMood, constantMood;
        float fogStart, fogEnd, fogDensity, alphaTestRef, ambientLight, cloudHeight, cloudTime, temperature, rainfall;
        float currentPlayerHealth, maxPlayerHealth, currentPlayerHunger, maxPlayerHunger, currentPlayerArmor, maxPlayerArmor, currentPlayerAir, maxPlayerAir;
        int heldItemId, heldItemId2, heldBlockLightValue, heldBlockLightValue2, fogMode, fogShape, worldTime, worldDay, moonPhase, frameCounter;
        int isEyeInWater, hideGUI, renderStage, bossBattle, terrainIconSize, biome, biome_category, biome_precipitation;
        int heightLimit, bedrockLevel, logicalHeightLimit, seaLevel, currentColorSpace;
        bool is_sneaking, is_sprinting, is_hurt, is_invisible, is_burning, is_on_ground, firstPersonCamera, isSpectator, hasCeiling, hasSkylight, isRightHanded;
        """;

    /** The name to use in GLSL for a uniform the pack declares; unknown ones get a place too. */
    public String member(String type, String name, String array) {
        Member m = this.members.get(name);
        if (m == null) {
            this.add(type, name, array);
            return "cm_u_" + name;
        }
        return m.type.equals(type) || !m.array.isEmpty() ? "cm_u_" + name : type + "(cm_u_" + name + ")";
    }

    private void add(String type, String name, String array) {
        int align;
        int bytes;
        switch (type) {
            case "vec2", "ivec2", "uvec2", "bvec2" -> align = bytes = 8;
            case "vec3", "ivec3", "uvec3", "bvec3" -> {
                align = 16;
                bytes = 12;
            }
            case "vec4", "ivec4", "uvec4", "bvec4" -> align = bytes = 16;
            case "mat3" -> {
                align = 16;
                bytes = 48;
            }
            case "mat4" -> {
                align = 16;
                bytes = 64;
            }
            default -> align = bytes = 4;
        }
        if (!array.isEmpty()) {
            int n = 1;
            try {
                n = Integer.parseInt(array.replaceAll("[^0-9]", ""));
            } catch (NumberFormatException e) {
                // a size that is not a number: one element is enough to compile
            }
            align = 16;
            bytes = (bytes + 15 & ~15) * n;
        }
        int offset = this.size + align - 1 & -align;
        this.members.put(name, new Member(type, array, offset));
        this.size = offset + bytes;
    }

    public String glsl() {
        StringBuilder s = new StringBuilder("layout(std140) uniform CrystallUniforms {\n");
        this.members.forEach((name, m) -> s.append("    ").append(m.type).append(" cm_u_").append(name).append(m.array).append(";\n"));
        return s.append("};\n").toString();
    }

    public int size() {
        return this.size + 15 & ~15;
    }

    public String type(String name) {
        Member m = this.members.get(name);
        return m == null ? null : m.type;
    }

    /** Where the following values go. */
    public void begin() {
        if (this.data == null || this.data.capacity() < this.size()) {
            this.data = ByteBuffer.allocateDirect(this.size()).order(ByteOrder.nativeOrder());
        }
        this.data.clear();
    }

    public ByteBuffer data() {
        return this.data;
    }

    public void set(String name, double... v) {
        Member m = this.members.get(name);
        if (m == null) {
            return;
        }
        boolean whole = m.type.startsWith("i") || m.type.startsWith("b") || m.type.startsWith("u");
        for (int i = 0; i < v.length; i++) {
            if (whole) {
                this.data.putInt(m.offset + i * 4, (int) v[i]);
            } else {
                this.data.putFloat(m.offset + i * 4, (float) v[i]);
            }
        }
    }

    public void set(String name, Matrix4f v) {
        Member m = this.members.get(name);
        if (m != null) {
            v.get(m.offset, this.data);
        }
    }

    /** One component, for custom uniforms that calculate with others. */
    public double get(String name, int component) {
        Member m = this.members.get(name);
        if (m == null || this.data == null) {
            return 0;
        }
        int at = m.offset + component * 4;
        boolean whole = m.type.startsWith("i") || m.type.startsWith("b") || m.type.startsWith("u");
        return whole ? this.data.getInt(at) : this.data.getFloat(at);
    }
}
