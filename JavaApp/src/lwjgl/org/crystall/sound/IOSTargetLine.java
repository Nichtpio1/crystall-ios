package org.crystall.sound;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.locks.ReentrantReadWriteLock;
import javax.sound.sampled.AudioFormat;
import javax.sound.sampled.AudioSystem;
import javax.sound.sampled.Control;
import javax.sound.sampled.LineEvent;
import javax.sound.sampled.LineListener;
import javax.sound.sampled.LineUnavailableException;
import javax.sound.sampled.TargetDataLine;

/**
 * The microphone as a TargetDataLine, recorded by an iOS input Audio Queue.
 * Gives 16-bit signed PCM (little or big endian), mono or stereo, any rate; iOS converts.
 * Voice chat mods that record through Java Sound use this.
 */
final class IOSTargetLine implements TargetDataLine {
    private static final AudioFormat DEFAULT_FORMAT = new AudioFormat(48000f, 16, 1, true, false);

    private final IOSMixer mixer;
    private final Object lock = new Object();
    // Reads hold the read lock; close takes the write lock, so the native line is never freed under a read
    private final ReentrantReadWriteLock nativeLock = new ReentrantReadWriteLock();
    private final List<LineListener> listeners = new CopyOnWriteArrayList<>();
    private AudioFormat format;
    private final int requestedBufferSize;
    private int bufferSize;
    private volatile long handle;
    private volatile boolean open;
    private volatile boolean running;

    IOSTargetLine(IOSMixer mixer, AudioFormat format, int bufferSize) {
        this.mixer = mixer;
        this.format = complete(format);
        this.requestedBufferSize = bufferSize;
        this.bufferSize = defaultBufferSize(this.format, bufferSize);
    }

    static AudioFormat[] supportedFormats() {
        List<AudioFormat> list = new ArrayList<>();
        int ns = AudioSystem.NOT_SPECIFIED;
        for (int channels = 1; channels <= 2; channels++) {
            list.add(new AudioFormat(AudioFormat.Encoding.PCM_SIGNED, ns, 16, channels, ns, ns, false));
            list.add(new AudioFormat(AudioFormat.Encoding.PCM_SIGNED, ns, 16, channels, ns, ns, true));
        }
        return list.toArray(new AudioFormat[0]);
    }

    static boolean isSupported(AudioFormat f) {
        if (f == null || !AudioFormat.Encoding.PCM_SIGNED.equals(f.getEncoding()) || f.getSampleSizeInBits() != 16) {
            return false;
        }
        int channels = f.getChannels();
        if (channels != 1 && channels != 2) {
            return false;
        }
        if (f.getFrameSize() != AudioSystem.NOT_SPECIFIED && f.getFrameSize() != 2 * channels) {
            return false;
        }
        float rate = f.getSampleRate();
        return rate == AudioSystem.NOT_SPECIFIED || (rate >= 8000 && rate <= 96000);
    }

    private static AudioFormat complete(AudioFormat f) {
        if (f == null || !isSupported(f)) {
            return DEFAULT_FORMAT;
        }
        float rate = f.getSampleRate() == AudioSystem.NOT_SPECIFIED ? 48000f : f.getSampleRate();
        return new AudioFormat(AudioFormat.Encoding.PCM_SIGNED, rate, 16, f.getChannels(),
                2 * f.getChannels(), rate, f.isBigEndian());
    }

    private static int defaultBufferSize(AudioFormat f, int requested) {
        int frameSize = f.getFrameSize();
        int frames = requested > 0 ? requested / frameSize : (int) (f.getSampleRate() / 2);
        return Math.max(frames, 2048) * frameSize;
    }

    // TargetDataLine

    @Override
    public void open(AudioFormat requested, int requestedSize) throws LineUnavailableException {
        synchronized (lock) {
            if (open) {
                return;
            }
            if (requested != null && !isSupported(requested)) {
                throw new IllegalArgumentException("Unsupported format: " + requested);
            }
            format = complete(requested == null ? format : requested);
            bufferSize = defaultBufferSize(format, requestedSize > 0 ? requestedSize : requestedBufferSize);
            if (!IOSAudio.isReady()) {
                throw new LineUnavailableException("iOS audio is not ready");
            }
            long h = IOSAudio.nMicOpen(format.getSampleRate(), format.getChannels(), bufferSize);
            if (h == 0) {
                throw new LineUnavailableException("iOS could not open the microphone (is it allowed for Crystall?)");
            }
            handle = h;
            open = true;
            mixer.targetLineOpened(this);
        }
        fire(LineEvent.Type.OPEN);
    }

    @Override
    public void open(AudioFormat requested) throws LineUnavailableException {
        open(requested, AudioSystem.NOT_SPECIFIED);
    }

    @Override
    public void open() throws LineUnavailableException {
        open(format, AudioSystem.NOT_SPECIFIED);
    }

    @Override
    public int read(byte[] b, int off, int len) {
        if (b == null) {
            throw new NullPointerException();
        }
        if (off < 0 || len < 0 || off + len > b.length) {
            throw new ArrayIndexOutOfBoundsException();
        }
        int frameSize = format.getFrameSize();
        if (len % frameSize != 0) {
            throw new IllegalArgumentException("Length is not a whole number of frames: " + len);
        }
        int got;
        nativeLock.readLock().lock();
        try {
            long h = handle;
            if (!open || h == 0 || len == 0) {
                return 0;
            }
            got = IOSAudio.nMicRead(h, b, off, len);
        } finally {
            nativeLock.readLock().unlock();
        }
        if (format.isBigEndian()) {
            for (int i = off; i + 1 < off + got; i += 2) {
                byte t = b[i];
                b[i] = b[i + 1];
                b[i + 1] = t;
            }
        }
        return got;
    }

    @Override
    public void drain() {
        // Nothing to wait for: recorded sound is already in the buffer
    }

    @Override
    public void flush() {
        long h = handle;
        if (open && h != 0) {
            IOSAudio.nMicFlush(h);
        }
    }

    @Override
    public void start() {
        boolean started = false;
        synchronized (lock) {
            long h = handle;
            if (open && h != 0 && !running) {
                running = IOSAudio.nMicStart(h);
                started = running;
            }
        }
        if (started) {
            fire(LineEvent.Type.START);
        }
    }

    @Override
    public void stop() {
        boolean stopped = false;
        synchronized (lock) {
            long h = handle;
            if (open && h != 0 && running) {
                IOSAudio.nMicStop(h);
                running = false;
                stopped = true;
            }
        }
        if (stopped) {
            fire(LineEvent.Type.STOP);
        }
    }

    @Override
    public boolean isRunning() {
        return running;
    }

    @Override
    public boolean isActive() {
        return running;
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
        if (!open || h == 0) {
            return 0;
        }
        int frameSize = format.getFrameSize();
        int available = Math.min(IOSAudio.nMicAvailable(h), bufferSize);
        return available - available % frameSize;
    }

    @Override
    public int getFramePosition() {
        return (int) getLongFramePosition();
    }

    @Override
    public long getLongFramePosition() {
        long h = handle;
        return open && h != 0 ? IOSAudio.nMicFramePosition(h) : 0;
    }

    @Override
    public long getMicrosecondPosition() {
        return (long) (getLongFramePosition() * 1_000_000.0 / format.getFrameRate());
    }

    @Override
    public float getLevel() {
        return AudioSystem.NOT_SPECIFIED;
    }

    @Override
    public javax.sound.sampled.Line.Info getLineInfo() {
        return mixer.targetInfo();
    }

    @Override
    public void close() {
        long h;
        synchronized (lock) {
            if (!open) {
                return;
            }
            h = handle;
            handle = 0;
            open = false;
            running = false;
            mixer.targetLineClosed(this);
        }
        if (h != 0) {
            // Wake a read waiting for sound, then wait until no read is inside
            IOSAudio.nMicStop(h);
            nativeLock.writeLock().lock();
            try {
                IOSAudio.nMicClose(h);
            } finally {
                nativeLock.writeLock().unlock();
            }
        }
        fire(LineEvent.Type.CLOSE);
    }

    @Override
    public boolean isOpen() {
        return open;
    }

    @Override
    public Control[] getControls() {
        return new Control[0];
    }

    @Override
    public boolean isControlSupported(Control.Type type) {
        return false;
    }

    @Override
    public Control getControl(Control.Type type) {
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
        if (listeners.isEmpty()) {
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
}
