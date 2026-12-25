package org.lwjgl.sdl;

// Crystall: stands in for what Cleanroom 0.7 asks of SDL3 and iOS has not got. Nothing happens here.
public class SDL_TextEditingCandidatesEvent {
    public org.lwjgl.PointerBuffer candidates() { return null; }
    public boolean horizontal() { return false; }
    public int num_candidates() { return 0; }
    public int selected_candidate() { return 0; }
    public int windowID() { return 0; }
}
