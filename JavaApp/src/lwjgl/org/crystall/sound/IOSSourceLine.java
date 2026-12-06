package org.crystall.sound;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import javax.sound.sampled.AudioFormat;
import javax.sound.sampled.AudioSystem;
import javax.sound.sampled.BooleanControl;
import javax.sound.sampled.Control;
import javax.sound.sampled.FloatControl;
import javax.sound.sampled.LineEvent;
import javax.sound.sampled.LineListener;
import javax.sound.sampled.LineUnavailableException;
import javax.sound.sampled.SourceDataLine;

/**
 * A SourceDataLine that plays through an iOS Audio Queue.
 * Takes signed/unsigned integer PCM (8-32 bit) and float PCM, mono or stereo, any rate;
 * everything that is not 16-bit signed little-endian is converted before it goes native.
 */
final class IOSSourceLine implements SourceDataLine {
    private static final AudioFormat DEFAULT_FORMAT = new AudioFormat(44100f, 16, 2, true, false);
    private static final float DEFAULT_BUFFER_SECONDS = 0.5f;

    // Sample kinds for conversion to 16-bit signed little-endian
    private static final int S8 = 0, U8 = 1, S16LE = 2, S16BE = 3, U16LE = 4, U16BE = 5,
            S24LE = 6, S24BE = 7, S32LE = 8, S32BE = 9, F32LE = 10, F32BE = 11, F64LE = 12, F64BE = 13;

    private final IOSMixer mixer;
    private final Object lock = new Object();
    private final List<LineListener> listeners = new CopyOnWriteArrayList<>();
    private final FloatControl gain = new GainControl();
    private final BooleanControl mute = new MuteControl();

    private AudioFormat format;
    private final int requestedBufferSize;
    private int bufferSize;
    private int kind;
    private int inFrameBytes;
    private int outFrameBytes;
    private volatile long handle;
    private volatile boolean open;
    private volatile boolean running;
    private long lastFrames;

    IOSSourceLine(IOSMixer mixer, AudioFormat format, int bufferSize) {
        this.mixer = mixer;
        this.format = complete(format);
        this.requestedBufferSize = bufferSize;
        this.bufferSize = defaultBufferSize(this.format, bufferSize);
    }

    static AudioFormat[] supportedFormats() {
        List<AudioFormat> list = new ArrayList<>();
        int ns = AudioSystem.NOT_SPECIFIED;
        for (int channels = 1; channels <= 2; channels++) {
            AudioFormat.Encoding signed = AudioFormat.Encoding.PCM_SIGNED;
            AudioFormat.Encoding unsigned = AudioFormat.Encoding.PCM_UNSIGNED;
            AudioFormat.Encoding pcmFloat = AudioFormat.Encoding.PCM_FLOAT;
            list.add(new AudioFormat(signed, ns, 16, channels, ns, ns, false));
            list.add(new AudioFormat(signed, ns, 16, channels, ns, ns, true));
            list.add(new AudioFormat(signed, ns, 8, channels, ns, ns, false));
            list.add(new AudioFormat(unsigned, ns, 8, channels, ns, ns, false));
            for (boolean bigEndian : new boolean[]{false, true}) {
                list.add(new AudioFormat(signed, ns, 24, channels, ns, ns, bigEndian));
                list.add(new AudioFormat(signed, ns, 32, channels, ns, ns, bigEndian));
                list.add(new AudioFormat(unsigned, ns, 16, channels, ns, ns, bigEndian));
                list.add(new AudioFormat(pcmFloat, ns, 32, channels, ns, ns, bigEndian));
                list.add(new AudioFormat(pcmFloat, ns, 64, channels, ns, ns, bigEndian));
            }
        }
        return list.toArray(new AudioFormat[0]);
    }

    static boolean isSupported(AudioFormat f) {
        return f != null && kindOf(f) >= 0;
    }

    private static int kindOf(AudioFormat f) {
        int channels = f.getChannels();
        if (channels != 1 && channels != 2) {
            return -1;
        }
        float rate = f.getSampleRate();
        if (rate != AudioSystem.NOT_SPECIFIED && (rate < 1000 || rate > 384000)) {
            return -1;
        }
        int bits = f.getSampleSizeInBits();
        if (f.getFrameSize() != AudioSystem.NOT_SPECIFIED && f.getFrameSize() != (bits + 7) / 8 * channels) {
            return -1;
        }
        boolean be = f.isBigEndian();
        AudioFormat.Encoding e = f.getEncoding();
        if (AudioFormat.Encoding.PCM_SIGNED.equals(e)) {
            switch (bits) {
                case 8: return S8;
                case 16: return be ? S16BE : S16LE;
                case 24: return be ? S24BE : S24LE;
                case 32: return be ? S32BE : S32LE;
                default: return -1;
            }
        } else if (AudioFormat.Encoding.PCM_UNSIGNED.equals(e)) {
            switch (bits) {
                case 8: return U8;
                case 16: return be ? U16BE : U16LE;
                default: return -1;
            }
        } else if (AudioFormat.Encoding.PCM_FLOAT.equals(e)) {
            switch (bits) {
                case 32: return be ? F32BE : F32LE;
                case 64: return be ? F64BE : F64LE;
                default: return -1;
            }
        }
        return -1;
    }

    /** Fills in what the caller left open (rate, frame size) with the usual defaults. */
    private static AudioFormat complete(AudioFormat f) {
        if (f == null || !isSupported(f)) {
            return DEFAULT_FORMAT;
        }
        float rate = f.getSampleRate() == AudioSystem.NOT_SPECIFIED ? 44100f : f.getSampleRate();
        int frameSize = (f.getSampleSizeInBits() + 7) / 8 * f.getChannels();
        return new AudioFormat(f.getEncoding(), rate, f.getSampleSizeInBits(), f.getChannels(),
                frameSize, rate, f.isBigEndian());
    }

    private static int defaultBufferSize(AudioFormat f, int requested) {
        int frameSize = f.getFrameSize();
        int frames = requested > 0 ? requested / frameSize : (int) (f.getSampleRate() * DEFAULT_BUFFER_SECONDS);
        return Math.max(frames, 1024) * frameSize;
    }

    // SourceDataLine

    @Override
    public void open(AudioFormat requested, int requestedSize) throws LineUnavailableException {
        LineEvent.Type event = null;
        synchronized (lock) {
            if (requested == null) {
                throw new NullPointerException("format");
            }
            if (!isSupported(requested)) {
                throw new IllegalArgumentException("Format not supported: " + requested);
            }
            AudioFormat f = complete(requested);
            if (open) {
                if (!f.matches(format)) {
                    throw new IllegalStateException("Line is already open with format " + format);
                }
                return;
            }
            int size = defaultBufferSize(f, requestedSize);
            int frames = size / f.getFrameSize();
            int outFrame = 2 * f.getChannels();
            long h = IOSAudio.nOpen(f.getSampleRate(), f.getChannels(), frames * outFrame);
            if (h == 0) {
                throw new LineUnavailableException("iOS could not open audio output for " + f);
            }
            format = f;
            kind = kindOf(f);
            inFrameBytes = f.getFrameSize();
            outFrameBytes = outFrame;
            bufferSize = size;
            lastFrames = 0;
            handle = h;
            open = true;
            running = false;
            applyVolume();
            mixer.lineOpened(this);
            event = LineEvent.Type.OPEN;
        }
        fire(event);
    }

    @Override
    public void open(AudioFormat requested) throws LineUnavailableException {
        open(requested, requestedBufferSize);
    }

    @Override
    public void open() throws LineUnavailableException {
        open(format, requestedBufferSize);
    }

    @Override
    public int write(byte[] b, int off, int len) {
        if (len % inFrameBytesOr(format) != 0) {
            throw new IllegalArgumentException("Can only write whole frames (" + len + " bytes is not a multiple of "
                    + inFrameBytesOr(format) + ")");
        }
        if (off < 0 || len < 0 || off + len > b.length) {
            throw new ArrayIndexOutOfBoundsException("off " + off + ", len " + len + ", array " + b.length);
        }
        long h = handle;
        if (h == 0 || len == 0) {
            return 0;
        }
        if (kind == S16LE) {
            return IOSAudio.nWrite(h, b, off, len);
        }
        int inFrame = inFrameBytes, outFrame = outFrameBytes, channels = outFrame / 2;
        int framesLeft = len / inFrame;
        byte[] tmp = new byte[Math.min(framesLeft, 4096) * outFrame];
        int written = 0;
        while (framesLeft > 0) {
            int frames = Math.min(framesLeft, tmp.length / outFrame);
            convert(b, off + written, tmp, frames * channels);
            int n = IOSAudio.nWrite(h, tmp, 0, frames * outFrame);
            int done = n / outFrame;
            written += done * inFrame;
            framesLeft -= done;
            if (done < frames) {
                break;
            }
        }
        return written;
    }

    private static int inFrameBytesOr(AudioFormat f) {
        int size = f.getFrameSize();
        return size > 0 ? size : 1;
    }

    private void convert(byte[] in, int pos, byte[] out, int samples) {
        int k = kind;
        for (int i = 0, o = 0; i < samples; i++, o += 2) {
            int v;
            switch (k) {
                case S8: v = in[pos++] << 8; break;
                case U8: v = ((in[pos++] & 0xff) - 128) << 8; break;
                case S16BE: v = (in[pos] << 8) | (in[pos + 1] & 0xff); pos += 2; break;
                case U16LE: v = (((in[pos + 1] & 0xff) << 8) | (in[pos] & 0xff)) - 32768; pos += 2; break;
                case U16BE: v = (((in[pos] & 0xff) << 8) | (in[pos + 1] & 0xff)) - 32768; pos += 2; break;
                case S24LE: v = (in[pos + 2] << 8) | (in[pos + 1] & 0xff); pos += 3; break;
                case S24BE: v = (in[pos] << 8) | (in[pos + 1] & 0xff); pos += 3; break;
                case S32LE: v = (in[pos + 3] << 8) | (in[pos + 2] & 0xff); pos += 4; break;
                case S32BE: v = (in[pos] << 8) | (in[pos + 1] & 0xff); pos += 4; break;
                case F32LE: v = fromFloat(Float.intBitsToFloat(int32(in, pos, false))); pos += 4; break;
                case F32BE: v = fromFloat(Float.intBitsToFloat(int32(in, pos, true))); pos += 4; break;
                case F64LE: v = fromFloat(Double.longBitsToDouble(int64(in, pos, false))); pos += 8; break;
                case F64BE: v = fromFloat(Double.longBitsToDouble(int64(in, pos, true))); pos += 8; break;
                default: v = (in[pos + 1] << 8) | (in[pos] & 0xff); pos += 2; break;
            }
            out[o] = (byte) v;
            out[o + 1] = (byte) (v >> 8);
        }
    }

    private static int fromFloat(double sample) {
        if (sample != sample) {
            return 0;
        }
        double v = sample * 32767.0;
        return v >= 32767 ? 32767 : (v <= -32768 ? -32768 : (int) Math.round(v));
    }

    private static int int32(byte[] b, int p, boolean bigEndian) {
        if (bigEndian) {
            return (b[p] << 24) | ((b[p + 1] & 0xff) << 16) | ((b[p + 2] & 0xff) << 8) | (b[p + 3] & 0xff);
        }
        return (b[p + 3] << 24) | ((b[p + 2] & 0xff) << 16) | ((b[p + 1] & 0xff) << 8) | (b[p] & 0xff);
    }

    private static long int64(byte[] b, int p, boolean bigEndian) {
        long hi = int32(b, bigEndian ? p : p + 4, bigEndian) & 0xffffffffL;
        long lo = int32(b, bigEndian ? p + 4 : p, bigEndian) & 0xffffffffL;
        return (hi << 32) | lo;
    }

    // DataLine

    @Override
    public void drain() {
        long h = handle;
        if (h != 0) {
            IOSAudio.nDrain(h);
        }
    }

    @Override
    public void flush() {
        long h = handle;
        if (h != 0) {
            IOSAudio.nFlush(h);
        }
    }

    @Override
    public void start() {
        synchronized (lock) {
            if (!open || running) {
                return;
            }
            IOSAudio.nStart(handle);
            running = true;
        }
        fire(LineEvent.Type.START);
    }

    @Override
    public void stop() {
        synchronized (lock) {
            if (!open || !running) {
                return;
            }
            IOSAudio.nStop(handle);
            running = false;
        }
        fire(LineEvent.Type.STOP);
    }

    @Override
    public boolean isRunning() {
        return open && running;
    }

    @Override
    public boolean isActive() {
        return open && running;
    }

    @Override
    public AudioFormat getFormat() {
        return format;
    }

    @Override
    public int getBufferSize() {
        return bufferSize;
    }

    @Override
    public int available() {
        long h = handle;
        if (h == 0) {
            return 0;
        }
        return IOSAudio.nAvailable(h) / outFrameBytes * inFrameBytes;
    }

    @Override
    public int getFramePosition() {
        return (int) getLongFramePosition();
    }

    @Override
    public long getLongFramePosition() {
        long h = handle;
        if (h != 0) {
            lastFrames = IOSAudio.nFramePosition(h);
        }
        return lastFrames;
    }

    @Override
    public long getMicrosecondPosition() {
        return (long) (getLongFramePosition() * 1000000.0 / format.getSampleRate());
    }

    @Override
    public float getLevel() {
        return AudioSystem.NOT_SPECIFIED;
    }

    // Line

    @Override
    public javax.sound.sampled.Line.Info getLineInfo() {
        return mixer.sourceInfo();
    }

    @Override
    public void close() {
        synchronized (lock) {
            if (!open) {
                return;
            }
            long h = handle;
            lastFrames = IOSAudio.nFramePosition(h);
            handle = 0;
            open = false;
            running = false;
            IOSAudio.nClose(h);
            mixer.lineClosed(this);
        }
        fire(LineEvent.Type.CLOSE);
    }

    @Override
    public boolean isOpen() {
        return open;
    }

    @Override
    public Control[] getControls() {
        return new Control[]{gain, mute};
    }

    @Override
    public boolean isControlSupported(Control.Type type) {
        return type == FloatControl.Type.MASTER_GAIN || type == BooleanControl.Type.MUTE;
    }

    @Override
    public Control getControl(Control.Type type) {
        if (type == FloatControl.Type.MASTER_GAIN) {
            return gain;
        }
        if (type == BooleanControl.Type.MUTE) {
            return mute;
        }
        throw new IllegalArgumentException("Unsupported control type: " + type);
    }

    @Override
    public void addLineListener(LineListener listener) {
        if (listener != null) {
            listeners.add(listener);
        }
    }

    @Override
    public void removeLineListener(LineListener listener) {
        listeners.remove(listener);
    }

    private void fire(LineEvent.Type type) {
        if (type == null || listeners.isEmpty()) {
            return;
        }
        LineEvent event = new LineEvent(this, type, getLongFramePosition());
        for (LineListener listener : listeners) {
            try {
                listener.update(event);
            } catch (RuntimeException e) {
                e.printStackTrace();
            }
        }
    }

    private void applyVolume() {
        long h = handle;
        if (h == 0) {
            return;
        }
        float volume = mute.getValue() ? 0f : (float) Math.min(1.0, Math.pow(10.0, gain.getValue() / 20.0));
        IOSAudio.nSetVolume(h, volume);
    }

    // Same range as the desktop JDK; iOS can only turn the volume down, so above 0 dB stays at full volume
    private final class GainControl extends FloatControl {
        GainControl() {
            super(FloatControl.Type.MASTER_GAIN, -80f, 6.0206f, 0.01f, -1, 0f, "dB");
        }

        @Override
        public void setValue(float value) {
            super.setValue(value);
            synchronized (lock) {
                applyVolume();
            }
        }
    }

    private final class MuteControl extends BooleanControl {
        MuteControl() {
            super(BooleanControl.Type.MUTE, false);
        }

        @Override
        public void setValue(boolean value) {
            super.setValue(value);
            synchronized (lock) {
                applyVolume();
            }
        }
    }
}
