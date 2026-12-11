package net.crystall.mcef;

import com.mojang.blaze3d.systems.RenderSystem;
import com.mojang.blaze3d.textures.GpuTexture;
import com.mojang.blaze3d.textures.GpuTextureView;
import com.mojang.blaze3d.textures.TextureFormat;
import java.awt.Component;
import java.awt.Point;
import java.awt.event.InputEvent;
import java.awt.event.MouseEvent;
import java.awt.event.MouseWheelEvent;
import java.awt.image.BufferedImage;
import java.lang.reflect.Field;
import java.nio.ByteBuffer;
import java.nio.file.Path;
import java.util.Date;
import java.util.HashMap;
import java.util.Map;
import java.util.Vector;
import java.util.concurrent.CompletableFuture;
import java.util.function.Consumer;
import net.dimaskama.mcef.api.MCEFBrowser;
import net.fabricmc.loader.api.FabricLoader;
import net.minecraft.client.gui.Click;
import net.minecraft.client.gui.cursor.Cursor;
import net.minecraft.client.gui.cursor.StandardCursors;
import net.minecraft.client.input.CharInput;
import net.minecraft.client.input.KeyInput;
import net.minecraft.client.texture.NativeImage;
import org.cef.CefClient;
import org.cef.CefSettings;
import org.cef.browser.CefBrowser;
import org.cef.browser.CefDevToolsClient;
import org.cef.browser.CefFrame;
import org.cef.browser.CefRequestContext;
import org.cef.callback.CefBeforeDownloadCallback;
import org.cef.callback.CefDownloadItem;
import org.cef.callback.CefDownloadItemCallback;
import org.cef.callback.CefPdfPrintCallback;
import org.cef.callback.CefRunFileDialogCallback;
import org.cef.callback.CefStringVisitor;
import org.cef.handler.CefDialogHandler;
import org.cef.handler.CefLoadHandler;
import org.cef.handler.CefRenderHandler;
import org.cef.handler.CefWindowHandler;
import org.cef.misc.CefPdfPrintSettings;
import org.cef.network.CefRequest;

/**
 * One iOS web view, offered both as an MCEFBrowser and as JCEF's CefBrowser. Events from the page are
 * handed to the CefClient's handlers on the game thread, like JCEF does.
 */
final class CrystallBrowser implements MCEFBrowser, CefBrowser {
    private static final String SEP = "\u001f";

    private final long handle;
    private final CefClient client = CefClientFactory.create();
    private final Frame frame = new Frame();
    private final Map<Integer, Download> downloads = new HashMap<>();
    private final Map<Integer, Consumer<String>> evaluations = new HashMap<>();
    private int nextEvaluation;

    private volatile boolean closed;
    private String url;
    private boolean loading, canGoBack, canGoForward;
    private Cursor cursor = StandardCursors.ARROW;
    private int width = 1280, height = 720;
    private double zoomLevel;
    private int frameRate = 30;

    private ByteBuffer pixels;
    private final int[] frameSize = new int[2];
    private int frameSerial;
    private GpuTexture texture;
    private GpuTextureView textureView;

    // Read by mods through reflection (MCEF keeps the AWT component it sends events from here)
    @SuppressWarnings("unused")
    private Component component;

    CrystallBrowser(String url, boolean transparent) {
        this.url = url == null || url.isEmpty() ? "about:blank" : url;
        this.handle = NativeWebView.nCreate(this.url, width, height, transparent);
    }

    // ---------------------------------------------------------------- events

    void pollEvents() {
        if (closed) return;
        String line;
        int budget = 200;
        while (budget-- > 0 && !closed && (line = NativeWebView.nPollEvent(handle)) != null) {
            try {
                handleEvent(line.split(SEP, -1));
            } catch (Throwable t) {
                CrystallMCEF.LOGGER.warn("A browser handler failed on {}", line.split(SEP, 2)[0], t);
            }
        }
    }

    private void handleEvent(String[] e) {
        switch (e[0]) {
            case "address" -> {
                url = e[1];
                client.onAddressChange(this, frame, url);
            }
            case "title" -> client.onTitleChange(this, e[1]);
            case "loading" -> {
                loading = "1".equals(e[1]);
                canGoBack = "1".equals(e[2]);
                canGoForward = "1".equals(e[3]);
                client.onLoadingStateChange(this, loading, canGoBack, canGoForward);
            }
            case "loadstart" -> client.onLoadStart(this, frame, CefRequest.TransitionType.TT_EXPLICIT);
            case "loadend" -> client.onLoadEnd(this, frame, parseInt(e[1], 200));
            case "loaderror" -> client.onLoadError(this, frame, errorCode(parseInt(e[1], 0)), e[2], e[3]);
            case "popup" -> {
                String target = e[1];
                if (!target.isEmpty() && !client.onBeforePopup(this, frame, target, "_blank")) {
                    loadURL(target); // nobody opened a window for it: show it here, like a phone browser
                }
            }
            case "download" -> beginDownload(parseInt(e[1], 0), e[2], e[3], e[4], parseLong(e[5]));
            case "downloaddone" -> {
                Download download = downloads.remove(parseInt(e[1], 0));
                if (download != null) {
                    download.inProgress = false;
                    download.complete = "1".equals(e[2]);
                    download.canceled = !download.complete;
                    download.endTime = new Date();
                    if (download.complete) download.received = Math.max(download.total, 0);
                    client.onDownloadUpdated(this, download, download);
                }
            }
            case "cursor" -> cursor = cursorFor(e[1]);
            case "console" -> client.onConsoleMessage(this, CefSettings.LogSeverity.LOGSEVERITY_INFO, e[1], url, 0);
            case "eval" -> {
                Consumer<String> callback = evaluations.remove(parseInt(e[1], -1));
                if (callback != null) callback.accept(e[2]);
            }
            default -> {
            }
        }
    }

    private void beginDownload(int id, String downloadUrl, String name, String mime, long total) {
        Download download = new Download(id, downloadUrl, name, mime, total);
        downloads.put(id, download);
        boolean handled = client.onBeforeDownload(this, download, name, download);
        if (!handled && !download.decided) {
            download.Continue("", false); // like CEF: unhandled downloads still go to the default folder
        }
        if (download.inProgress) client.onDownloadUpdated(this, download, download);
    }

    private void evaluate(String code, Consumer<String> callback) {
        if (closed) return;
        int id = ++nextEvaluation;
        evaluations.put(id, callback);
        NativeWebView.nEvaluate(handle, id, code);
    }

    // ---------------------------------------------------------------- MCEFBrowser

    @Override
    public void resize(int width, int height) {
        if (closed || width <= 0 || height <= 0 || (width == this.width && height == this.height)) return;
        this.width = width;
        this.height = height;
        NativeWebView.nResize(handle, width, height);
    }

    @Override
    public void setFocus(boolean focused) {
        if (!closed) NativeWebView.nFocus(handle, focused);
    }

    @Override
    public void onMouseClicked(Click click, boolean doubled) {
        if (!closed) NativeWebView.nMouse(handle, 1, (int) click.x(), (int) click.y(), click.button(), click.modifiers(), doubled ? 2 : 1);
    }

    @Override
    public void onMouseReleased(Click click) {
        if (!closed) NativeWebView.nMouse(handle, 2, (int) click.x(), (int) click.y(), click.button(), click.modifiers(), 1);
    }

    @Override
    public void onMouseScrolled(int x, int y, double amount) {
        // Minecraft: positive is up. Pages: positive scrolls down. MCEF sends 100 units a step.
        if (!closed && amount != 0) NativeWebView.nScroll(handle, x, y, 0, -Math.signum(amount) * 100);
    }

    @Override
    public void onMouseMoved(int x, int y) {
        if (!closed) NativeWebView.nMouse(handle, 0, x, y, 0, 0, 0);
    }

    @Override
    public void onKeyPressed(KeyInput input) {
        sendKey(0, input);
    }

    @Override
    public void onKeyReleased(KeyInput input) {
        sendKey(1, input);
    }

    private void sendKey(int type, KeyInput input) {
        if (closed) return;
        KeyNames.Key key = KeyNames.of(input.key(), input.modifiers());
        NativeWebView.nKey(handle, type, key.key(), key.code(), key.keyCode(), input.modifiers());
    }

    @Override
    public void onCharTyped(CharInput input) {
        if (closed || (input.modifiers() & 0b1010) != 0) return; // ctrl / cmd shortcuts come as keys
        int codepoint = input.codepoint();
        if (codepoint < 32 || codepoint == 127) return;
        NativeWebView.nText(handle, new String(Character.toChars(codepoint)));
    }

    @Override
    public GpuTexture getTexture() {
        updateTexture();
        return texture;
    }

    @Override
    public GpuTextureView getTextureView() {
        updateTexture();
        return textureView;
    }

    private void updateTexture() {
        if (closed) return;
        pollEvents();
        int serial = NativeWebView.nCopyFrame(handle, pixels, frameSerial, frameSize);
        if (serial == -2) {
            pixels = ByteBuffer.allocateDirect(frameSize[0] * frameSize[1] * 4);
            serial = NativeWebView.nCopyFrame(handle, pixels, frameSerial, frameSize);
        }
        if (serial < 0 || serial == frameSerial) {
            if (texture == null) ensureTexture(width, height, true);
            return;
        }
        frameSerial = serial;
        int w = frameSize[0], h = frameSize[1];
        ensureTexture(w, h, false);
        pixels.clear().limit(w * h * 4);
        RenderSystem.getDevice().createCommandEncoder()
                .writeToTexture(texture, pixels, NativeImage.Format.RGBA, 0, 0, 0, 0, w, h);
    }

    private void ensureTexture(int w, int h, boolean clear) {
        if (texture != null && !texture.isClosed() && texture.getWidth(0) == w && texture.getHeight(0) == h) return;
        releaseTexture();
        var device = RenderSystem.getDevice();
        texture = device.createTexture("crystall_web_view", GpuTexture.USAGE_TEXTURE_BINDING | GpuTexture.USAGE_COPY_DST,
                TextureFormat.RGBA8, w, h, 1, 1);
        textureView = device.createTextureView(texture);
        if (clear) {
            ByteBuffer blank = ByteBuffer.allocateDirect(w * h * 4);
            device.createCommandEncoder().writeToTexture(texture, blank, NativeImage.Format.RGBA, 0, 0, 0, 0, w, h);
        }
    }

    private void releaseTexture() {
        if (textureView != null) textureView.close();
        if (texture != null) texture.close();
        textureView = null;
        texture = null;
    }

    @Override
    public Cursor getCursorType() {
        return cursor;
    }

    @Override
    public void close() {
        if (closed) return;
        closed = true;
        CrystallMCEF.BROWSERS.remove(this);
        for (Download download : downloads.values()) download.canceled = true;
        downloads.clear();
        NativeWebView.nClose(handle);
        if (RenderSystem.isOnRenderThread()) releaseTexture();
        else RenderSystem.queueFencedTask(this::releaseTexture);
    }

    @Override
    public CefBrowser getCefBrowser() {
        return this;
    }

    // Called by mods through reflection (as on JCEF's off-screen browser)
    @SuppressWarnings("unused")
    private void sendMouseEvent(MouseEvent event) {
        if (closed) return;
        int button = switch (event.getButton()) {
            case MouseEvent.BUTTON3 -> 1;
            case MouseEvent.BUTTON2 -> 2;
            default -> 0;
        };
        int mods = awtModifiers(event.getModifiersEx());
        switch (event.getID()) {
            case MouseEvent.MOUSE_PRESSED -> NativeWebView.nMouse(handle, 1, event.getX(), event.getY(), button, mods, Math.max(1, event.getClickCount()));
            case MouseEvent.MOUSE_RELEASED -> NativeWebView.nMouse(handle, 2, event.getX(), event.getY(), button, mods, 1);
            case MouseEvent.MOUSE_MOVED, MouseEvent.MOUSE_DRAGGED -> NativeWebView.nMouse(handle, 0, event.getX(), event.getY(), 0, mods, 0);
            default -> {
            }
        }
    }

    @SuppressWarnings("unused")
    private void sendMouseWheelEvent(MouseWheelEvent event) {
        // JCEF (and the mods written for it) send a positive rotation for "up"
        if (!closed && event.getWheelRotation() != 0) {
            NativeWebView.nScroll(handle, event.getX(), event.getY(), 0, -event.getWheelRotation() * Math.max(1, event.getScrollAmount()));
        }
    }

    private static int awtModifiers(int ex) {
        int mods = 0;
        if ((ex & InputEvent.SHIFT_DOWN_MASK) != 0) mods |= 1;
        if ((ex & InputEvent.CTRL_DOWN_MASK) != 0) mods |= 2;
        if ((ex & InputEvent.ALT_DOWN_MASK) != 0) mods |= 4;
        if ((ex & InputEvent.META_DOWN_MASK) != 0) mods |= 8;
        return mods;
    }

    // ---------------------------------------------------------------- CefBrowser

    @Override
    public void createImmediately() {
    }

    @Override
    public Component getUIComponent() {
        return null;
    }

    @Override
    public CefClient getClient() {
        return client;
    }

    @Override
    public CefRenderHandler getRenderHandler() {
        return null;
    }

    @Override
    public CefRequestContext getRequestContext() {
        return null;
    }

    @Override
    public CefWindowHandler getWindowHandler() {
        return null;
    }

    @Override
    public boolean canGoBack() {
        return canGoBack;
    }

    @Override
    public void goBack() {
        if (!closed) NativeWebView.nNavigate(handle, 0);
    }

    @Override
    public boolean canGoForward() {
        return canGoForward;
    }

    @Override
    public void goForward() {
        if (!closed) NativeWebView.nNavigate(handle, 1);
    }

    @Override
    public boolean isLoading() {
        return loading;
    }

    @Override
    public void reload() {
        if (!closed) NativeWebView.nNavigate(handle, 2);
    }

    @Override
    public void reloadIgnoreCache() {
        if (!closed) NativeWebView.nNavigate(handle, 3);
    }

    @Override
    public void stopLoad() {
        if (!closed) NativeWebView.nNavigate(handle, 4);
    }

    @Override
    public int getIdentifier() {
        return (int) handle;
    }

    @Override
    public CefFrame getMainFrame() {
        return frame;
    }

    @Override
    public CefFrame getFocusedFrame() {
        return frame;
    }

    @Override
    public CefFrame getFrameByIdentifier(String identifier) {
        return frame;
    }

    @Override
    public CefFrame getFrameByName(String name) {
        return frame;
    }

    @Override
    public Vector<String> getFrameIdentifiers() {
        Vector<String> ids = new Vector<>();
        ids.add(frame.getIdentifier());
        return ids;
    }

    @Override
    public Vector<String> getFrameNames() {
        Vector<String> names = new Vector<>();
        names.add("");
        return names;
    }

    @Override
    public int getFrameCount() {
        return 1;
    }

    @Override
    public boolean isPopup() {
        return false;
    }

    @Override
    public boolean hasDocument() {
        return true;
    }

    @Override
    public void viewSource() {
    }

    @Override
    public void getSource(CefStringVisitor visitor) {
        evaluate("document.documentElement.outerHTML", visitor::visit);
    }

    @Override
    public void getText(CefStringVisitor visitor) {
        evaluate("document.body ? document.body.innerText : ''", visitor::visit);
    }

    @Override
    public void loadRequest(CefRequest request) {
        if (request != null) loadURL(request.getURL());
    }

    @Override
    public void loadURL(String url) {
        if (!closed && url != null && !url.isEmpty()) NativeWebView.nLoadURL(handle, url);
    }

    @Override
    public void executeJavaScript(String code, String scriptUrl, int line) {
        if (!closed && code != null) NativeWebView.nExecuteJavaScript(handle, code);
    }

    @Override
    public String getURL() {
        return url;
    }

    @Override
    public void close(boolean force) {
        close();
    }

    @Override
    public void setCloseAllowed() {
    }

    @Override
    public boolean doClose() {
        return false;
    }

    @Override
    public void onBeforeClose() {
    }

    @Override
    public void setWindowVisibility(boolean visible) {
    }

    @Override
    public double getZoomLevel() {
        return zoomLevel;
    }

    @Override
    public void setZoomLevel(double level) {
        zoomLevel = level;
        if (!closed) NativeWebView.nSetZoom(handle, Math.pow(1.2, level)); // Chromium: each level is 20 %
    }

    @Override
    public void runFileDialog(CefDialogHandler.FileDialogMode mode, String title, String defaultFilePath,
                              Vector<String> acceptFilters, int selectedAcceptFilter, CefRunFileDialogCallback callback) {
        if (callback != null) callback.onFileDialogDismissed(new Vector<>());
    }

    @Override
    public void startDownload(String url) {
        if (!closed && url != null) NativeWebView.nStartDownload(handle, url);
    }

    @Override
    public void print() {
    }

    @Override
    public void printToPDF(String path, CefPdfPrintSettings settings, CefPdfPrintCallback callback) {
        if (callback != null) callback.onPdfPrintFinished(path, false);
    }

    @Override
    public void find(String searchText, boolean forward, boolean matchCase, boolean findNext) {
        if (!closed) NativeWebView.nFind(handle, searchText == null ? "" : searchText, forward, matchCase);
    }

    @Override
    public void stopFinding(boolean clearSelection) {
        if (!closed && clearSelection) NativeWebView.nFind(handle, "", true, false);
    }

    @Override
    public void openDevTools() {
    }

    @Override
    public void openDevTools(Point inspectAt) {
    }

    @Override
    public void closeDevTools() {
    }

    @Override
    public CefDevToolsClient getDevToolsClient() {
        return null;
    }

    @Override
    public void replaceMisspelling(String word) {
    }

    @Override
    public CompletableFuture<BufferedImage> createScreenshot(boolean nativeResolution) {
        return CompletableFuture.failedFuture(new UnsupportedOperationException("Not available on iOS"));
    }

    @Override
    public void setWindowlessFrameRate(int frameRate) {
        this.frameRate = Math.max(1, Math.min(60, frameRate));
        if (!closed) NativeWebView.nSetFrameRate(handle, this.frameRate);
    }

    @Override
    public CompletableFuture<Integer> getWindowlessFrameRate() {
        return CompletableFuture.completedFuture(frameRate);
    }

    // ---------------------------------------------------------------- helpers

    private static Cursor cursorFor(String css) {
        return switch (css) {
            case "pointer" -> StandardCursors.POINTING_HAND;
            case "text", "vertical-text" -> StandardCursors.IBEAM;
            case "crosshair", "cell" -> StandardCursors.CROSSHAIR;
            case "ns-resize", "n-resize", "s-resize", "row-resize" -> StandardCursors.RESIZE_NS;
            case "ew-resize", "e-resize", "w-resize", "col-resize" -> StandardCursors.RESIZE_EW;
            case "move", "all-scroll", "grab", "grabbing" -> StandardCursors.RESIZE_ALL;
            case "not-allowed", "no-drop" -> StandardCursors.NOT_ALLOWED;
            default -> StandardCursors.ARROW;
        };
    }

    private static CefLoadHandler.ErrorCode errorCode(int nsUrlError) {
        return switch (nsUrlError) {
            case -999 -> CefLoadHandler.ErrorCode.ERR_ABORTED;
            case -1001 -> CefLoadHandler.ErrorCode.ERR_TIMED_OUT;
            case -1003, -1006 -> CefLoadHandler.ErrorCode.ERR_NAME_NOT_RESOLVED;
            case -1004 -> CefLoadHandler.ErrorCode.ERR_CONNECTION_REFUSED;
            case -1009, -1020 -> CefLoadHandler.ErrorCode.ERR_INTERNET_DISCONNECTED;
            default -> CefLoadHandler.ErrorCode.ERR_FAILED;
        };
    }

    private static int parseInt(String s, int fallback) {
        try {
            return Integer.parseInt(s.trim());
        } catch (RuntimeException e) {
            return fallback;
        }
    }

    private static long parseLong(String s) {
        try {
            return Long.parseLong(s.trim());
        } catch (RuntimeException e) {
            return -1;
        }
    }

    private final class Frame implements CefFrame {
        @Override
        public void dispose() {
        }

        @Override
        public String getIdentifier() {
            return "main";
        }

        @Override
        public String getURL() {
            return url;
        }

        @Override
        public String getName() {
            return "";
        }

        @Override
        public boolean isMain() {
            return true;
        }

        @Override
        public boolean isValid() {
            return !closed;
        }

        @Override
        public boolean isFocused() {
            return true;
        }

        @Override
        public CefFrame getParent() {
            return null;
        }

        @Override
        public void executeJavaScript(String code, String scriptUrl, int line) {
            CrystallBrowser.this.executeJavaScript(code, scriptUrl, line);
        }

        // Edit commands go through the page helper's shortcut handling (it also reaches the iOS pasteboard)
        private void shortcut(String key, int mods) {
            if (closed) return;
            String code = "Key" + key.toUpperCase();
            NativeWebView.nKey(handle, 0, key, code, key.toUpperCase().charAt(0), mods);
            NativeWebView.nKey(handle, 1, key, code, key.toUpperCase().charAt(0), mods);
        }

        @Override
        public void undo() {
            shortcut("z", 8);
        }

        @Override
        public void redo() {
            shortcut("z", 9);
        }

        @Override
        public void cut() {
            shortcut("x", 8);
        }

        @Override
        public void copy() {
            shortcut("c", 8);
        }

        @Override
        public void paste() {
            shortcut("v", 8);
        }

        @Override
        public void selectAll() {
            shortcut("a", 8);
        }
    }

    private final class Download implements CefDownloadItem, CefBeforeDownloadCallback, CefDownloadItemCallback {
        final int id;
        final String downloadUrl, name, mime;
        final long total;
        final Date startTime = new Date();
        Date endTime;
        String fullPath = "";
        long received;
        boolean decided, inProgress, complete, canceled;

        Download(int id, String downloadUrl, String name, String mime, long total) {
            this.id = id;
            this.downloadUrl = downloadUrl;
            this.name = name;
            this.mime = mime;
            this.total = total;
        }

        @Override
        public void Continue(String downloadPath, boolean showDialog) {
            if (decided || closed) return;
            decided = true;
            Path path = downloadPath == null || downloadPath.isBlank()
                    ? FabricLoader.getInstance().getGameDir().resolve("downloads").resolve(name)
                    : Path.of(downloadPath);
            if (path.toString().endsWith("/") || path.toFile().isDirectory()) path = path.resolve(name);
            fullPath = path.toAbsolutePath().toString();
            inProgress = true;
            NativeWebView.nContinueDownload(handle, id, fullPath);
        }

        @Override
        public void cancel() {
            if (closed || !inProgress && decided) return;
            canceled = true;
            inProgress = false;
            if (!decided) {
                decided = true;
                NativeWebView.nContinueDownload(handle, id, "");
            }
        }

        @Override
        public void pause() {
        }

        @Override
        public void resume() {
        }

        @Override
        public boolean isValid() {
            return !closed;
        }

        @Override
        public boolean isInProgress() {
            return inProgress;
        }

        @Override
        public boolean isComplete() {
            return complete;
        }

        @Override
        public boolean isCanceled() {
            return canceled;
        }

        @Override
        public long getCurrentSpeed() {
            return 0;
        }

        @Override
        public int getPercentComplete() {
            return complete ? 100 : -1;
        }

        @Override
        public long getTotalBytes() {
            return total;
        }

        @Override
        public long getReceivedBytes() {
            return received;
        }

        @Override
        public Date getStartTime() {
            return startTime;
        }

        @Override
        public Date getEndTime() {
            return endTime;
        }

        @Override
        public String getFullPath() {
            return fullPath;
        }

        @Override
        public int getId() {
            return id;
        }

        @Override
        public String getURL() {
            return downloadUrl;
        }

        @Override
        public String getSuggestedFileName() {
            return name;
        }

        @Override
        public String getContentDisposition() {
            return "";
        }

        @Override
        public String getMimeType() {
            return mime;
        }
    }

    /** JCEF's CefClient has a native constructor; its handler list and dispatch methods are plain Java. */
    private static final class CefClientFactory {
        static CefClient create() {
            try {
                Field field = sun.misc.Unsafe.class.getDeclaredField("theUnsafe");
                field.setAccessible(true);
                sun.misc.Unsafe unsafe = (sun.misc.Unsafe) field.get(null);
                return (CefClient) unsafe.allocateInstance(CefClient.class);
            } catch (ReflectiveOperationException e) {
                throw new IllegalStateException("Cannot create a CefClient", e);
            }
        }
    }
}
