//#if packs
package net.crystall.metal;

import java.lang.invoke.MethodHandles;
import java.lang.invoke.VarHandle;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Optional;
import java.util.OptionalDouble;
import mc.BufferBuilder;
import mc.CommandEncoder;
import mc.GpuBuffer;
import mc.GpuTextureView;
import mc.ProjectionType;
import mc.RenderPass;
import mc.RenderSystem;
import mc.RenderTarget;
import net.crystall.metal.gui.ShadersScreen;
import net.crystall.metal.shaders.Frame;
import net.minecraft.client.Minecraft;
import net.minecraft.client.gui.components.Button;
import net.minecraft.client.gui.components.OptionsList;
import net.minecraft.client.gui.screens.Screen;
import net.minecraft.client.gui.screens.options.OptionsSubScreen;
import net.minecraft.client.renderer.GameRenderer;
import net.minecraft.client.renderer.LevelRenderer;
import net.minecraft.client.renderer.Projection;
import net.minecraft.client.renderer.ProjectionMatrixBuffer;
import net.minecraft.client.renderer.RenderBuffers;
import net.minecraft.client.renderer.RenderPipelines;
import net.minecraft.client.renderer.ViewArea;
import net.minecraft.client.renderer.chunk.SectionRenderDispatcher;
import net.minecraft.client.renderer.feature.FeatureRenderDispatcher;
import net.minecraft.client.renderer.state.level.CameraRenderState;
import net.minecraft.client.renderer.state.level.LevelRenderState;
import net.minecraft.network.chat.Component;
import net.minecraft.world.level.CardinalLighting;
import net.minecraft.world.level.block.state.BlockState;
import net.minecraft.world.level.material.FluidState;
import org.joml.Matrix4f;
import org.joml.Vector4f;
import org.jspecify.annotations.Nullable;
import org.lwjgl.system.MemoryUtil;

/**
 * Called from the places in Minecraft that shader packs need. There is no mod loader here: the agent puts the calls into
 * Minecraft's classes when they are loaded (see MetalAgent). Without a pack none of them does anything.
 */
public final class Hooks {
    private Hooks() {
    }

    /** A mistake costs the pack, not the game. */
    private static void failed(String where, Throwable e) {
        CM.LOGGER.error("Shader pack turned off, {} failed", where, e);
        try {
            ShaderRenderer.unload();
            Minecraft.getInstance().levelExtractor.allChanged();
        } catch (Throwable x) {
            CM.LOGGER.error("and could not be cleaned up", x);
        }
    }

    private static Object field(Class<?> owner, String name, @Nullable Object of) throws ReflectiveOperationException {
        Field f = owner.getDeclaredField(name);
        f.setAccessible(true);
        return f.get(of);
    }

    // ---------------------------------------------------------------- the frame

    /** Before Minecraft collects what it wants to draw */
    public static void frame() {
        try {
            Shaders.beforeWorld();
        } catch (Throwable e) {
            failed("loading", e);
        }
    }

    private static final Matrix4f PROJECTION = new Matrix4f(), WORLD = new Matrix4f();
    //#if 26.1
    //#else
    private static FeatureRenderDispatcher.@Nullable PreparedFrame features;
    //#end
    private static boolean handDone, drawingHand;

    public static void projection(org.joml.Matrix4fc m) {
        PROJECTION.set(m);
    }

    //#if 26.1
    //#else
    public static FeatureRenderDispatcher.PreparedFrame prepared(FeatureRenderDispatcher.PreparedFrame f) {
        features = f;
        return f;
    }
    //#end

    /** The world comes next: its projection was the last one. */
    public static void level() {
        handDone = false;
        WORLD.set(PROJECTION);
        if (ShaderRenderer.isActive()) {
            // Packs need the position of every piece of the world as a uniform (26.2 has nothing else)
            //#if 26.3
            Minecraft.getInstance().gameRenderer.gameRenderState().levelRenderState.shouldUseMultiDrawIndirectForTerrain = false;
            //#end
        }
    }

    /** Everything is prepared, nothing is drawn yet. */
    public static void begin() {
        if (!ShaderRenderer.isActive()) {
            return;
        }
        try {
            Minecraft mc = Minecraft.getInstance();
            LevelRenderState state = mc.gameRenderer.gameRenderState().levelRenderState;
            CameraRenderState camera = state.cameraRenderState;
            if (lowerSky == null) {
                lowerSky = lowerSky();
            }
            //#if 26.1
            Matrix4f projection = new Matrix4f(WORLD);
            //#else
            // From Minecraft's depth, 1 to 0, to OpenGL's -1 to 1
            Matrix4f projection = new Matrix4f(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, -2, 0, 0, 0, 1, 1).mul(WORLD);
            //#end
            //#if 26.3
            float partial = camera.cameraEntityPartialTicks;
            //#else
            float partial = mc.gameRenderer.mainCamera().getCameraEntityPartialTicks(mc.getDeltaTracker());
            //#end
            ShaderRenderer.begin(
                new Frame.Input(mc.gameRenderer.mainCamera(), camera.pos, new Matrix4f(camera.viewRotationMatrix), projection, new Vector4f(camera.fogData.color),
                    state.skyRenderState, partial), viewArea(mc.levelRenderer)
            );
        } catch (Throwable e) {
            failed("the start of the world", e);
        }
    }

    private static ViewArea viewArea(LevelRenderer r) throws ReflectiveOperationException {
        //#if 26.1
        return (ViewArea) field(LevelRenderer.class, "viewArea", r);
        //#else
        return r.viewArea();
        //#end
    }

    //#if 26.1
    static Iterable<SectionRenderDispatcher.RenderSection> sections(ViewArea area) {
        return java.util.Arrays.asList(area.sections);
    }
    //#else
    static Iterable<SectionRenderDispatcher.RenderSection> sections(ViewArea area) {
        try {
            @SuppressWarnings("unchecked")
            Iterable<SectionRenderDispatcher.RenderSection> r = (Iterable<SectionRenderDispatcher.RenderSection>) field(ViewArea.class, "sections", area);
            return r;
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }
    //#end

    private static RenderPass pass(String name) {
        RenderTarget main = Minecraft.getInstance().gameRenderer.mainRenderTarget();
        RenderPass pass = RenderSystem.getDevice().createCommandEncoder().createRenderPass(
            //#if 26.1
            () -> name, main.getColorTextureView(), java.util.OptionalInt.empty(), main.getDepthTextureView(), OptionalDouble.empty()
            //#else
            () -> name, main.getColorTextureView(), Optional.empty(), main.getDepthTextureView(), OptionalDouble.empty()
            //#end
        );
        RenderSystem.bindDefaultUniforms(pass);
        return pass;
    }

    /** Animals, players and chests once more, for their shadows */
    //#if 26.1
    static void drawEntities() {
        try {
            LevelRenderer r = Minecraft.getInstance().levelRenderer;
            LevelRenderState state = Minecraft.getInstance().gameRenderer.gameRenderState().levelRenderState;
            Object nodes = field(LevelRenderer.class, "submitNodeStorage", r);
            var matrices = new com.mojang.blaze3d.vertex.PoseStack();
            for (Method m : LevelRenderer.class.getDeclaredMethods()) {
                if (m.getName().equals("submitEntities") || m.getName().equals("submitBlockEntities")) {
                    m.setAccessible(true);
                    m.invoke(r, matrices, state, nodes);
                }
            }
            RenderBuffers buffers = (RenderBuffers) field(LevelRenderer.class, "renderBuffers", r);
            // It forgets what it has drawn: Minecraft collects the same for the picture later
            ((FeatureRenderDispatcher) field(LevelRenderer.class, "featureRenderDispatcher", r)).renderAllFeatures();
            buffers.bufferSource().endBatch();
            buffers.outlineBufferSource().endOutlineBatch();
        } catch (ReflectiveOperationException e) {
            throw new IllegalStateException(e);
        }
    }
    //#else
    static void drawEntities() {
        FeatureRenderDispatcher.PreparedFrame f = features;
        if (f != null) {
            //#if 26.2
            f.executeSolid();
            f.executeTranslucent();
            //#else
            try (RenderPass pass = pass("Shadows of entities")) {
                f.executeSolid(pass);
                f.executeTranslucent(pass);
            }
            //#end
        }
    }
    //#end

    public static void end() {
        //#if 26.1
        //#else
        features = null;
        //#end
        if (!ShaderRenderer.isActive()) {
            return;
        }
        try {
            ShaderRenderer.end();
            //#if 26.1
            if (handFeatures != null) {
                handFeatures.endFrame();
            }
            //#else
            if (handBuffers != null) {
                handBuffers.endFrame();
            }
            //#end
        } catch (Throwable e) {
            failed("the end of the world", e);
        }
    }

    // ---------------------------------------------------------------- between solid and translucent

    private static @Nullable RenderBuffers handBuffers;
    private static @Nullable FeatureRenderDispatcher handFeatures;
    private static @Nullable ProjectionMatrixBuffer handProjection;
    private static final Projection HAND = new Projection();

    //#if 26.2
    /** All solid things are drawn. Packs light the hand with them and work on the picture before the water comes. */
    public static void translucent() {
        if (!ShaderRenderer.drawing()) {
            return;
        }
        try {
            hand();
            ShaderRenderer.beforeTranslucent();
        } catch (Throwable e) {
            failed("the hand", e);
        }
    }

    /** Minecraft's best transparency draws into pictures of its own; packs sort translucent things themselves. */
    public static net.minecraft.client.renderer.@Nullable PostChain transparency(net.minecraft.client.renderer.@Nullable PostChain chain) {
        return ShaderRenderer.isActive() ? null : chain;
    }
    //#else
    /** All solid things are drawn, in a pass that is still open. Packs light the hand with them and work on the picture before the water comes. */
    public static void translucent(RenderPass pass) {
        if (!ShaderRenderer.drawing()) {
            return;
        }
        try {
            CommandEncoder encoder = RenderSystem.getDevice().createCommandEncoder();
            Field open = encoder.getClass().getDeclaredField("isInRenderPass");
            open.setAccessible(true);
            Recorder.passEnded();
            open.setBoolean(encoder, false);
            try {
                hand();
                ShaderRenderer.beforeTranslucent();
            } finally {
                open.setBoolean(encoder, true);
                ShaderRenderer.beginPass(Minecraft.getInstance().gameRenderer.mainRenderTarget().getDepthTextureView());
                ((MetalPass) field(pass.getClass(), "backend", pass)).again();
            }
            RenderSystem.bindDefaultUniforms(pass);
        } catch (Throwable e) {
            failed("the hand", e);
        }
    }

    //#end

    private static void hand() throws Exception {
        if (handDone) {
            return;
        }
        handDone = true;
        Minecraft mc = Minecraft.getInstance();
        GameRenderer r = mc.gameRenderer;
        var state = r.gameRenderState();
        CameraRenderState camera = state.levelRenderState.cameraRenderState;
        if (handFeatures == null) {
            // Minecraft's own one is in use for the world at this moment
            //#if 26.1
            // The buffers are empty between solid and translucent. Minecraft draws them itself while the hand's matrix is still set
            RenderBuffers own = mc.renderBuffers();
            handFeatures = new FeatureRenderDispatcher(new net.minecraft.client.renderer.SubmitNodeStorage(), mc.getModelManager(), own.bufferSource(), mc.getAtlasManager(),
                own.outlineBufferSource(), own.crumblingBufferSource(), mc.font, state);
            //#else
            handBuffers = new RenderBuffers(1);
            handFeatures = new FeatureRenderDispatcher(handBuffers, mc.getModelManager(), mc.getAtlasManager(), mc.font, state);
            //#end
            handProjection = new ProjectionMatrixBuffer("hand with a shader pack");
        }
        Method draw = null;
        for (Method m : GameRenderer.class.getDeclaredMethods()) {
            if (m.getName().equals("renderItemInHand")) {
                draw = m;
            }
        }
        draw.setAccessible(true);
        Object[] arguments = new Object[draw.getParameterCount()];
        for (int k = 0; k < arguments.length; k++) {
            Class<?> type = draw.getParameterTypes()[k];
            arguments[k] = type == CameraRenderState.class ? camera : GpuTextureView.class.isAssignableFrom(type) ? r.mainRenderTarget().getDepthTextureView()
                //#if 26.2
                : type == float.class ? (Object) mc.getDeltaTracker().getGameTimeDeltaPartialTick(false) : camera.viewRotationMatrix;
                //#else
                : state.levelRenderState.playerRenderState;
                //#end
        }
        Field features = GameRenderer.class.getDeclaredField("featureRenderDispatcher");
        features.setAccessible(true);
        Object own = features.get(r);
        //#if 26.1
        Field nodes = GameRenderer.class.getDeclaredField("submitNodeStorage");
        nodes.setAccessible(true);
        Object ownNodes = nodes.get(r);
        //#end
        ShaderRenderer.hand(true);
        RenderSystem.backupProjectionMatrix();
        HAND.setupPerspective(0.05F, camera.depthFar, camera.hudFov, state.windowRenderState.width, state.windowRenderState.height);
        RenderSystem.setProjectionMatrix(handProjection.getBuffer(HAND), ProjectionType.PERSPECTIVE);
        RenderSystem.getModelViewStack().pushMatrix().identity();
        drawingHand = true;
        try {
            features.set(r, handFeatures);
            //#if 26.1
            nodes.set(r, handFeatures.getSubmitNodeStorage());
            //#end
            draw.invoke(r, arguments);
        } finally {
            //#if 26.1
            nodes.set(r, ownNodes);
            //#end
            features.set(r, own);
            drawingHand = false;
            RenderSystem.getModelViewStack().popMatrix();
            RenderSystem.restoreProjectionMatrix();
            ShaderRenderer.hand(false);
        }
    }

    /** Whether the hand is in the picture already */
    public static boolean handDrawn() {
        return handDone && !drawingHand;
    }

    //#if 26.3
    /** Minecraft's best transparency draws into pictures of its own; packs sort translucent things themselves. */
    public static boolean transparency(boolean improved) {
        return improved && !ShaderRenderer.isActive();
    }
    //#end

    // ---------------------------------------------------------------- the sky

    private static @Nullable GpuBuffer lowerSky;

    /** A cone from the rim of Minecraft's disc down to a point far below, seen from inside. */
    private static GpuBuffer lowerSky() {
        ByteBuffer b = MemoryUtil.memAlloc(120).order(ByteOrder.nativeOrder());
        try {
            b.putFloat(0).putFloat(-512).putFloat(0);
            for (int a = -180; a <= 180; a += 45) {
                b.putFloat((float) (-512 * Math.cos(Math.toRadians(a)))).putFloat(16).putFloat((float) (512 * Math.sin(Math.toRadians(a))));
            }
            return RenderSystem.getDevice().createBuffer(() -> "Lower sky", GpuBuffer.USAGE_VERTEX, b.flip());
        } finally {
            MemoryUtil.memFree(b);
        }
    }

    /**
     * Minecraft's sky is a disc that ends a little above the horizon; below it is only the color the picture was cleared to.
     * Packs paint their sky where the sky is drawn, so they get the rest too, as with OptiFine and Iris.
     */
    //#if 26.2
    public static void sky() {
        if (!ShaderRenderer.drawing() || lowerSky == null) {
            return;
        }
        //#if 26.1
        try {
            // Written before the pass begins: Minecraft allows nothing else while one is open
            var transform = RenderSystem.getDynamicUniforms().writeTransform(RenderSystem.getModelViewMatrix(), ShaderRenderer.fogColor(new Vector4f()), new org.joml.Vector3f(), new Matrix4f());
            try (RenderPass pass = pass("Lower sky")) {
                pass.setPipeline(RenderPipelines.SKY);
                pass.setUniform("DynamicTransforms", transform);
                pass.setVertexBuffer(0, lowerSky);
                pass.draw(0, 10);
            }
        } catch (Throwable e) {
            failed("the sky", e);
        }
        //#else
        try (RenderPass pass = pass("Lower sky")) {
            sky(pass);
        }
        //#end
    }
    //#end

    //#if 26.1
    //#else
    public static void sky(RenderPass pass) {
        if (!ShaderRenderer.drawing() || lowerSky == null) {
            return;
        }
        try {
            //#if 26.2
            pass.setPipeline(RenderPipelines.SKY);
            //#else
            pass.setPipeline(RenderSystem.getCompiledPipeline(RenderPipelines.SKY));
            //#end
            // Without a sky of its own a pack gets Minecraft's, where everything this far away has the color of the fog
            pass.setUniform("DynamicTransforms", RenderSystem.getDynamicUniforms().writeTransform(RenderSystem.getModelViewMatrixCopy(), ShaderRenderer.fogColor(new Vector4f())));
            pass.setVertexBuffer(0, lowerSky.slice());
            pass.draw(10, 1, 0, 0);
        } catch (Throwable e) {
            failed("the sky", e);
        }
    }
    //#end

    // ---------------------------------------------------------------- pieces of the world, on several threads

    private static final VarHandle LAST, COUNT;

    static {
        try {
            MethodHandles.Lookup l = MethodHandles.privateLookupIn(BufferBuilder.class, MethodHandles.lookup());
            LAST = l.findVarHandle(BufferBuilder.class, "vertexPointer", long.class);
            COUNT = l.findVarHandle(BufferBuilder.class, "vertices", int.class);
        } catch (ReflectiveOperationException e) {
            throw new ExceptionInInitializerError(e);
        }
    }

    /** Which vertices belong to the block that is being built */
    private static final class Marks {
        static final int VERTEX = 28, LIGHT = 24;
        final BufferBuilder[] builders = new BufferBuilder[8];
        final int[] from = new int[8];
        int used, id, block;

        void flush() {
            for (int k = 0; k < this.used; k++) {
                BufferBuilder b = this.builders[k];
                this.builders[k] = null;
                int count = (int) COUNT.get(b) - this.from[k];
                // Light needs one byte per value but gets two. The free ones carry the pack's number of the block.
                long p = (long) LAST.get(b) + LIGHT;
                for (int i = 0; i < count; i++, p -= VERTEX) {
                    MemoryUtil.memPutByte(p + 1, (byte) this.id);
                    MemoryUtil.memPutByte(p + 3, (byte) (this.id >> 8));
                }
            }
            this.used = 0;
        }
    }

    private static final ThreadLocal<Marks> MARKS = ThreadLocal.withInitial(Marks::new);

    private static int id(BlockState s) {
        ShaderRenderer r = ShaderRenderer.current();
        return r == null ? 0 : r.blocks.get(s) + 1;
    }

    /** A new piece: what an interrupted one left does not count */
    public static void section() {
        if (ShaderRenderer.isActive()) {
            Marks m = MARKS.get();
            java.util.Arrays.fill(m.builders, null);
            m.used = 0;
        }
    }

    public static BlockState block(BlockState s) {
        if (ShaderRenderer.isActive() && !s.isAir()) {
            Marks m = MARKS.get();
            m.flush();
            m.id = m.block = id(s);
        }
        return s;
    }

    public static FluidState fluid(FluidState s) {
        if (ShaderRenderer.isActive()) {
            Marks m = MARKS.get();
            m.flush();
            m.id = id(s.createLegacyBlock());
        }
        return s;
    }

    public static void fluidEnd() {
        if (ShaderRenderer.isActive()) {
            Marks m = MARKS.get();
            m.flush();
            m.id = m.block;
        }
    }

    /** Something is about to be added here. */
    public static BufferBuilder layer(BufferBuilder b) {
        if (ShaderRenderer.isActive()) {
            Marks m = MARKS.get();
            for (int k = 0; k < m.used; k++) {
                if (m.builders[k] == b) {
                    return b;
                }
            }
            if (m.used < m.builders.length) {
                m.builders[m.used] = b;
                m.from[m.used++] = (int) COUNT.get(b);
            }
        }
        return b;
    }

    /** Before the vertices leave the builder */
    public static BufferBuilder built(BufferBuilder b) {
        if (ShaderRenderer.isActive()) {
            MARKS.get().flush();
        }
        return b;
    }

    private static final CardinalLighting EVEN = new CardinalLighting(1, 1, 1, 1, 1, 1);

    /** Packs shade the sides of blocks by where the sun is. */
    public static CardinalLighting lighting(CardinalLighting l) {
        ShaderRenderer r = ShaderRenderer.current();
        return r != null && !r.oldLighting ? EVEN : l;
    }

    // ---------------------------------------------------------------- the menu

    public static void options(Screen screen) {
        try {
            Button open = Button.builder(Component.literal("Shader Packs..."), b -> Minecraft.getInstance().gui.setScreen(new ShadersScreen(screen))).width(310).build();
            //#if 26.1
            ((OptionsList) field(OptionsSubScreen.class, "list", screen)).addSmall(open, null);
            //#else
            ((OptionsList) field(OptionsSubScreen.class, "list", screen)).addBig(open);
            //#end
        } catch (Throwable e) {
            CM.LOGGER.error("No button for shader packs", e);
        }
    }
}
//#end
