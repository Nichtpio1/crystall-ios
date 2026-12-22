package net.crystall.metal;

import java.util.OptionalLong;
import mc.GpuQueryPool;

/** Minecraft measures the time between two marks: the whole last frame is what it gets. */
final class MetalQueryPool implements GpuQueryPool {
    private final OptionalLong[] values;
    private static long clock;

    MetalQueryPool(int size) {
        this.values = new OptionalLong[size];
        java.util.Arrays.fill(this.values, OptionalLong.empty());
    }

    void mark(int index) {
        if ((index & 1) == 1) {
            clock += CM.gpuTime();
        }
        this.values[index] = OptionalLong.of(clock);
    }

    @Override
    public int size() {
        return this.values.length;
    }

    @Override
    public OptionalLong getValue(int index) {
        return this.values[index];
    }

    @Override
    public OptionalLong[] getValues(int index, int count) {
        return java.util.Arrays.copyOfRange(this.values, index, index + count);
    }

    @Override
    public void close() {
    }
}
