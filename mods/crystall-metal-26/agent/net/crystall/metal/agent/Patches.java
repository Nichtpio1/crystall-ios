package net.crystall.metal.agent;

import java.lang.classfile.ClassFile;
import java.lang.classfile.ClassHierarchyResolver;
import java.lang.classfile.CodeBuilder;
import java.lang.classfile.CodeElement;
import java.lang.classfile.CodeTransform;
import java.lang.classfile.MethodModel;
import java.lang.classfile.MethodTransform;
import java.lang.classfile.Opcode;
import java.lang.classfile.TypeKind;
import java.lang.classfile.instruction.InvokeInstruction;
import java.lang.classfile.instruction.ReturnInstruction;
import java.lang.constant.ClassDesc;
import java.lang.constant.MethodTypeDesc;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.stream.Collectors;
import java.util.stream.Stream;

/**
 * Shader packs need to know when Minecraft draws what. These are the places, and what is called there (Hooks, next to the
 * Metal backend). Only calls are added, Minecraft's own instructions stay as they are, also those a mod has changed.
 */
final class Patches {
    private static final ClassDesc HOOKS = ClassDesc.of("net.crystall.metal.Hooks");

    enum Place {
        /** First thing in the method; gets the arguments its own type names, or "this" */
        START,
        /** The same, and the method ends there when the answer is yes */
        UNLESS,
        /** The method's result goes through it */
        RESULT,
        /** Around a call; what lies on top of the stack goes through it, or it takes nothing */
        BEFORE, AFTER
    }

    /** @param start how the method's descriptor starts @param call for BEFORE and AFTER: the end of the class name and the method */
    record Patch(String owner, String method, String start, Place place, String call, String hook, String type) {
        String name() {
            return this.owner.substring(this.owner.lastIndexOf('/') + 1) + "." + this.method + (this.call.isEmpty() ? "" : " (" + this.call + ")");
        }
    }

    private static final String C = "net/minecraft/client/", R = C + "renderer/", STATE = "Lnet/minecraft/world/level/block/state/BlockState;",
        FLUID = "Lnet/minecraft/world/level/material/FluidState;", BUILDER = "Lcom/mojang/blaze3d/vertex/BufferBuilder;", PASS = "Lcom/mojang/renderpearl/api/commands/RenderPass;",
        CHAIN = "L" + R + "PostChain;", LIGHTING = "Lnet/minecraft/world/level/CardinalLighting;", FRAME = "L" + R + "feature/FeatureRenderDispatcher$PreparedFrame;";

    private static final List<Patch> BOTH = List.of(
        new Patch(R + "GameRenderer", "update", "", Place.START, "", "frame", "()V"),
        new Patch(R + "GameRenderer", "renderItemInHand", "", Place.UNLESS, "", "handDrawn", "()Z"),
        new Patch(R + "ProjectionMatrixBuffer", "getBuffer", "(Lorg/joml/Matrix4f", Place.START, "", "projection", "(Lorg/joml/Matrix4fc;)V"),
        new Patch(R + "chunk/SectionCompiler", "compile", "", Place.START, "", "section", "()V"),
        new Patch(R + "chunk/SectionCompiler", "compile", "", Place.AFTER, "RenderSectionRegion.getBlockState", "block", "(" + STATE + ")" + STATE),
        new Patch(R + "chunk/SectionCompiler", "compile", "", Place.BEFORE, "FluidRenderer.tesselate", "fluid", "(" + FLUID + ")" + FLUID),
        new Patch(R + "chunk/SectionCompiler", "compile", "", Place.AFTER, "FluidRenderer.tesselate", "fluidEnd", "()V"),
        new Patch(R + "chunk/SectionCompiler", "compile", "", Place.BEFORE, "BufferBuilder.build", "built", "(" + BUILDER + ")" + BUILDER),
        new Patch(R + "chunk/SectionCompiler", "getOrBeginLayer", "", Place.RESULT, "", "layer", "(" + BUILDER + ")" + BUILDER),
        new Patch(R + "chunk/RenderSectionRegion", "cardinalLighting", "", Place.RESULT, "", "lighting", "(" + LIGHTING + ")" + LIGHTING),
        new Patch(C + "gui/screens/options/VideoSettingsScreen", "addOptions", "", Place.START, "", "options", "(Lnet/minecraft/client/gui/screens/Screen;)V")
    );
    /** The drawing of the world, whose method got another name */
    private static List<Patch> world(String method, Patch... more) {
        List<Patch> all = new ArrayList<>(List.of(more));
        all.add(new Patch(R + "LevelRenderer", method, "", Place.START, "", "level", "()V"));
        all.add(new Patch(R + "LevelRenderer", method, "", Place.BEFORE, "FrameGraphBuilder.execute", "begin", "()V"));
        all.add(new Patch(R + "LevelRenderer", method, "", Place.AFTER, "FrameGraphBuilder.execute", "end", "()V"));
        return List.copyOf(all);
    }

    private static final Patch PREPARED = new Patch(R + "feature/FeatureRenderDispatcher", "prepareFrame", "", Place.RESULT, "", "prepared", "(" + FRAME + ")" + FRAME);

    // 26.1 draws things at once, 26.2 prepares them first. 26.2 opens a pass of its own for everything it draws, 26.3 one for the whole world
    private static final Map<String, List<Patch>> OWN = Map.of(
        "26.1", world("renderLevel",
            new Patch(R + "LevelRenderer", "getTransparencyChain", "", Place.RESULT, "", "transparency", "(" + CHAIN + ")" + CHAIN),
            new Patch(R + "LevelRenderer", "lambda$addMainPass$", "", Place.BEFORE, "FeatureRenderDispatcher.renderTranslucentFeatures", "translucent", "()V"),
            new Patch(R + "SkyRenderer", "renderSkyDisc", "", Place.START, "", "sky", "()V")
        ),
        "26.2", world("render", PREPARED,
            new Patch(R + "LevelRenderer", "getTransparencyChain", "", Place.RESULT, "", "transparency", "(" + CHAIN + ")" + CHAIN),
            new Patch(R + "LevelRenderer", "lambda$addMainPass$", "", Place.BEFORE, "FeatureRenderDispatcher$PreparedFrame.executeTranslucent", "translucent", "()V"),
            new Patch(R + "SkyRenderer", "renderSkyDisc", "", Place.START, "", "sky", "()V")
        ),
        "26.3", world("render", PREPARED,
            new Patch(R + "GameRenderer", "useImprovedTransparency", "", Place.RESULT, "", "transparency", "(Z)Z"),
            new Patch(R + "LevelRenderer", "executeClassicTransparency", "", Place.START, "", "translucent", "(" + PASS + ")V"),
            new Patch(R + "SkyRenderer", "renderSkyDisc", "", Place.START, "", "sky", "(" + PASS + ")V")
        )
    );
    private static final Set<String> OWNERS = Stream.concat(BOTH.stream(), OWN.values().stream().flatMap(List::stream)).map(Patch::owner).collect(Collectors.toUnmodifiableSet());

    private Patches() {
    }

    static Set<String> owners(String version) {
        return supports(version) ? Stream.concat(BOTH.stream(), OWN.get(version).stream()).map(Patch::owner).collect(Collectors.toCollection(TreeSet::new)) : Set.of();
    }

    static List<Patch> of(String owner, String version) {
        return Stream.concat(BOTH.stream(), OWN.get(version).stream()).filter(p -> p.owner.equals(owner)).toList();
    }

    static boolean supports(String version) {
        return OWN.containsKey(version);
    }

    static boolean wants(String name) {
        return OWNERS.contains(name);
    }

    /** Remembers the first place that was not found: Shaders.beforeWorld asks for it. */
    static synchronized void missing(String what) {
        System.err.println("[Crystall Metal] No shader packs, not found in this Minecraft: " + what);
        if (System.getProperty("crystall.metal.packs") == null) {
            System.setProperty("crystall.metal.packs", what);
        }
    }

    /**
     * At every start Minecraft makes a whole Vulkan device only to know whether it could. That takes time, and MoltenVK ends
     * the game on a GPU without argument buffers. The answer is only for a message: null, nothing is wrong.
     */
    static byte[] noVulkan(byte[] code) {
        ClassFile file = ClassFile.of();
        return file.transformClass(file.parse(code), (builder, element) -> {
            if (element instanceof MethodModel m && m.methodName().equalsString("checkBackendAvailable") && (m.flags().flagsMask() & ClassFile.ACC_STATIC) != 0
                && m.methodType().stringValue().endsWith(";")) {
                builder.withMethodBody(m.methodName(), m.methodType(), m.flags().flagsMask(), c -> c.aconst_null().areturn());
            } else {
                builder.with(element);
            }
        });
    }

    static byte[] apply(String name, byte[] code, ClassLoader loader, String version) {
        ClassFile file = ClassFile.of(ClassFile.ClassHierarchyResolverOption.of(
            ClassHierarchyResolver.ofResourceParsing(loader).orElse(ClassHierarchyResolver.defaultResolver())
        ));
        List<Patch> here = of(name, version);
        Set<Patch> done = new java.util.HashSet<>();
        byte[] result = file.transformClass(file.parse(code), (builder, element) -> {
            if (element instanceof MethodModel m && m.code().isPresent()) {
                List<Patch> p = here.stream().filter(x -> named(m, x) && m.methodType().stringValue().startsWith(x.start)).toList();
                if (!p.isEmpty()) {
                    builder.transformMethod(m, MethodTransform.transformingCode(new Insert(m, p, done)));
                    return;
                }
            }
            builder.with(element);
        });
        Set<String> left = new TreeSet<>();
        here.stream().filter(p -> !done.contains(p)).forEach(p -> left.add(p.name()));
        if (!left.isEmpty()) {
            missing(String.join(", ", left));
        }
        return result;
    }

    /** The names of lambdas end with a number that may change */
    private static boolean named(MethodModel m, Patch p) {
        return p.method.endsWith("$") ? m.methodName().stringValue().startsWith(p.method) : m.methodName().equalsString(p.method);
    }

    private record Insert(MethodModel method, List<Patch> patches, Set<Patch> done) implements CodeTransform {
        private static void call(CodeBuilder b, Patch p) {
            b.invokestatic(HOOKS, p.hook, MethodTypeDesc.ofDescriptor(p.type));
        }

        /** The arguments the hook asks for, by their types */
        private boolean load(CodeBuilder b, Patch p) {
            MethodTypeDesc have = this.method.methodTypeSymbol();
            List<Integer> slots = new ArrayList<>();
            for (ClassDesc want : MethodTypeDesc.ofDescriptor(p.type).parameterList()) {
                int found = want.displayName().equals("Screen") ? 0 : -1;
                for (int k = 0; k < have.parameterCount() && found < 0; k++) {
                    String type = have.parameterType(k).descriptorString();
                    if (type.equals(want.descriptorString()) || (type.replace(";", "c;")).equals(want.descriptorString())) {
                        found = b.parameterSlot(k);
                    }
                }
                if (found < 0) {
                    return false;
                }
                slots.add(found);
            }
            slots.forEach(b::aload);
            return true;
        }

        @Override
        public void atStart(CodeBuilder b) {
            for (Patch p : this.patches) {
                if ((p.place == Place.START || p.place == Place.UNLESS) && this.load(b, p)) {
                    call(b, p);
                    if (p.place == Place.UNLESS) {
                        b.ifThen(Opcode.IFNE, CodeBuilder::return_);
                    }
                    this.done.add(p);
                }
            }
        }

        private void around(CodeBuilder b, InvokeInstruction i, Place place) {
            String target = i.owner().asInternalName() + "." + i.name().stringValue();
            for (Patch p : this.patches) {
                if (p.place != place || !target.endsWith("/" + p.call)) {
                    continue;
                }
                MethodTypeDesc hook = MethodTypeDesc.ofDescriptor(p.type), called = i.typeSymbol();
                if (hook.parameterCount() > 0) {
                    // It takes the last argument, or the object when there are none; or the result
                    ClassDesc top = place == Place.AFTER ? called.returnType() : called.parameterCount() > 0 ? called.parameterType(called.parameterCount() - 1) : i.owner().asSymbol();
                    if (!top.equals(hook.parameterType(0))) {
                        continue;
                    }
                }
                call(b, p);
                this.done.add(p);
            }
        }

        @Override
        public void accept(CodeBuilder b, CodeElement e) {
            if (e instanceof InvokeInstruction i) {
                this.around(b, i, Place.BEFORE);
                b.with(e);
                this.around(b, i, Place.AFTER);
                return;
            }
            if (e instanceof ReturnInstruction r && r.typeKind() != TypeKind.VOID) {
                for (Patch p : this.patches) {
                    if (p.place == Place.RESULT) {
                        call(b, p);
                        this.done.add(p);
                    }
                }
            }
            b.with(e);
        }
    }
}
