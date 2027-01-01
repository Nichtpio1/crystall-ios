/*
 * Copyright LWJGL. All rights reserved.
 * License terms: https://www.lwjgl.org/license
 * MACHINE GENERATED FILE, DO NOT EDIT
 */
package org.lwjgl.vulkan;

import java.nio.*;

import org.lwjgl.*;
import org.lwjgl.system.*;

import static org.lwjgl.system.MemoryUtil.*;
import static org.lwjgl.system.MemoryStack.*;

// From LWJGL (https://www.lwjgl.org/license), for mods that were built with a newer one than Crystall brings: Iris for
// Minecraft 26.3 and later names this class at the start
public class VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR extends Struct<VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR> implements NativeResource {

    public static final int SIZEOF;

    public static final int ALIGNOF;

    public static final int
        STYPE,
        PNEXT,
        COMPUTEDERIVATIVEGROUPQUADS,
        COMPUTEDERIVATIVEGROUPLINEAR;

    static {
        Layout layout = __struct(
            __member(4),
            __member(POINTER_SIZE),
            __member(4),
            __member(4)
        );

        SIZEOF = layout.getSize();
        ALIGNOF = layout.getAlignment();

        STYPE = layout.offsetof(0);
        PNEXT = layout.offsetof(1);
        COMPUTEDERIVATIVEGROUPQUADS = layout.offsetof(2);
        COMPUTEDERIVATIVEGROUPLINEAR = layout.offsetof(3);
    }

    protected VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(long address, ByteBuffer container) {
        super(address, container);
    }

    @Override
    protected VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR create(long address, ByteBuffer container) {
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(address, container);
    }

    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(ByteBuffer container) {
        super(memAddress(container), __checkContainer(container, SIZEOF));
    }

    @Override
    public int sizeof() { return SIZEOF; }

    @NativeType("VkStructureType")
    public int sType() { return nsType(address()); }
    @NativeType("void *")
    public long pNext() { return npNext(address()); }
    @NativeType("VkBool32")
    public boolean computeDerivativeGroupQuads() { return ncomputeDerivativeGroupQuads(address()) != 0; }
    @NativeType("VkBool32")
    public boolean computeDerivativeGroupLinear() { return ncomputeDerivativeGroupLinear(address()) != 0; }

    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR sType(@NativeType("VkStructureType") int value) { nsType(address(), value); return this; }
    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR sType$Default() { return sType(1000201000); }
    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR pNext(@NativeType("void *") long value) { npNext(address(), value); return this; }
    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR computeDerivativeGroupQuads(@NativeType("VkBool32") boolean value) { ncomputeDerivativeGroupQuads(address(), value ? 1 : 0); return this; }
    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR computeDerivativeGroupLinear(@NativeType("VkBool32") boolean value) { ncomputeDerivativeGroupLinear(address(), value ? 1 : 0); return this; }

    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR set(
        int sType,
        long pNext,
        boolean computeDerivativeGroupQuads,
        boolean computeDerivativeGroupLinear
    ) {
        sType(sType);
        pNext(pNext);
        computeDerivativeGroupQuads(computeDerivativeGroupQuads);
        computeDerivativeGroupLinear(computeDerivativeGroupLinear);

        return this;
    }

    public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR set(VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR src) {
        memCopy(src.address(), address(), SIZEOF);
        return this;
    }

    // -----------------------------------

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR malloc() {
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(nmemAllocChecked(SIZEOF), null);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR calloc() {
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(nmemCallocChecked(1, SIZEOF), null);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR create() {
        ByteBuffer container = BufferUtils.createByteBuffer(SIZEOF);
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(memAddress(container), container);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR create(long address) {
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(address, null);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR createSafe(long address) {
        return address == NULL ? null : new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(address, null);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer malloc(int capacity) {
        return new Buffer(nmemAllocChecked(__checkMalloc(capacity, SIZEOF)), capacity);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer calloc(int capacity) {
        return new Buffer(nmemCallocChecked(capacity, SIZEOF), capacity);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer create(int capacity) {
        ByteBuffer container = __create(capacity, SIZEOF);
        return new Buffer(memAddress(container), container, -1, 0, capacity, capacity);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer create(long address, int capacity) {
        return new Buffer(address, capacity);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer createSafe(long address, int capacity) {
        return address == NULL ? null : new Buffer(address, capacity);
    }

    // -----------------------------------

    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR mallocStack() { return malloc(stackGet()); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR callocStack() { return calloc(stackGet()); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR mallocStack(MemoryStack stack) { return malloc(stack); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR callocStack(MemoryStack stack) { return calloc(stack); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer mallocStack(int capacity) { return malloc(capacity, stackGet()); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer callocStack(int capacity) { return calloc(capacity, stackGet()); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer mallocStack(int capacity, MemoryStack stack) { return malloc(capacity, stack); }
    @Deprecated public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer callocStack(int capacity, MemoryStack stack) { return calloc(capacity, stack); }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR malloc(MemoryStack stack) {
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(stack.nmalloc(ALIGNOF, SIZEOF), null);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR calloc(MemoryStack stack) {
        return new VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR(stack.ncalloc(ALIGNOF, 1, SIZEOF), null);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer malloc(int capacity, MemoryStack stack) {
        return new Buffer(stack.nmalloc(ALIGNOF, capacity * SIZEOF), capacity);
    }

    public static VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer calloc(int capacity, MemoryStack stack) {
        return new Buffer(stack.ncalloc(ALIGNOF, capacity, SIZEOF), capacity);
    }

    // -----------------------------------

    public static int nsType(long struct) { return memGetInt(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.STYPE); }
    public static long npNext(long struct) { return memGetAddress(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.PNEXT); }
    public static int ncomputeDerivativeGroupQuads(long struct) { return memGetInt(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.COMPUTEDERIVATIVEGROUPQUADS); }
    public static int ncomputeDerivativeGroupLinear(long struct) { return memGetInt(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.COMPUTEDERIVATIVEGROUPLINEAR); }

    public static void nsType(long struct, int value) { memPutInt(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.STYPE, value); }
    public static void npNext(long struct, long value) { memPutAddress(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.PNEXT, value); }
    public static void ncomputeDerivativeGroupQuads(long struct, int value) { memPutInt(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.COMPUTEDERIVATIVEGROUPQUADS, value); }
    public static void ncomputeDerivativeGroupLinear(long struct, int value) { memPutInt(struct + VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.COMPUTEDERIVATIVEGROUPLINEAR, value); }

    // -----------------------------------

    public static class Buffer extends StructBuffer<VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR, Buffer> implements NativeResource {

        private static final VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR ELEMENT_FACTORY = VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.create(-1L);

        public Buffer(ByteBuffer container) {
            super(container, container.remaining() / SIZEOF);
        }

        public Buffer(long address, int cap) {
            super(address, null, -1, 0, cap, cap);
        }

        Buffer(long address, ByteBuffer container, int mark, int pos, int lim, int cap) {
            super(address, container, mark, pos, lim, cap);
        }

        @Override
        protected Buffer self() {
            return this;
        }

        @Override
        protected VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR getElementFactory() {
            return ELEMENT_FACTORY;
        }

        @NativeType("VkStructureType")
        public int sType() { return VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.nsType(address()); }
        @NativeType("void *")
        public long pNext() { return VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.npNext(address()); }
        @NativeType("VkBool32")
        public boolean computeDerivativeGroupQuads() { return VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.ncomputeDerivativeGroupQuads(address()) != 0; }
        @NativeType("VkBool32")
        public boolean computeDerivativeGroupLinear() { return VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.ncomputeDerivativeGroupLinear(address()) != 0; }

        public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer sType(@NativeType("VkStructureType") int value) { VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.nsType(address(), value); return this; }
        public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer sType$Default() { return sType(1000201000); }
        public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer pNext(@NativeType("void *") long value) { VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.npNext(address(), value); return this; }
        public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer computeDerivativeGroupQuads(@NativeType("VkBool32") boolean value) { VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.ncomputeDerivativeGroupQuads(address(), value ? 1 : 0); return this; }
        public VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.Buffer computeDerivativeGroupLinear(@NativeType("VkBool32") boolean value) { VkPhysicalDeviceComputeShaderDerivativesFeaturesKHR.ncomputeDerivativeGroupLinear(address(), value ? 1 : 0); return this; }

    }

}