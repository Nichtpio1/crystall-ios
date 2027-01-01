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
public class VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT extends Struct<VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT> implements NativeResource {

    public static final int SIZEOF;

    public static final int ALIGNOF;

    public static final int
        STYPE,
        PNEXT,
        SHADERSUBGROUPPARTITIONED;

    static {
        Layout layout = __struct(
            __member(4),
            __member(POINTER_SIZE),
            __member(4)
        );

        SIZEOF = layout.getSize();
        ALIGNOF = layout.getAlignment();

        STYPE = layout.offsetof(0);
        PNEXT = layout.offsetof(1);
        SHADERSUBGROUPPARTITIONED = layout.offsetof(2);
    }

    protected VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(long address, ByteBuffer container) {
        super(address, container);
    }

    @Override
    protected VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT create(long address, ByteBuffer container) {
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(address, container);
    }

    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(ByteBuffer container) {
        super(memAddress(container), __checkContainer(container, SIZEOF));
    }

    @Override
    public int sizeof() { return SIZEOF; }

    @NativeType("VkStructureType")
    public int sType() { return nsType(address()); }
    @NativeType("void *")
    public long pNext() { return npNext(address()); }
    @NativeType("VkBool32")
    public boolean shaderSubgroupPartitioned() { return nshaderSubgroupPartitioned(address()) != 0; }
    @NativeType("VkBool32")

    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT sType(@NativeType("VkStructureType") int value) { nsType(address(), value); return this; }
    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT sType$Default() { return sType(1000662000); }
    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT pNext(@NativeType("void *") long value) { npNext(address(), value); return this; }
    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT shaderSubgroupPartitioned(@NativeType("VkBool32") boolean value) { nshaderSubgroupPartitioned(address(), value ? 1 : 0); return this; }

    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT set(
        int sType,
        long pNext,
        boolean shaderSubgroupPartitioned
    ) {
        sType(sType);
        pNext(pNext);
        shaderSubgroupPartitioned(shaderSubgroupPartitioned);

        return this;
    }

    public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT set(VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT src) {
        memCopy(src.address(), address(), SIZEOF);
        return this;
    }

    // -----------------------------------

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT malloc() {
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(nmemAllocChecked(SIZEOF), null);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT calloc() {
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(nmemCallocChecked(1, SIZEOF), null);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT create() {
        ByteBuffer container = BufferUtils.createByteBuffer(SIZEOF);
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(memAddress(container), container);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT create(long address) {
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(address, null);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT createSafe(long address) {
        return address == NULL ? null : new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(address, null);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer malloc(int capacity) {
        return new Buffer(nmemAllocChecked(__checkMalloc(capacity, SIZEOF)), capacity);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer calloc(int capacity) {
        return new Buffer(nmemCallocChecked(capacity, SIZEOF), capacity);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer create(int capacity) {
        ByteBuffer container = __create(capacity, SIZEOF);
        return new Buffer(memAddress(container), container, -1, 0, capacity, capacity);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer create(long address, int capacity) {
        return new Buffer(address, capacity);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer createSafe(long address, int capacity) {
        return address == NULL ? null : new Buffer(address, capacity);
    }

    // -----------------------------------

    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT mallocStack() { return malloc(stackGet()); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT callocStack() { return calloc(stackGet()); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT mallocStack(MemoryStack stack) { return malloc(stack); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT callocStack(MemoryStack stack) { return calloc(stack); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer mallocStack(int capacity) { return malloc(capacity, stackGet()); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer callocStack(int capacity) { return calloc(capacity, stackGet()); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer mallocStack(int capacity, MemoryStack stack) { return malloc(capacity, stack); }
    @Deprecated public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer callocStack(int capacity, MemoryStack stack) { return calloc(capacity, stack); }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT malloc(MemoryStack stack) {
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(stack.nmalloc(ALIGNOF, SIZEOF), null);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT calloc(MemoryStack stack) {
        return new VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT(stack.ncalloc(ALIGNOF, 1, SIZEOF), null);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer malloc(int capacity, MemoryStack stack) {
        return new Buffer(stack.nmalloc(ALIGNOF, capacity * SIZEOF), capacity);
    }

    public static VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer calloc(int capacity, MemoryStack stack) {
        return new Buffer(stack.ncalloc(ALIGNOF, capacity, SIZEOF), capacity);
    }

    // -----------------------------------

    public static int nsType(long struct) { return memGetInt(struct + VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.STYPE); }
    public static long npNext(long struct) { return memGetAddress(struct + VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.PNEXT); }
    public static int nshaderSubgroupPartitioned(long struct) { return memGetInt(struct + VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.SHADERSUBGROUPPARTITIONED); }

    public static void nsType(long struct, int value) { memPutInt(struct + VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.STYPE, value); }
    public static void npNext(long struct, long value) { memPutAddress(struct + VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.PNEXT, value); }
    public static void nshaderSubgroupPartitioned(long struct, int value) { memPutInt(struct + VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.SHADERSUBGROUPPARTITIONED, value); }

    // -----------------------------------

    public static class Buffer extends StructBuffer<VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT, Buffer> implements NativeResource {

        private static final VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT ELEMENT_FACTORY = VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.create(-1L);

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
        protected VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT getElementFactory() {
            return ELEMENT_FACTORY;
        }

        @NativeType("VkStructureType")
        public int sType() { return VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.nsType(address()); }
        @NativeType("void *")
        public long pNext() { return VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.npNext(address()); }
        @NativeType("VkBool32")
        public boolean shaderSubgroupPartitioned() { return VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.nshaderSubgroupPartitioned(address()) != 0; }
        @NativeType("VkBool32")

        public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer sType(@NativeType("VkStructureType") int value) { VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.nsType(address(), value); return this; }
        public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer sType$Default() { return sType(1000662000); }
        public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer pNext(@NativeType("void *") long value) { VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.npNext(address(), value); return this; }
        public VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.Buffer shaderSubgroupPartitioned(@NativeType("VkBool32") boolean value) { VkPhysicalDeviceShaderSubgroupPartitionedFeaturesEXT.nshaderSubgroupPartitioned(address(), value ? 1 : 0); return this; }

    }

}