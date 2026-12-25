package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_DialogFileFilter {
    public static SDL_DialogFileFilter.Buffer calloc(int a0) { return new Buffer(); }
    public SDL_DialogFileFilter name(java.nio.ByteBuffer a0) { return new SDL_DialogFileFilter(); }
    public SDL_DialogFileFilter pattern(java.nio.ByteBuffer a0) { return new SDL_DialogFileFilter(); }

    public static class Buffer {
        public void free() {  }
        public org.lwjgl.system.Struct get(int a0) { return null; }
    }
}
