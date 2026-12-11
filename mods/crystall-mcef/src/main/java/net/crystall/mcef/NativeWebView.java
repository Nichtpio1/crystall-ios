package net.crystall.mcef;

import java.nio.ByteBuffer;

/** The iOS side: libCrystallWebView.dylib in Crystall.app/Frameworks (Natives/web/CrystallWebView.m). */
final class NativeWebView {
    static final Throwable LOAD_ERROR;

    static {
        Throwable error = null;
        try {
            System.loadLibrary("CrystallWebView");
        } catch (Throwable t) {
            error = t;
        }
        LOAD_ERROR = error;
    }

    private NativeWebView() {
    }

    static native long nCreate(String url, int width, int height, boolean transparent);

    static native void nClose(long handle);

    static native void nResize(long handle, int width, int height);

    static native void nLoadURL(long handle, String url);

    static native void nExecuteJavaScript(long handle, String code);

    static native void nEvaluate(long handle, int requestId, String code);

    /** 0 back, 1 forward, 2 reload, 3 reload without cache, 4 stop */
    static native void nNavigate(long handle, int action);

    static native void nSetZoom(long handle, double factor);

    static native void nSetFrameRate(long handle, int fps);

    /** type 0 move, 1 press, 2 release; GLFW button numbers and modifier bits */
    static native void nMouse(long handle, int type, int x, int y, int button, int mods, int clicks);

    static native void nScroll(long handle, int x, int y, double dx, double dy);

    /** type 0 down, 1 up; DOM key, code and legacy keyCode */
    static native void nKey(long handle, int type, String key, String code, int keyCode, int mods);

    static native void nText(long handle, String text);

    static native void nFocus(long handle, boolean focused);

    static native void nFind(long handle, String text, boolean forward, boolean matchCase);

    static native void nStartDownload(long handle, String url);

    /** An empty path cancels the download. */
    static native void nContinueDownload(long handle, int downloadId, String path);

    static native String nPollEvent(long handle);

    /** Returns the new frame number, lastSerial if nothing changed, or -2 if dst is too small (size gets width, height). */
    static native int nCopyFrame(long handle, ByteBuffer dst, int lastSerial, int[] size);
}
