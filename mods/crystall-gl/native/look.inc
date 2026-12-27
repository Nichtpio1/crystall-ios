// ---------------------------------------------------------------- Crystall's own look for Minecraft before 1.17 (part of gl.mm)
//
// Shader packs need OptiFine or Iris, and nothing like them exists for the oldest versions. This is Crystall's own,
// built into the library: when the world is drawn and before anything lies over it, the picture is lit once more
// (shade in corners, shadows of the sun as far as they are on the screen, a glow around bright things, haze).
// Water that moves and plants that sway are in the shaders of old.inc.
// Switched on with CRYSTALL_GL_LOOK. CRYSTALL_GL_ATLAS: the game has the fixed picture of all blocks (before 1.5).

static bool lookWorld, lookDone;                   // was the world drawn in this picture, and is it lit already
static Mat lookView, lookProjection;               // as they were when the world was drawn
static float lookDay = 1;                          // 1 at noon, 0 at night, from the color of the sky
static float lookSky[3] = {0.7f, 0.8f, 1.0f};
static const float SUN[3] = {0.46f, 0.78f, 0.42f};  // where it stands in the world, not the game's own sun

static NSString *const LOOK = @"#include <metal_stdlib>\n"
"using namespace metal;\n"
"struct V { float4 p [[position]]; float2 uv; };\n"
"struct U { float4x4 proj, inv; float4 sun, sky; };\n"
"static float3 at(float2 uv, float z, constant U &u) { float4 v = u.inv * float4(uv * 2.0 - 1.0, z * 2.0 - 1.0, 1.0); return v.xyz / v.w; }\n"
"fragment float4 look(V in [[stage_in]], constant U &u [[buffer(0)]], texture2d<float> c [[texture(0)]], depth2d<float> d [[texture(1)]]) {\n"
"    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);\n"
"    constexpr sampler exact(filter::nearest, address::clamp_to_edge);\n"
"    float2 uv = in.uv;\n"
"    float3 col = c.sample(smooth, uv, level(0)).rgb;\n"
"    float z = d.sample(exact, uv);\n"
"    float3 p = at(uv, z, u);\n"
"    float3 n = cross(dfdx(p), dfdy(p));\n"
"    n = n / max(length(n), 1e-12);\n"
"    if (dot(n, p) > 0.0) n = -n;\n"
"    float day = u.sun.w;\n"
"    if (z < 0.999999) {\n"
"        float dist = -p.z;\n"
"        float near = 1.0 - smoothstep(28.0, 56.0, dist);\n"
"        float turn = fract(52.9829189 * fract(dot(in.p.xy, float2(0.06711056, 0.00583715))));\n"
"        // shade in corners\n"
"        float2 spread = min(float2(u.proj[0][0], u.proj[1][1]) * 0.35 / max(dist, 0.5), float2(0.09));\n"
"        float hidden = 0.0;\n"
"        for (int i = 0; i < 8; i++) {\n"
"            float a = turn * 6.2832 + i * 2.39996, k = (i + 1.0) / 8.0;\n"
"            float2 o = uv + float2(cos(a), sin(a)) * spread * k;\n"
"            float3 v = at(o, d.sample(exact, o), u) - p;\n"
"            float l = max(length(v), 1e-4);\n"
"            hidden += max(0.0, dot(n, v / l) - 0.18) * saturate(1.6 - l);\n"
"        }\n"
"        float corner = saturate(1.0 - hidden * 0.24 * near);\n"
"        // the sun: a walk towards it over the picture\n"
"        float lit = saturate(dot(n, u.sun.xyz) * 3.0);\n"
"        if (lit > 0.0 && near > 0.0) {\n"
"            float3 q = p + n * (0.04 + dist * 0.003);\n"
"            float step = 0.14, t = step * turn;\n"
"            for (int i = 0; i < 16; i++) {\n"
"                t += step;\n"
"                step *= 1.16;\n"
"                float3 s = q + u.sun.xyz * t;\n"
"                float4 h = u.proj * float4(s, 1.0);\n"
"                if (h.w <= 0.0) break;\n"
"                float2 o = h.xy / h.w * 0.5 + 0.5;\n"
"                if (any(o < 0.0) || any(o > 1.0)) break;\n"
"                float before = at(o, d.sample(exact, o), u).z - s.z;\n"
"                if (before > 0.04 + dist * 0.004 && before < 1.4) { lit = 0.0; break; }\n"
"            }\n"
"        }\n"
"        float3 light = mix(float3(0.80, 0.84, 0.98), float3(1.15, 1.06, 0.90), lit);\n"
"        // bright things (torches, lava) keep their color\n"
"        float own = smoothstep(0.75, 1.0, max(col.r, max(col.g, col.b))) * (1.0 - day);\n"
"        col *= mix(float3(1.0), light, day * near * (1.0 - own));\n"
"        col *= mix(1.0, corner, 1.0 - own * 0.7);\n"
"        // haze towards the sun\n"
"        float towards = max(dot(normalize(p), u.sun.xyz), 0.0);\n"
"        col += u.sky.rgb * float3(1.0, 0.76, 0.46) * pow(towards, 5.0) * saturate(dist / 90.0) * 0.28 * day;\n"
"    }\n"
"    // the glow around what is bright\n"
"    float3 glow = 0.0;\n"
"    for (int l = 2; l <= 5; l++) glow += max(c.sample(smooth, uv, level(l)).rgb - 0.60, 0.0);\n"
"    col += glow * mix(0.55, 0.20, day);\n"
"    float grey = dot(col, float3(0.299, 0.587, 0.114));\n"
"    col = mix(float3(grey), col, 1.16);\n"
"    col = saturate((col - 0.5) * 1.05 + 0.5);\n"
"    col *= 1.0 - 0.18 * smoothstep(0.38, 0.80, distance(uv, float2(0.5)));\n"
"    return float4(col, 1.0);\n"
"}\n";

static void lookSunInView(float *o) {
    for (int i = 0; i < 3; i++) o[i] = lookView.m[i] * SUN[0] + lookView.m[4 + i] * SUN[1] + lookView.m[8 + i] * SUN[2];
    float l = sqrtf(o[0] * o[0] + o[1] * o[1] + o[2] * o[2]);
    for (int i = 0; i < 3; i++) o[i] /= l > 0 ? l : 1;
}

static void lookAt(id<MTLTexture> color, id<MTLTexture> depth, Tex *ct, Tex *dt) {
    static id<MTLRenderPipelineState> pipe;
    static id<MTLTexture> copy;
    static MTLPixelFormat made;
    static bool broken;
    if (broken) return;
    if (!pipe || made != color.pixelFormat) {
        NSError *e = nil;
        id<MTLLibrary> lib = [dev newLibraryWithSource:LOOK options:nil error:&e];
        MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
        d.vertexFunction = [own() newFunctionWithName:@"full"];
        d.fragmentFunction = [lib newFunctionWithName:@"look"];
        d.colorAttachments[0].pixelFormat = color.pixelFormat;
        if (lib) pipe = [dev newRenderPipelineStateWithDescriptor:d error:&e];
        if (!pipe) { LOG(@"Crystall's look: %@", e); broken = true; return; }
        made = color.pixelFormat;
    }
    if (!copy || copy.width != color.width || copy.height != color.height || copy.pixelFormat != color.pixelFormat) {
        drop(copy);
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:color.pixelFormat width:color.width height:color.height mipmapped:YES];
        d.mipmapLevelCount = std::min<NSUInteger>(d.mipmapLevelCount, 6);
        d.storageMode = MTLStorageModePrivate;
        d.usage = MTLTextureUsageShaderRead;
        copy = [dev newTextureWithDescriptor:d];
        if (!copy) return;
    }
    id<MTLBlitCommandEncoder> b = mainBlit();
    [b copyFromTexture:color sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0) sourceSize:MTLSizeMake(color.width, color.height, 1)
             toTexture:copy destinationSlice:0 destinationLevel:0 destinationOrigin:MTLOriginMake(0, 0, 0)];
    [b generateMipmapsForTexture:copy];
    endBlit();

    struct { float proj[16], inv[16], sun[4], sky[4]; } u;
    memcpy(u.proj, lookProjection.m, 64);
    Mat inv = inverse(lookProjection);
    memcpy(u.inv, inv.m, 64);
    lookSunInView(u.sun);
    u.sun[3] = lookDay;
    memcpy(u.sky, lookSky, 12), u.sky[3] = 1;

    MTLRenderPassDescriptor *d = [MTLRenderPassDescriptor renderPassDescriptor];
    d.colorAttachments[0].texture = color;
    d.colorAttachments[0].loadAction = MTLLoadActionLoad;
    d.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> e = [mainCommands() renderCommandEncoderWithDescriptor:d];
    float z[4] = {0, 0, 0, 0}, uv[4] = {0, 0, 1, 1};
    [e setRenderPipelineState:pipe];
    [e setVertexBytes:z length:16 atIndex:0];
    [e setVertexBytes:uv length:16 atIndex:1];
    [e setFragmentBytes:&u length:sizeof u atIndex:0];
    [e setFragmentTexture:copy atIndex:0];
    [e setFragmentTexture:depth atIndex:1];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [e endEncoding];
    ct->lastMain = dt->lastMain = cur;
}

// Now is the moment: what comes next does not belong to the world
static void lookNow() {
    if (!lookWorld || lookDone) return;
    lookDone = true;
    static Pass p;
    targetsNow(p);
    Attachment color = p.color[0], depth = p.depth;
    // Only a picture as large as the window holds the world
    if (!color.t || !depth.t || color.level || depth.level || color.t->w * 2 < backColor->w) return;
    flushPend();
    endRender();
    endBlit();
    id<MTLTexture> c = metal(color.t), z = metal(depth.t);
    if (c && z && c.width == z.width && c.height == z.height) lookAt(c, z, color.t, depth.t);
}

// Before every draw: is this the world, or already what lies over it
static void lookBeforeDraw() {
    const Mat &projection = topOf(1);
    bool perspective = projection.m[11] < -0.5f;
    if (perspective && S.depthTest) {
        if (!lookDone) lookWorld = true, lookProjection = projection, lookView = topOf(0);
    } else if (!perspective && lookWorld && !lookDone) lookNow();
}

// A clear of only the depth after the world: the hand or the buttons come next, and the view is still the player's
static void lookBeforeClear() {
    if (!lookWorld || lookDone) return;
    lookView = topOf(0);
    lookNow();
}

// Once for every picture, before it is shown
static void lookPictureDone() {
    lookNow();
    lookWorld = lookDone = false;
    const float *a = O.fogColor, *b = S.clearColor;
    float fog = a[0] * 0.3f + a[1] * 0.6f + a[2] * 0.1f, clear = b[0] * 0.3f + b[1] * 0.6f + b[2] * 0.1f;
    const float *sky = fog > clear ? a : b;
    memcpy(lookSky, sky, 12);
    lookDay = std::max(0.f, std::min(1.f, (std::max(fog, clear) - 0.10f) / 0.45f));
    lookNumbers[0] = (float)fmod(CFAbsoluteTimeGetCurrent(), 628.3185307);
    lookNumbers[1] = lookDay;
    O.serial++;
}
