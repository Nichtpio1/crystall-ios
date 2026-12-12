package org.crystall.sound;

import java.util.ArrayList;
import java.util.List;
import javax.sound.sampled.AudioFormat;
import javax.sound.sampled.AudioSystem;
import javax.sound.sampled.Control;
import javax.sound.sampled.DataLine;
import javax.sound.sampled.Line;
import javax.sound.sampled.LineListener;
import javax.sound.sampled.LineUnavailableException;
import javax.sound.sampled.Mixer;
import javax.sound.sampled.SourceDataLine;
import javax.sound.sampled.TargetDataLine;

/** The one iOS mixer. It hands out any number of SourceDataLines (iOS mixes them) and microphone TargetDataLines. */
final class IOSMixer implements Mixer {
    private static final Mixer.Info INFO = new IOSMixerInfo();
    private static IOSMixer instance;

    private final AudioFormat[] formats = IOSSourceLine.supportedFormats();
    private final DataLine.Info sourceInfo = new DataLine.Info(SourceDataLine.class, formats,
            AudioSystem.NOT_SPECIFIED, AudioSystem.NOT_SPECIFIED);
    private final DataLine.Info targetInfo = new DataLine.Info(TargetDataLine.class, IOSTargetLine.supportedFormats(),
            AudioSystem.NOT_SPECIFIED, AudioSystem.NOT_SPECIFIED);
    private final List<IOSSourceLine> openLines = new ArrayList<>();
    private final List<IOSTargetLine> openTargetLines = new ArrayList<>();
    private boolean open;

    private IOSMixer() {
    }

    static synchronized IOSMixer get() {
        if (instance == null) {
            instance = new IOSMixer();
        }
        return instance;
    }

    DataLine.Info sourceInfo() {
        return sourceInfo;
    }

    void lineOpened(IOSSourceLine line) {
        synchronized (openLines) {
            openLines.add(line);
        }
    }

    void lineClosed(IOSSourceLine line) {
        synchronized (openLines) {
            openLines.remove(line);
        }
    }

    DataLine.Info targetInfo() {
        return targetInfo;
    }

    void targetLineOpened(IOSTargetLine line) {
        synchronized (openTargetLines) {
            openTargetLines.add(line);
        }
    }

    void targetLineClosed(IOSTargetLine line) {
        synchronized (openTargetLines) {
            openTargetLines.remove(line);
        }
    }

    @Override
    public Mixer.Info getMixerInfo() {
        return INFO;
    }

    @Override
    public Line.Info[] getSourceLineInfo() {
        return new Line.Info[]{sourceInfo};
    }

    @Override
    public Line.Info[] getTargetLineInfo() {
        return new Line.Info[]{targetInfo};
    }

    @Override
    public Line.Info[] getSourceLineInfo(Line.Info info) {
        return info != null && info.matches(sourceInfo) ? new Line.Info[]{sourceInfo} : new Line.Info[0];
    }

    @Override
    public Line.Info[] getTargetLineInfo(Line.Info info) {
        return info != null && info.matches(targetInfo) ? new Line.Info[]{targetInfo} : new Line.Info[0];
    }

    @Override
    public boolean isLineSupported(Line.Info info) {
        return info != null && (info.matches(sourceInfo) || info.matches(targetInfo));
    }

    @Override
    public Line getLine(Line.Info info) throws LineUnavailableException {
        if (!isLineSupported(info)) {
            throw new IllegalArgumentException("Line not supported: " + info);
        }
        if (info.matches(targetInfo) && !info.matches(sourceInfo)) {
            AudioFormat format = null;
            int bufferSize = AudioSystem.NOT_SPECIFIED;
            if (info instanceof DataLine.Info) {
                for (AudioFormat f : ((DataLine.Info) info).getFormats()) {
                    if (IOSTargetLine.isSupported(f)) {
                        format = f;
                        break;
                    }
                }
                bufferSize = ((DataLine.Info) info).getMaxBufferSize();
            }
            return new IOSTargetLine(this, format, bufferSize);
        }
        AudioFormat format = null;
        int bufferSize = AudioSystem.NOT_SPECIFIED;
        if (info instanceof DataLine.Info) {
            DataLine.Info dataInfo = (DataLine.Info) info;
            for (AudioFormat f : dataInfo.getFormats()) {
                if (IOSSourceLine.isSupported(f)) {
                    format = f;
                    break;
                }
            }
            bufferSize = dataInfo.getMaxBufferSize();
        }
        return new IOSSourceLine(this, format, bufferSize);
    }

    @Override
    public int getMaxLines(Line.Info info) {
        // As many as the app wants; iOS mixes them
        return isLineSupported(info) ? AudioSystem.NOT_SPECIFIED : 0;
    }

    @Override
    public Line[] getSourceLines() {
        synchronized (openLines) {
            return openLines.toArray(new Line[0]);
        }
    }

    @Override
    public Line[] getTargetLines() {
        synchronized (openTargetLines) {
            return openTargetLines.toArray(new Line[0]);
        }
    }

    @Override
    public void synchronize(Line[] lines, boolean maintainSync) {
        throw new IllegalArgumentException("Synchronizing lines is not supported");
    }

    @Override
    public void unsynchronize(Line[] lines) {
        throw new IllegalArgumentException("Synchronizing lines is not supported");
    }

    @Override
    public boolean isSynchronizationSupported(Line[] lines, boolean maintainSync) {
        return false;
    }

    // The mixer as a Line

    @Override
    public Line.Info getLineInfo() {
        return new Line.Info(Mixer.class);
    }

    @Override
    public synchronized void open() {
        open = true;
    }

    @Override
    public synchronized void close() {
        open = false;
    }

    @Override
    public synchronized boolean isOpen() {
        return open;
    }

    @Override
    public Control[] getControls() {
        return new Control[0];
    }

    @Override
    public boolean isControlSupported(Control.Type control) {
        return false;
    }

    @Override
    public Control getControl(Control.Type control) {
        throw new IllegalArgumentException("Unsupported control type: " + control);
    }

    @Override
    public void addLineListener(LineListener listener) {
    }

    @Override
    public void removeLineListener(LineListener listener) {
    }

    private static final class IOSMixerInfo extends Mixer.Info {
        IOSMixerInfo() {
            super("Crystall iOS Audio", "Crystall", "Java Sound through iOS Audio Queues (speaker and microphone)", "1.0");
        }
    }
}
