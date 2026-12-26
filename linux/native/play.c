// The part of the play window that is not C#: the window, the picture, the sound and controllers with SDL, H.264 and MP4 with FFmpeg.
// Everything is called from one thread, except cr_decode (the picture's thread), cr_sound (the network's) and cr_mux_* (the recorder's).
#include <SDL3/SDL.h>
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libavutil/opt.h>
#include <stdbool.h>
#include <string.h>

#define API __attribute__((visibility("default")))

enum { NOTHING, CLOSE, KEY_DOWN, KEY_UP, TEXT, MOVE, BUTTON_DOWN, BUTTON_UP, WHEEL, FOCUS, BLUR, SIZE, PICTURE };
typedef struct {
    int type, a, b, repeat;
    float x, y;    // in the game's picture, 0 to 1
    float px, py;  // in the window, in pixels
    float dx, dy;
    char text[64];
} Event;

static SDL_Window *window;
static SDL_Renderer *renderer;
static SDL_Texture *picture, *overlay;
static SDL_Mutex *lock;
static SDL_AudioStream *sound;
static SDL_Gamepad *pads[4];
static Uint32 frameEvent;
static SDL_AtomicInt frameWaits;
static AVFrame *newest, *shown;  // newest: from the picture's thread
static bool hasNewest, hasShown, skipping;
static int overlayW, overlayH;

static AVCodecContext *decoder;
static AVPacket *packet;
static AVFrame *decoded;

API const char *cr_error(void) { return SDL_GetError(); }

API int cr_open(const char *title, int full) {
    SDL_SetHint(SDL_HINT_APP_ID, "io.github.nichtpio1.crystall");
    SDL_SetHint(SDL_HINT_AUDIO_DEVICE_SAMPLE_FRAMES, "480");
    SDL_SetHint(SDL_HINT_VIDEO_X11_NET_WM_BYPASS_COMPOSITOR, "0");
    if (!SDL_Init(SDL_INIT_VIDEO)) return 0;
    // Without sound or controllers the game can still be seen
    SDL_InitSubSystem(SDL_INIT_AUDIO);
    SDL_InitSubSystem(SDL_INIT_GAMEPAD);
    window = SDL_CreateWindow(title, 1280, 800, SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY | (full ? SDL_WINDOW_FULLSCREEN : 0));
    if (!window || !(renderer = SDL_CreateRenderer(window, NULL))) return 0;
    SDL_SetWindowMinimumSize(window, 320, 200);
    lock = SDL_CreateMutex();
    frameEvent = SDL_RegisterEvents(1);
    newest = av_frame_alloc();
    shown = av_frame_alloc();
    SDL_StartTextInput(window);
    return 1;
}

API void cr_close(void) {
    if (sound) SDL_DestroyAudioStream(sound);
    sound = NULL;
    SDL_Quit();
}

API void cr_title(const char *title) { SDL_SetWindowTitle(window, title); }

// 0: a window, 1: the whole screen, 2: small and above the others
API void cr_shape(int shape) {
    static int w = 1280, h = 800, was;
    if (was == 0) SDL_GetWindowSize(window, &w, &h);
    SDL_SetWindowFullscreen(window, shape == 1);
    SDL_SetWindowAlwaysOnTop(window, shape == 2);
    if (shape == 2) {
        SDL_SyncWindow(window);
        SDL_Rect area = {0, 0, 1280, 800};
        SDL_GetDisplayUsableBounds(SDL_GetDisplayForWindow(window), &area);
        int tall = hasShown ? 460 * shown->height / shown->width : 288;
        SDL_SetWindowSize(window, 460, tall);
        SDL_SetWindowPosition(window, area.x + area.w - 478, area.y + area.h - tall - 18);
    } else if (was == 2) SDL_SetWindowSize(window, w, h);
    was = shape;
}

API void cr_size(int *w, int *h, float *scale) {
    SDL_GetRenderOutputSize(renderer, w, h);
    *scale = SDL_GetWindowDisplayScale(window);
    if (*scale <= 0) *scale = 1;
}

API void cr_catch(int on) { SDL_SetWindowRelativeMouseMode(window, on != 0); }
API void cr_awake(int on) { if (on) SDL_DisableScreenSaver(); else SDL_EnableScreenSaver(); }

// Where the picture is in the window, in pixels
static SDL_FRect place(void) {
    int w = 1, h = 1;
    SDL_GetRenderOutputSize(renderer, &w, &h);
    if (!hasShown) return (SDL_FRect){0, 0, (float)w, (float)h};
    float s = SDL_min((float)w / shown->width, (float)h / shown->height);
    SDL_FRect r = {0, 0, shown->width * s, shown->height * s};
    r.x = SDL_floorf((w - r.w) / 2);
    r.y = SDL_floorf((h - r.h) / 2);
    return r;
}

API void cr_warp(float x, float y) {
    SDL_FRect r = place();
    float density = SDL_GetWindowPixelDensity(window);
    if (density <= 0) density = 1;
    SDL_WarpMouseInWindow(window, (r.x + x * r.w) / density, (r.y + y * r.h) / density);
}

static void at(Event *to, float x, float y) {
    float density = SDL_GetWindowPixelDensity(window);
    if (density <= 0) density = 1;
    SDL_FRect r = place();
    to->px = x * density;
    to->py = y * density;
    to->x = r.w > 0 ? SDL_clamp((to->px - r.x) / r.w, 0.f, 1.f) : 0;
    to->y = r.h > 0 ? SDL_clamp((to->py - r.y) / r.h, 0.f, 1.f) : 0;
}

// The next thing that happened; 0 after waiting that long for nothing
API int cr_event(Event *to, int wait) {
    SDL_Event e;
    memset(to, 0, sizeof *to);
    if (!SDL_WaitEventTimeout(&e, wait)) return 0;
    if (e.type == frameEvent) {
        SDL_SetAtomicInt(&frameWaits, 0);
        to->type = PICTURE;
        return 1;
    }
    switch (e.type) {
        case SDL_EVENT_QUIT:
        case SDL_EVENT_WINDOW_CLOSE_REQUESTED: to->type = CLOSE; break;
        case SDL_EVENT_KEY_DOWN:
        case SDL_EVENT_KEY_UP:
            to->type = e.type == SDL_EVENT_KEY_DOWN ? KEY_DOWN : KEY_UP;
            to->a = e.key.scancode;
            to->b = (int)e.key.key;
            to->repeat = e.key.repeat;
            break;
        case SDL_EVENT_TEXT_INPUT: to->type = TEXT; SDL_strlcpy(to->text, e.text.text, sizeof to->text); break;
        case SDL_EVENT_MOUSE_MOTION:
            to->type = MOVE;
            at(to, e.motion.x, e.motion.y);
            to->dx = e.motion.xrel;
            to->dy = e.motion.yrel;
            break;
        case SDL_EVENT_MOUSE_BUTTON_DOWN:
        case SDL_EVENT_MOUSE_BUTTON_UP:
            to->type = e.type == SDL_EVENT_MOUSE_BUTTON_DOWN ? BUTTON_DOWN : BUTTON_UP;
            to->a = e.button.button;
            at(to, e.button.x, e.button.y);
            break;
        case SDL_EVENT_MOUSE_WHEEL: to->type = WHEEL; to->dy = e.wheel.direction == SDL_MOUSEWHEEL_FLIPPED ? -e.wheel.y : e.wheel.y; break;
        case SDL_EVENT_WINDOW_FOCUS_GAINED: to->type = FOCUS; break;
        case SDL_EVENT_WINDOW_FOCUS_LOST: to->type = BLUR; break;
        case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
        case SDL_EVENT_WINDOW_DISPLAY_SCALE_CHANGED:
        case SDL_EVENT_WINDOW_EXPOSED: to->type = SIZE; break;
        case SDL_EVENT_GAMEPAD_ADDED:
            for (int i = 0; i < 4; i++)
                if (!pads[i]) { pads[i] = SDL_OpenGamepad(e.gdevice.which); break; }
            break;
        case SDL_EVENT_GAMEPAD_REMOVED:
            for (int i = 0; i < 4; i++)
                if (pads[i] && SDL_GetGamepadID(pads[i]) == e.gdevice.which) { SDL_CloseGamepad(pads[i]); pads[i] = NULL; }
            break;
        default: break;
    }
    return 1;
}

// The twelve bytes of XInput's XINPUT_GAMEPAD; 0: there is none
API int cr_pad(int index, Uint8 *to) {
    static const struct { SDL_GamepadButton button; Uint16 bit; } all[] = {
        {SDL_GAMEPAD_BUTTON_DPAD_UP, 1}, {SDL_GAMEPAD_BUTTON_DPAD_DOWN, 2}, {SDL_GAMEPAD_BUTTON_DPAD_LEFT, 4}, {SDL_GAMEPAD_BUTTON_DPAD_RIGHT, 8},
        {SDL_GAMEPAD_BUTTON_START, 0x10}, {SDL_GAMEPAD_BUTTON_BACK, 0x20}, {SDL_GAMEPAD_BUTTON_LEFT_STICK, 0x40}, {SDL_GAMEPAD_BUTTON_RIGHT_STICK, 0x80},
        {SDL_GAMEPAD_BUTTON_LEFT_SHOULDER, 0x100}, {SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER, 0x200},
        {SDL_GAMEPAD_BUTTON_SOUTH, 0x1000}, {SDL_GAMEPAD_BUTTON_EAST, 0x2000}, {SDL_GAMEPAD_BUTTON_WEST, 0x4000}, {SDL_GAMEPAD_BUTTON_NORTH, 0x8000}};
    SDL_Gamepad *pad = pads[index];
    if (!pad) return 0;
    Uint16 buttons = 0;
    for (size_t i = 0; i < SDL_arraysize(all); i++) if (SDL_GetGamepadButton(pad, all[i].button)) buttons |= all[i].bit;
    // XInput's sticks go up where SDL's go down
    Sint16 sticks[4] = {SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTX), (Sint16)(-1 - SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTY)),
                        SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_RIGHTX), (Sint16)(-1 - SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_RIGHTY))};
    memcpy(to, &buttons, 2);
    to[2] = (Uint8)(SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFT_TRIGGER) >> 7);
    to[3] = (Uint8)(SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_RIGHT_TRIGGER) >> 7);
    memcpy(to + 4, sticks, 8);
    return 1;
}

// ---- The picture

API int cr_decoder(void) {
    avcodec_free_context(&decoder);
    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_H264);
    if (!codec || !(decoder = avcodec_alloc_context3(codec))) return 0;
    // Every picture at once: threads that work on several pictures would hold them back
    decoder->flags |= AV_CODEC_FLAG_LOW_DELAY;
    decoder->thread_type = FF_THREAD_SLICE;
    decoder->thread_count = SDL_clamp(SDL_GetNumLogicalCPUCores(), 1, 4);
    if (!packet) packet = av_packet_alloc();
    if (!decoded) decoded = av_frame_alloc();
    return avcodec_open2(decoder, codec, NULL) >= 0;
}

// How many pictures came out, and the time of the last; below 0: it is broken, start anew
API int cr_decode(const Uint8 *data, int size, Sint64 time, Sint64 *out) {
    if (!decoder || av_new_packet(packet, size) < 0) return -1;
    memcpy(packet->data, data, size);
    packet->pts = packet->dts = time;
    int count = 0, r = avcodec_send_packet(decoder, packet);
    av_packet_unref(packet);
    if (r < 0 && r != AVERROR(EAGAIN)) return -1;
    while ((r = avcodec_receive_frame(decoder, decoded)) >= 0) {
        if (decoded->format != AV_PIX_FMT_YUV420P && decoded->format != AV_PIX_FMT_YUVJ420P) { av_frame_unref(decoded); return -2; }
        *out = decoded->pts;
        count++;
        SDL_LockMutex(lock);
        av_frame_unref(newest);
        av_frame_move_ref(newest, decoded);
        hasNewest = true;
        SDL_UnlockMutex(lock);
    }
    if (count && SDL_CompareAndSwapAtomicInt(&frameWaits, 0, 1)) {
        SDL_Event e = {.type = frameEvent};
        SDL_PushEvent(&e);
    }
    return r == AVERROR(EAGAIN) ? count : -1;
}

API void cr_forget(void) {
    SDL_LockMutex(lock);
    av_frame_unref(newest);
    hasNewest = false;
    SDL_UnlockMutex(lock);
    av_frame_unref(shown);
    hasShown = false;
}

static void upload(void) {
    SDL_LockMutex(lock);
    bool fresh = hasNewest;
    if (fresh) {
        av_frame_unref(shown);
        av_frame_move_ref(shown, newest);
        hasNewest = false;
        hasShown = true;
    }
    SDL_UnlockMutex(lock);
    if (!fresh) return;
    static SDL_Colorspace was;
    // Only 0 (it does not say) and 1 are the usual range
    SDL_Colorspace now = shown->color_range == AVCOL_RANGE_JPEG || shown->format == AV_PIX_FMT_YUVJ420P ? SDL_COLORSPACE_BT709_FULL : SDL_COLORSPACE_BT709_LIMITED;
    if (!picture || picture->w != shown->width || picture->h != shown->height || was != now) {
        if (picture) SDL_DestroyTexture(picture);
        SDL_PropertiesID p = SDL_CreateProperties();
        SDL_SetNumberProperty(p, SDL_PROP_TEXTURE_CREATE_FORMAT_NUMBER, SDL_PIXELFORMAT_IYUV);
        SDL_SetNumberProperty(p, SDL_PROP_TEXTURE_CREATE_COLORSPACE_NUMBER, now);
        SDL_SetNumberProperty(p, SDL_PROP_TEXTURE_CREATE_ACCESS_NUMBER, SDL_TEXTUREACCESS_STREAMING);
        SDL_SetNumberProperty(p, SDL_PROP_TEXTURE_CREATE_WIDTH_NUMBER, shown->width);
        SDL_SetNumberProperty(p, SDL_PROP_TEXTURE_CREATE_HEIGHT_NUMBER, shown->height);
        picture = SDL_CreateTextureWithProperties(renderer, p);
        SDL_DestroyProperties(p);
        was = now;
        if (!picture) return;
    }
    SDL_UpdateYUVTexture(picture, NULL, shown->data[0], shown->linesize[0], shown->data[1], shown->linesize[1], shown->data[2], shown->linesize[2]);
}

// What lies above the picture: BGRA as big as the window; nothing: NULL
API void cr_overlay(const void *pixels, int w, int h) {
    if (!pixels) { if (overlay) SDL_DestroyTexture(overlay); overlay = NULL; return; }
    if (!overlay || w != overlayW || h != overlayH) {
        if (overlay) SDL_DestroyTexture(overlay);
        overlay = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, w, h);
        if (!overlay) return;
        SDL_SetTextureBlendMode(overlay, SDL_BLENDMODE_BLEND_PREMULTIPLIED);
        overlayW = w;
        overlayH = h;
    }
    SDL_UpdateTexture(overlay, NULL, pixels, w * 4);
}

// 1: there is a picture of the game
API int cr_draw(void) {
    upload();
    SDL_SetRenderDrawColor(renderer, 0, 0, 0, 255);
    SDL_RenderClear(renderer);
    if (hasShown && picture) {
        SDL_FRect r = place();
        SDL_RenderTexture(renderer, picture, NULL, &r);
    }
    if (overlay) {
        SDL_FRect all = {0, 0, (float)overlayW, (float)overlayH};
        SDL_RenderTexture(renderer, overlay, NULL, &all);
    }
    SDL_RenderPresent(renderer);
    return hasShown;
}

// The picture alone in its own size, RGBA; 0: there is none or no room for it
API int cr_snapshot(Uint8 *to, int room, int *w, int *h) {
    if (!hasShown || !picture) return 0;
    *w = shown->width;
    *h = shown->height;
    if (*w * *h * 4 > room) return 0;
    SDL_Texture *target = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_RGBA32, SDL_TEXTUREACCESS_TARGET, *w, *h);
    if (!target) return 0;
    SDL_SetRenderTarget(renderer, target);
    SDL_RenderTexture(renderer, picture, NULL, NULL);
    SDL_Surface *raw = SDL_RenderReadPixels(renderer, NULL), *good = raw ? SDL_ConvertSurface(raw, SDL_PIXELFORMAT_RGBA32) : NULL;
    SDL_SetRenderTarget(renderer, NULL);
    SDL_DestroyTexture(target);
    if (good) for (int y = 0; y < *h; y++) memcpy(to + (size_t)y * *w * 4, (Uint8 *)good->pixels + (size_t)y * good->pitch, *w * 4);
    SDL_DestroySurface(raw);
    if (!good) return 0;
    SDL_DestroySurface(good);
    return 1;
}

// ---- The sound: 16 bit, stereo, 48000 a second

API int cr_speaker(int on, float volume) {
    if (!on) { if (sound) SDL_DestroyAudioStream(sound); sound = NULL; return 1; }
    if (!sound) {
        SDL_AudioSpec spec = {SDL_AUDIO_S16LE, 2, 48000};
        sound = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
        if (!sound) return 0;
        SDL_ResumeAudioStreamDevice(sound);
    }
    SDL_SetAudioStreamGain(sound, volume);
    return 1;
}

API void cr_sound(const Uint8 *data, int size) {
    static const Uint8 quiet[48000 * 4 * 25 / 1000];
    if (!sound) return;
    int waits = SDL_GetAudioStreamQueued(sound);
    // More than 120 ms waiting: the network held it up, leave some out
    if (waits > 48000 * 4 * 120 / 1000) skipping = true;
    if (skipping && waits > 48000 * 4 * 40 / 1000) return;
    skipping = false;
    // After a gap a little is collected first, or it would crackle on
    if (waits == 0) SDL_PutAudioStreamData(sound, quiet, sizeof quiet);
    SDL_PutAudioStreamData(sound, data, size);
}

// ---- MP4 files: the picture goes in as it came

typedef struct {
    AVFormatContext *file;
    AVCodecContext *aac;
    AVPacket *packet;
    AVFrame *frame;
    float left[1024], right[1024];
    int filled;
    Sint64 samples, lastVideo;
    int step;
} Mux;

static int drain(Mux *m) {
    int r;
    while ((r = avcodec_receive_packet(m->aac, m->packet)) >= 0) {
        m->packet->stream_index = 1;
        av_packet_rescale_ts(m->packet, m->aac->time_base, m->file->streams[1]->time_base);
        if ((r = av_interleaved_write_frame(m->file, m->packet)) < 0) return r;
    }
    return r == AVERROR(EAGAIN) || r == AVERROR_EOF ? 0 : r;
}

static void drop(Mux *m) {
    if (m->file && m->file->pb) avio_closep(&m->file->pb);
    avformat_free_context(m->file);
    avcodec_free_context(&m->aac);
    av_packet_free(&m->packet);
    av_frame_free(&m->frame);
    SDL_free(m);
}

// sets: the parameter sets with start codes
API void *cr_mux_open(const char *name, const Uint8 *sets, int size, int w, int h, int rate) {
    Mux *m = SDL_calloc(1, sizeof *m);
    const AVCodec *codec = avcodec_find_encoder(AV_CODEC_ID_AAC);
    if (!m) return NULL;
    m->lastVideo = -1;
    m->step = 90000 / rate;
    m->packet = av_packet_alloc();
    m->frame = av_frame_alloc();
    if (!codec || avformat_alloc_output_context2(&m->file, NULL, "mp4", name) < 0) goto bad;
    AVStream *video = avformat_new_stream(m->file, NULL), *audio = avformat_new_stream(m->file, NULL);
    m->aac = avcodec_alloc_context3(codec);
    if (!video || !audio || !m->aac) goto bad;
    AVCodecParameters *p = video->codecpar;
    p->codec_type = AVMEDIA_TYPE_VIDEO;
    p->codec_id = AV_CODEC_ID_H264;
    p->width = w;
    p->height = h;
    p->color_primaries = AVCOL_PRI_BT709;
    p->color_trc = AVCOL_TRC_BT709;
    p->color_space = AVCOL_SPC_BT709;
    if (!(p->extradata = av_mallocz(size + AV_INPUT_BUFFER_PADDING_SIZE))) goto bad;
    memcpy(p->extradata, sets, size);
    p->extradata_size = size;
    video->time_base = (AVRational){1, 90000};
    video->avg_frame_rate = (AVRational){rate, 1};
    m->aac->sample_fmt = AV_SAMPLE_FMT_FLTP;
    m->aac->sample_rate = 48000;
    m->aac->bit_rate = 192000;
    m->aac->time_base = (AVRational){1, 48000};
    av_channel_layout_default(&m->aac->ch_layout, 2);
    if (m->file->oformat->flags & AVFMT_GLOBALHEADER) m->aac->flags |= AV_CODEC_FLAG_GLOBAL_HEADER;
    if (avcodec_open2(m->aac, codec, NULL) < 0 || avcodec_parameters_from_context(audio->codecpar, m->aac) < 0) goto bad;
    audio->time_base = m->aac->time_base;
    m->frame->format = AV_SAMPLE_FMT_FLTP;
    m->frame->nb_samples = 1024;
    m->frame->sample_rate = 48000;
    av_channel_layout_copy(&m->frame->ch_layout, &m->aac->ch_layout);
    if (av_frame_get_buffer(m->frame, 0) < 0 || avio_open(&m->file->pb, name, AVIO_FLAG_WRITE) < 0) goto bad;
    AVDictionary *how = NULL;
    av_dict_set(&how, "movflags", "+faststart", 0);
    int r = avformat_write_header(m->file, &how);
    av_dict_free(&how);
    if (r >= 0) return m;
bad:
    drop(m);
    return NULL;
}

// time: microseconds since the start
API int cr_mux_video(Mux *m, const Uint8 *data, int size, Sint64 time, int key) {
    Sint64 at = SDL_max(time * 9 / 100, m->lastVideo + 1);
    if (av_new_packet(m->packet, size) < 0) return 0;
    memcpy(m->packet->data, data, size);
    m->packet->pts = m->packet->dts = at;
    m->packet->duration = m->step;
    m->packet->stream_index = 0;
    if (key) m->packet->flags |= AV_PKT_FLAG_KEY;
    m->lastVideo = at;
    av_packet_rescale_ts(m->packet, (AVRational){1, 90000}, m->file->streams[0]->time_base);
    return av_interleaved_write_frame(m->file, m->packet) >= 0;
}

static int encode(Mux *m) {
    if (av_frame_make_writable(m->frame) < 0) return 0;
    memcpy(m->frame->data[0], m->left, sizeof m->left);
    memcpy(m->frame->data[1], m->right, sizeof m->right);
    m->frame->pts = m->samples;
    m->samples += 1024;
    m->filled = 0;
    return avcodec_send_frame(m->aac, m->frame) >= 0 && drain(m) >= 0;
}

static int add(Mux *m, float left, float right) {
    m->left[m->filled] = left;
    m->right[m->filled++] = right;
    return m->filled < 1024 || encode(m);
}

API int cr_mux_audio(Mux *m, const Sint16 *data, int frames, Sint64 time) {
    // Silence where nothing came
    Sint64 due = time * 48 / 1000;
    while (m->samples + m->filled + 480 < due) if (!add(m, 0, 0)) return 0;
    for (int i = 0; i < frames; i++) if (!add(m, data[i * 2] / 32768.f, data[i * 2 + 1] / 32768.f)) return 0;
    return 1;
}

// Closes it in any case; 0: the file is not whole
API int cr_mux_close(Mux *m) {
    while (m->filled) if (!add(m, 0, 0)) break;
    int good = avcodec_send_frame(m->aac, NULL) >= 0 && drain(m) >= 0;
    good &= av_write_trailer(m->file) >= 0;
    if (m->file->pb && avio_closep(&m->file->pb) < 0) good = 0;
    drop(m);
    return good;
}
