// Minecraft's own sky and clouds: deferred1 draws them
#ifdef VSH
void main() { gl_Position = vec4(-10.0, -10.0, -10.0, 1.0); }
#endif
#ifdef FSH
/* RENDERTARGETS: 0 */
void main() { discard; }
#endif
