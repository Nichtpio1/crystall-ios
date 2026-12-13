#import "CrystallRemux.h"
#include <errno.h>
#include <unistd.h>

#if CRYSTALL_FFMPEG
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/avutil.h>
#endif

NSString *const CrystallRemuxErrorDomain = @"CrystallRemux";

static NSError *CRError(CrystallRemuxError code, NSDictionary *info) {
    return [NSError errorWithDomain:CrystallRemuxErrorDomain code:code userInfo:info];
}

#if CRYSTALL_FFMPEG

// What AVPlayer plays from an MP4
static BOOL CRVideoPlayable(enum AVCodecID codec) {
    return codec == AV_CODEC_ID_H264 || codec == AV_CODEC_ID_HEVC || codec == AV_CODEC_ID_MPEG4;
}

static BOOL CRAudioPlayable(enum AVCodecID codec) {
    switch (codec) {
        case AV_CODEC_ID_AAC:
        case AV_CODEC_ID_MP3:
        case AV_CODEC_ID_AC3:
        case AV_CODEC_ID_EAC3:
        case AV_CODEC_ID_ALAC:
        case AV_CODEC_ID_FLAC:
            return YES;
        default:
            return NO;
    }
}

// The stream of one kind to keep: the file's main one if iOS can play it, else the first that it
// can (-1: none). *seen: the codec of the main one, to say why nothing fits.
static int CRPickStream(AVFormatContext *in, enum AVMediaType type, BOOL (*playable)(enum AVCodecID), enum AVCodecID *seen) {
    *seen = AV_CODEC_ID_NONE;
    int best = av_find_best_stream(in, type, -1, -1, NULL, 0);
    if (best >= 0 && !(in->streams[best]->disposition & AV_DISPOSITION_ATTACHED_PIC)) {
        *seen = in->streams[best]->codecpar->codec_id;
        if (playable(*seen)) return best;
    }
    for (unsigned i = 0; i < in->nb_streams; i++) {
        AVStream *stream = in->streams[i];
        if (stream->codecpar->codec_type != type || (stream->disposition & AV_DISPOSITION_ATTACHED_PIC)) continue;
        if (*seen == AV_CODEC_ID_NONE) *seen = stream->codecpar->codec_id;
        if (playable(stream->codecpar->codec_id)) return (int)i;
    }
    return -1;
}

// Copies the picture (and the sound, if audio >= 0) into an MP4. 0 or an FFmpeg error.
static int CRWrite(AVFormatContext *in, int video, int audio, const char *target, void (^progress)(double)) {
    AVFormatContext *out = NULL;
    int ret = avformat_alloc_output_context2(&out, NULL, "mp4", target);
    if (ret < 0) return ret;
    if (!out) return AVERROR(ENOMEM);
    AVPacket *packet = NULL;
    int keep[2] = {video, audio};
    int outIndex[2] = {-1, -1};
    int64_t last[2] = {INT64_MIN, INT64_MIN};
    do {
        for (int k = 0; k < 2 && ret >= 0; k++) {
            if (keep[k] < 0) continue;
            AVStream *source = in->streams[keep[k]];
            AVStream *copy = avformat_new_stream(out, NULL);
            if (!copy) {
                ret = AVERROR(ENOMEM);
                break;
            }
            ret = avcodec_parameters_copy(copy->codecpar, source->codecpar);
            // The sample entry iOS wants for HEVC ("hvc1": parameter sets up front, as MKV has them)
            copy->codecpar->codec_tag = source->codecpar->codec_id == AV_CODEC_ID_HEVC ? MKTAG('h', 'v', 'c', '1') : 0;
            copy->time_base = source->time_base;
            outIndex[k] = copy->index;
        }
        if (ret < 0) break;
        // FLAC and Opus in MP4 were "experimental" in older FFmpeg
        out->strict_std_compliance = FF_COMPLIANCE_EXPERIMENTAL;
        ret = avio_open(&out->pb, target, AVIO_FLAG_WRITE);
        if (ret < 0) break;
        ret = avformat_write_header(out, NULL);
        if (ret < 0) break;
        packet = av_packet_alloc();
        if (!packet) {
            ret = AVERROR(ENOMEM);
            break;
        }
        int64_t size = avio_size(in->pb);
        unsigned count = 0;
        // A read error part way (a damaged end, say) ends the video there, as the ffmpeg tool does
        while (av_read_frame(in, packet) >= 0) {
            int k = packet->stream_index == video ? 0 : (audio >= 0 && packet->stream_index == audio ? 1 : -1);
            if (k < 0) {
                av_packet_unref(packet);
                continue;
            }
            AVStream *copy = out->streams[outIndex[k]];
            av_packet_rescale_ts(packet, in->streams[packet->stream_index]->time_base, copy->time_base);
            // MP4 needs each frame's decode time, always rising, and never after its show time
            if (packet->dts == AV_NOPTS_VALUE) packet->dts = packet->pts;
            if (packet->dts == AV_NOPTS_VALUE) {
                av_packet_unref(packet);
                continue;
            }
            if (last[k] != INT64_MIN && packet->dts <= last[k]) packet->dts = last[k] + 1;
            if (packet->pts == AV_NOPTS_VALUE || packet->pts < packet->dts) packet->pts = packet->dts;
            last[k] = packet->dts;
            packet->stream_index = outIndex[k];
            packet->pos = -1;
            ret = av_interleaved_write_frame(out, packet);
            if (ret < 0) break;
            if (progress && size > 0 && (++count & 63) == 0) {
                progress(MIN(1.0, (double)avio_tell(in->pb) / (double)size));
            }
        }
        if (ret < 0) break;
        if (last[0] == INT64_MIN) {
            ret = AVERROR_INVALIDDATA;
            break;
        }
        ret = av_write_trailer(out);
    } while (0);
    av_packet_free(&packet);
    if (out->pb) avio_closep(&out->pb);
    avformat_free_context(out);
    return ret;
}

static NSString *CRCodecName(enum AVCodecID codec) {
    const char *name = avcodec_get_name(codec);
    return name ? @(name).uppercaseString : @"?";
}

// One go at it, with or without the sound. 0, or an FFmpeg error, or *error for a file that won't do.
static int CRConvert(NSString *source, NSString *target, BOOL withSound, void (^progress)(double), NSError **error) {
    AVFormatContext *in = NULL;
    int ret = avformat_open_input(&in, source.fileSystemRepresentation, NULL, NULL);
    if (ret < 0) {
        *error = CRError(CrystallRemuxErrorUnreadable, nil);
        return ret;
    }
    // Fills in what the header leaves out (the frame order of H.264/HEVC); not needed by every file
    avformat_find_stream_info(in, NULL);
    enum AVCodecID videoCodec, audioCodec;
    int video = CRPickStream(in, AVMEDIA_TYPE_VIDEO, CRVideoPlayable, &videoCodec);
    int audio = withSound ? CRPickStream(in, AVMEDIA_TYPE_AUDIO, CRAudioPlayable, &audioCodec) : -1;
    if (video < 0) {
        avformat_close_input(&in);
        if (videoCodec == AV_CODEC_ID_NONE) {
            *error = CRError(CrystallRemuxErrorNoVideo, nil);
        } else {
            *error = CRError(CrystallRemuxErrorUnsupportedVideo, @{@"codec": CRCodecName(videoCodec)});
        }
        return AVERROR_INVALIDDATA;
    }
    unlink(target.fileSystemRepresentation);
    ret = CRWrite(in, video, audio, target.fileSystemRepresentation, progress);
    avformat_close_input(&in);
    if (ret < 0) unlink(target.fileSystemRepresentation);
    return ret;
}

#endif

@implementation CrystallRemux

+ (BOOL)available {
#if CRYSTALL_FFMPEG
    return YES;
#else
    return NO;
#endif
}

+ (BOOL)needsRemux:(NSString *)extension {
    NSString *name = extension.lowercaseString;
    return [name isEqualToString:@"mkv"] || [name isEqualToString:@"webm"];
}

+ (BOOL)remux:(NSString *)source to:(NSString *)target progress:(void (^)(double))progress error:(NSError **)error {
    NSError *problem = nil;
    BOOL ok = [self convert:source to:target progress:progress error:&problem];
    if (!ok && error) *error = problem ?: CRError(CrystallRemuxErrorFailed, nil);
    return ok;
}

+ (BOOL)convert:(NSString *)source to:(NSString *)target progress:(void (^)(double))progress error:(NSError **)error {
#if CRYSTALL_FFMPEG
    av_log_set_level(AV_LOG_ERROR);
    NSFileManager *fm = NSFileManager.defaultManager;
    // Room for a second copy of the video, the size it already is, and a little more
    unsigned long long size = [fm attributesOfItemAtPath:source error:nil].fileSize;
    NSNumber *free = [fm attributesOfFileSystemForPath:target.stringByDeletingLastPathComponent error:nil][NSFileSystemFreeSize];
    if (free && free.unsignedLongLongValue < size + 64ull * 1024 * 1024) {
        *error = CRError(CrystallRemuxErrorNoSpace, nil);
        return NO;
    }
    int ret = CRConvert(source, target, YES, progress, error);
    if (ret >= 0) return YES;
    if (*error) return NO;
    if (ret != AVERROR(ENOSPC)) {
        // Perhaps it was the sound: the picture alone, then
        if (progress) progress(0);
        ret = CRConvert(source, target, NO, progress, error);
        if (ret >= 0) return YES;
        if (*error) return NO;
    }
    if (ret == AVERROR(ENOSPC)) {
        *error = CRError(CrystallRemuxErrorNoSpace, nil);
    } else {
        char text[AV_ERROR_MAX_STRING_SIZE] = {0};
        av_strerror(ret, text, sizeof(text));
        *error = CRError(CrystallRemuxErrorFailed, @{NSLocalizedFailureReasonErrorKey: @(text)});
    }
    return NO;
#else
    *error = CRError(CrystallRemuxErrorUnavailable, nil);
    return NO;
#endif
}

@end
