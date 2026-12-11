// Web views for the stand-in MCEF mod (net.crystall.mcef): Chromium cannot run on iOS, so mods
// that embed a browser get a real WKWebView instead. Each web view lives hidden behind the game,
// its picture is copied into a pixel buffer that the mod uploads as a Minecraft texture, and mouse
// and keyboard input reach the page through a small helper script.
//
// Threads: every WebKit call happens on the main thread; the game calls in from its own thread,
// so calls are queued with dispatch_async. Frames and events are handed over under a lock.

#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#include "jni.h"

#define CWV_SEP @"\x1f"

static NSString *const kHelperScript =
    @"(function(){if(window.__crystall)return;"
    "var hover=null,downEl=null,lastCursor='';"
    "function post(m){try{webkit.messageHandlers.crystall.postMessage(m);}catch(e){}}"
    "function at(x,y){return document.elementFromPoint(x,y)||document.body||document.documentElement;}"
    "function mo(x,y,b,bs,m,d){return{bubbles:true,cancelable:true,composed:true,view:window,clientX:x,clientY:y,screenX:x,screenY:y,"
    "button:b,buttons:bs,detail:d||1,shiftKey:!!(m&1),ctrlKey:!!(m&2),altKey:!!(m&4),metaKey:!!(m&8)};}"
    "function fire(el,t,o,p){try{var ev=(p&&window.PointerEvent)?new PointerEvent(t,Object.assign({pointerId:1,pointerType:'mouse',isPrimary:true},o)):new MouseEvent(t,o);return el.dispatchEvent(ev);}catch(e){return true;}}"
    "function editable(el){if(!el)return false;if(el.isContentEditable)return true;var t=(el.tagName||'').toLowerCase();"
    "if(t==='textarea')return !el.readOnly&&!el.disabled;"
    "if(t==='input'){var y=(el.type||'text').toLowerCase();return['text','search','email','url','tel','password','number'].indexOf(y)>=0&&!el.readOnly&&!el.disabled;}return false;}"
    "function textField(el){var t=(el&&el.tagName||'').toLowerCase();return(t==='input'||t==='textarea')&&editable(el);}"
    "function focusable(el){while(el&&el!==document.body&&el!==document.documentElement){if(editable(el)||/^(input|select|textarea|button|a|summary)$/i.test(el.tagName)||el.tabIndex>=0)return el;el=el.parentElement;}return null;}"
    "function cursorOf(el){try{var c=getComputedStyle(el).cursor;if(c&&c!=='auto')return c;"
    "if(el.closest&&el.closest('a[href],button,[role=button],label,select,summary'))return 'pointer';return editable(el)?'text':'default';}catch(e){return 'default';}}"
    "function selected(){var el=document.activeElement;if(textField(el)){try{return el.value.substring(el.selectionStart,el.selectionEnd);}catch(e){}}var s=getSelection();return s?String(s):'';}"
    "function tab(back){var l=[].slice.call(document.querySelectorAll('a[href],button,input,select,textarea,[tabindex]')).filter(function(e){return e.tabIndex>=0&&!e.disabled&&e.offsetParent!==null;});"
    "if(!l.length)return;var i=l.indexOf(document.activeElement);i=back?(i<=0?l.length-1:i-1):(i+1)%l.length;try{l[i].focus();}catch(e){}}"
    "function caret(el,key,ext){if(textField(el)&&(key!=='ArrowUp'&&key!=='ArrowDown'||el.tagName.toLowerCase()==='input')){try{var a=el.selectionStart,b=el.selectionEnd,n=el.value.length,p;"
    "if(key==='ArrowLeft')p=ext?b:(a===b?Math.max(0,a-1):a);else if(key==='ArrowRight')p=ext?b:(a===b?Math.min(n,b+1):b);"
    "else if(key==='Home'||key==='ArrowUp')p=0;else p=n;"
    "if(ext){if(key==='ArrowLeft')el.setSelectionRange(a,Math.max(a,b-1));else if(key==='ArrowRight')el.setSelectionRange(a,Math.min(n,b+1));else if(key==='Home'||key==='ArrowUp')el.setSelectionRange(0,b);else el.setSelectionRange(a,n);}"
    "else el.setSelectionRange(p,p);}catch(e){}return;}"
    "var s=getSelection();if(!s)return;var dir=(key==='ArrowLeft'||key==='ArrowUp'||key==='Home')?'backward':'forward';"
    "var unit=(key==='ArrowUp'||key==='ArrowDown')?'line':(key==='Home'||key==='End')?'lineboundary':'character';try{s.modify(ext?'extend':'move',dir,unit);}catch(e){}}"
    "window.__crystall={"
    "move:function(x,y,bs){var el=at(x,y);if(el!==hover){var o=mo(x,y,0,bs,0);if(hover){fire(hover,'pointerout',o,1);fire(hover,'mouseout',o);}"
    "fire(el,'pointerover',o,1);fire(el,'mouseover',o);hover=el;}"
    "var o2=mo(x,y,0,bs,0);fire(el,'pointermove',o2,1);fire(el,'mousemove',o2);"
    "var c=cursorOf(el);if(c!==lastCursor){lastCursor=c;post({t:'cursor',v:c});}},"
    "down:function(x,y,b,m,n){var el=at(x,y);downEl=el;var bs=b===0?1:b===2?2:4;fire(el,'pointerdown',mo(x,y,b,bs,m,n),1);"
    "var ok=fire(el,'mousedown',mo(x,y,b,bs,m,n));if(!ok||b!==0)return;var f=focusable(el),ae=document.activeElement;"
    "if(f){if(f!==ae){try{f.focus({preventScroll:true});}catch(e){}}"
    "if(f.isContentEditable&&document.caretRangeFromPoint){var r=document.caretRangeFromPoint(x,y);if(r){var s=getSelection();s.removeAllRanges();s.addRange(r);}}}"
    "else{if(ae&&ae!==document.body&&ae.blur){try{ae.blur();}catch(e){}}try{getSelection().removeAllRanges();}catch(e){}}},"
    "up:function(x,y,b,m,n){var el=at(x,y),o=mo(x,y,b,0,m,n);fire(el,'pointerup',o,1);fire(el,'mouseup',o);"
    "if(b===0&&downEl&&(el===downEl||downEl.contains(el)||el.contains(downEl))){fire(el,'click',o);if(n===2)fire(el,'dblclick',o);}"
    "else if(b===2)fire(el,'contextmenu',o);else if(b===1)fire(el,'auxclick',o);downEl=null;},"
    "wheel:function(x,y,dx,dy){var el=at(x,y);var ok=true;try{ok=el.dispatchEvent(new WheelEvent('wheel',{bubbles:true,cancelable:true,composed:true,clientX:x,clientY:y,deltaX:dx,deltaY:dy,deltaMode:0}));}catch(e){}"
    "if(!ok)return;var s=el;while(s&&s!==document.body&&s!==document.documentElement){var cs=getComputedStyle(s);"
    "if((dy&&/(auto|scroll|overlay)/.test(cs.overflowY)&&s.scrollHeight>s.clientHeight+1)||(dx&&/(auto|scroll|overlay)/.test(cs.overflowX)&&s.scrollWidth>s.clientWidth+1))break;s=s.parentElement;}"
    "if(!s||s===document.body||s===document.documentElement)s=document.scrollingElement||document.documentElement;s.scrollBy(dx,dy);},"
    "key:function(t,key,code,kc,m){var el=document.activeElement||document.body;"
    "var o={key:key,code:code,keyCode:kc,which:kc,bubbles:true,cancelable:true,composed:true,shiftKey:!!(m&1),ctrlKey:!!(m&2),altKey:!!(m&4),metaKey:!!(m&8)};"
    "var ok=true;try{ok=el.dispatchEvent(new KeyboardEvent(t,o));}catch(e){}if(t!=='keydown'||!ok)return;"
    "var ed=editable(el);if(m&10){var k=key.toLowerCase();"
    "if(k==='a'){if(textField(el))el.select();else document.execCommand('selectAll');}"
    "else if(k==='c'||k==='x'){post({t:'copy',v:selected()});if(k==='x'&&ed)document.execCommand('delete');}"
    "else if(k==='v'){if(ed)post({t:'paste'});}else if(k==='z')document.execCommand(m&1?'redo':'undo');else if(k==='y')document.execCommand('redo');return;}"
    "if(ed){switch(key){case 'Backspace':document.execCommand('delete');break;case 'Delete':document.execCommand('forwardDelete');break;"
    "case 'Enter':if(el.tagName.toLowerCase()==='input'){if(el.form){if(el.form.requestSubmit)el.form.requestSubmit();else el.form.submit();}}"
    "else document.execCommand(m&1?'insertLineBreak':'insertParagraph');break;"
    "case 'ArrowLeft':case 'ArrowRight':case 'ArrowUp':case 'ArrowDown':case 'Home':case 'End':caret(el,key,m&1);break;"
    "case 'Tab':tab(m&1);break;case 'Escape':try{el.blur();}catch(e){}break;}return;}"
    "var se=document.scrollingElement||document.documentElement,h=window.innerHeight;"
    "switch(key){case 'ArrowDown':se.scrollBy(0,40);break;case 'ArrowUp':se.scrollBy(0,-40);break;case 'ArrowRight':se.scrollBy(40,0);break;case 'ArrowLeft':se.scrollBy(-40,0);break;"
    "case 'PageDown':case ' ':se.scrollBy(0,(m&1?-1:1)*h*0.85);break;case 'PageUp':se.scrollBy(0,-h*0.85);break;"
    "case 'Home':se.scrollTo(0,0);break;case 'End':se.scrollTo(0,se.scrollHeight);break;case 'Tab':tab(m&1);break;"
    "case 'Enter':if(el&&el!==document.body&&el.click)el.click();break;}},"
    "text:function(s){var el=document.activeElement;if(!el)return;var ok=true;"
    "try{ok=el.dispatchEvent(new KeyboardEvent('keypress',{key:s,charCode:s.charCodeAt(0),bubbles:true,cancelable:true,composed:true}));}catch(e){}"
    "if(ok&&editable(el))document.execCommand('insertText',false,s);},"
    "paste:function(s){if(editable(document.activeElement))document.execCommand('insertText',false,s);},"
    "blur:function(){var ae=document.activeElement;if(ae&&ae.blur)try{ae.blur();}catch(e){}}"
    "};})();";

static NSString *CWVJSString(NSString *s) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:@[s ?: @""] options:0 error:nil];
    NSString *array = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    return [array substringWithRange:NSMakeRange(1, array.length - 2)];
}

static UIWindow *CWVHostWindow(void) {
    UIWindow *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) return window;
            if (!fallback && !window.hidden) fallback = window;
        }
    }
    return fallback;
}

@interface CWVBrowser : NSObject <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property(nonatomic) jlong handle;
@property(nonatomic) WKWebView *webView;
@property(nonatomic) CADisplayLink *displayLink;
@property(nonatomic) BOOL transparent;
@property(nonatomic) int pixelWidth, pixelHeight;
@property(nonatomic) CGFloat scale;     // pixels per point (CSS pixel at zoom 1)
@property(nonatomic) BOOL captureBusy, useSnapshotAPI;
@property(nonatomic) CFTimeInterval captureCost;
@property(nonatomic) int frameRate;
@property(nonatomic) BOOL hasPendingMove;
@property(nonatomic) double pendingMoveX, pendingMoveY;
@property(nonatomic) int buttonsDown;
@property(nonatomic) NSInteger lastStatus;
@property(nonatomic) NSMutableDictionary<NSNumber *, id> *downloads; // id -> WKDownload completion handler
@property(nonatomic) NSMutableDictionary<NSValue *, NSNumber *> *downloadIds;
@property(nonatomic) int nextDownloadId;
@end

// Shared state for the game thread
static NSLock *gLock;
static NSMutableDictionary<NSNumber *, CWVBrowser *> *gBrowsers;
static NSMutableDictionary<NSNumber *, NSMutableArray<NSString *> *> *gEvents;
static NSMutableDictionary<NSNumber *, NSMutableData *> *gFrames;      // finished frame, RGBA, top row first
static NSMutableDictionary<NSNumber *, NSValue *> *gFrameInfo;         // {serial, width, height} as CGRect hack
static NSMutableDictionary<NSNumber *, NSNumber *> *gFrameRequested;   // last time the game asked for a frame
static jlong gNextHandle;

static void CWVInitGlobals(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gLock = [NSLock new];
        gBrowsers = [NSMutableDictionary new];
        gEvents = [NSMutableDictionary new];
        gFrames = [NSMutableDictionary new];
        gFrameInfo = [NSMutableDictionary new];
        gFrameRequested = [NSMutableDictionary new];
    });
}

static void CWVPostEvent(jlong handle, NSArray<NSString *> *parts) {
    NSString *line = [parts componentsJoinedByString:CWV_SEP];
    [gLock lock];
    NSMutableArray *queue = gEvents[@(handle)];
    if (queue && queue.count < 2000) [queue addObject:line];
    [gLock unlock];
}

@implementation CWVBrowser

- (void)setUpWithURL:(NSString *)url {
    WKWebViewConfiguration *config = [WKWebViewConfiguration new];
    config.allowsInlineMediaPlayback = YES;
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    config.allowsPictureInPictureMediaPlayback = NO;
    config.preferences.javaScriptCanOpenWindowsAutomatically = YES;
    config.defaultWebpagePreferences.preferredContentMode = WKContentModeDesktop;
    WKUserScript *helper = [[WKUserScript alloc] initWithSource:kHelperScript
        injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES];
    [config.userContentController addUserScript:helper];
    [config.userContentController addScriptMessageHandler:self name:@"crystall"];

    self.webView = [[WKWebView alloc] initWithFrame:[self pointFrame] configuration:config];
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.userInteractionEnabled = NO;
    self.webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.webView.scrollView.showsVerticalScrollIndicator = NO;
    self.webView.scrollView.showsHorizontalScrollIndicator = NO;
    if (self.transparent) {
        self.webView.opaque = NO;
        self.webView.backgroundColor = UIColor.clearColor;
        self.webView.scrollView.backgroundColor = UIColor.clearColor;
    }
    if (@available(iOS 16.4, *)) {
        self.webView.inspectable = YES;
    }
    for (NSString *key in @[@"URL", @"title", @"loading", @"canGoBack", @"canGoForward"]) {
        [self.webView addObserver:self forKeyPath:key options:NSKeyValueObservingOptionNew context:nil];
    }

    // Behind everything else in the window: WebKit keeps drawing it, the player never sees it
    UIWindow *window = CWVHostWindow();
    [window insertSubview:self.webView atIndex:0];

    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    self.displayLink.preferredFramesPerSecond = self.frameRate;
    [self.displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];

    [self loadURL:url];
}

- (CGRect)pointFrame {
    // CSS pixels follow the screen scale (like Safari), more if the page would not fit the window
    UIWindow *window = CWVHostWindow();
    CGSize bounds = window ? window.bounds.size : UIScreen.mainScreen.bounds.size;
    CGFloat scale = UIScreen.mainScreen.scale;
    scale = MAX(scale, self.pixelWidth / MAX(bounds.width, 1));
    scale = MAX(scale, self.pixelHeight / MAX(bounds.height, 1));
    self.scale = MAX(scale, 1);
    return CGRectMake(0, 0, self.pixelWidth / self.scale, self.pixelHeight / self.scale);
}

- (void)resizeToWidth:(int)width height:(int)height {
    self.pixelWidth = MAX(width, 1);
    self.pixelHeight = MAX(height, 1);
    self.webView.frame = [self pointFrame];
}

- (void)loadURL:(NSString *)string {
    NSURL *url = [NSURL URLWithString:string];
    if (!url.scheme) {
        url = [NSURL URLWithString:[@"https://" stringByAppendingString:string]];
    }
    if (!url) return;
    if (url.isFileURL) {
        [self.webView loadFileURL:url allowingReadAccessToURL:url.URLByDeletingLastPathComponent];
    } else {
        [self.webView loadRequest:[NSURLRequest requestWithURL:url]];
    }
}

- (void)callHelper:(NSString *)call {
    [self.webView evaluateJavaScript:[NSString stringWithFormat:@"window.__crystall&&window.__crystall.%@", call] completionHandler:nil];
}

- (void)flushMove {
    if (!self.hasPendingMove) return;
    self.hasPendingMove = NO;
    [self callHelper:[NSString stringWithFormat:@"move(%.1f,%.1f,%d)", self.pendingMoveX, self.pendingMoveY, self.buttonsDown]];
}

- (CGFloat)cssScale {
    CGFloat zoom = 1;
    if (@available(iOS 14.0, *)) zoom = self.webView.pageZoom;
    return self.scale * MAX(zoom, 0.1);
}

#pragma mark Frames

- (void)tick:(CADisplayLink *)link {
    [self flushMove];
    [gLock lock];
    NSNumber *requested = gFrameRequested[@(self.handle)];
    [gLock unlock];
    // Only draw while the game shows the browser, and leave the main thread time for the rest
    if (!requested || CACurrentMediaTime() - requested.doubleValue > 1.0) return;
    if (self.captureBusy || !self.webView.window) return;
    [self capture];
}

- (void)storeFrame:(NSMutableData *)data width:(int)width height:(int)height {
    [gLock lock];
    gFrames[@(self.handle)] = data;
    CGRect info = gFrameInfo[@(self.handle)].CGRectValue;
    gFrameInfo[@(self.handle)] = [NSValue valueWithCGRect:CGRectMake(info.origin.x + 1, 0, width, height)];
    [gLock unlock];
}

- (NSMutableData *)drawInto:(void (^)(CGContextRef ctx))draw width:(int)width height:(int)height {
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)width * height * 4];
    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(data.mutableBytes, width, height, 8, width * 4, colorSpace,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(colorSpace);
    if (!ctx) return nil;
    // UIKit draws top-down: flip so that the first row in memory is the top of the page
    CGContextTranslateCTM(ctx, 0, height);
    CGContextScaleCTM(ctx, 1, -1);
    draw(ctx);
    CGContextRelease(ctx);
    return data;
}

- (void)capture {
    int width = self.pixelWidth, height = self.pixelHeight;
    CGFloat scale = self.scale;
    CGRect bounds = self.webView.bounds;
    if (!self.useSnapshotAPI) {
        CFTimeInterval start = CACurrentMediaTime();
        __block BOOL drawn = NO;
        NSMutableData *data = [self drawInto:^(CGContextRef ctx) {
            CGContextScaleCTM(ctx, scale, scale);
            UIGraphicsPushContext(ctx);
            drawn = [self.webView drawViewHierarchyInRect:bounds afterScreenUpdates:NO];
            UIGraphicsPopContext();
        } width:width height:height];
        self.captureCost = CACurrentMediaTime() - start;
        if (drawn && data) {
            [self storeFrame:data width:width height:height];
            // A slow copy (big page) gets fewer frames, so the menus stay responsive
            int fps = self.captureCost > 0.025 ? MIN(self.frameRate, 20) : self.frameRate;
            if (self.displayLink.preferredFramesPerSecond != fps) self.displayLink.preferredFramesPerSecond = fps;
            return;
        }
        NSLog(@"[CrystallWebView] drawViewHierarchy failed, using snapshots");
        self.useSnapshotAPI = YES;
    }
    self.captureBusy = YES;
    WKSnapshotConfiguration *config = [WKSnapshotConfiguration new];
    config.rect = bounds;
    config.snapshotWidth = @(bounds.size.width);
    config.afterScreenUpdates = NO;
    [self.webView takeSnapshotWithConfiguration:config completionHandler:^(UIImage *image, NSError *error) {
        self.captureBusy = NO;
        if (!image) return;
        NSMutableData *data = [self drawInto:^(CGContextRef ctx) {
            UIGraphicsPushContext(ctx);
            [image drawInRect:CGRectMake(0, 0, width, height)];
            UIGraphicsPopContext();
        } width:width height:height];
        if (data) [self storeFrame:data width:width height:height];
    }];
}

#pragma mark Events

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([keyPath isEqualToString:@"URL"]) {
        CWVPostEvent(self.handle, @[@"address", self.webView.URL.absoluteString ?: @""]);
    } else if ([keyPath isEqualToString:@"title"]) {
        CWVPostEvent(self.handle, @[@"title", self.webView.title ?: @""]);
    } else {
        CWVPostEvent(self.handle, @[@"loading", self.webView.loading ? @"1" : @"0",
            self.webView.canGoBack ? @"1" : @"0", self.webView.canGoForward ? @"1" : @"0"]);
    }
}

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    self.lastStatus = 200;
    CWVPostEvent(self.handle, @[@"loadstart", webView.URL.absoluteString ?: @""]);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    CWVPostEvent(self.handle, @[@"loadend", [NSString stringWithFormat:@"%ld", (long)self.lastStatus]]);
}

- (void)reportError:(NSError *)error {
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
    if ([error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102) return; // frame load interrupted (download)
    NSString *url = error.userInfo[NSURLErrorFailingURLStringErrorKey] ?: @"";
    CWVPostEvent(self.handle, @[@"loaderror", [NSString stringWithFormat:@"%ld", (long)error.code],
        error.localizedDescription ?: @"", url]);
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self reportError:error];
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    [self reportError:error];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    NSLog(@"[CrystallWebView] Web content process ended, reloading");
    [webView reload];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (@available(iOS 14.5, *)) {
        if (action.shouldPerformDownload) {
            decisionHandler(WKNavigationActionPolicyDownload);
            return;
        }
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationResponse:(WKNavigationResponse *)response
    decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler {
    BOOL attachment = NO;
    if ([response.response isKindOfClass:NSHTTPURLResponse.class]) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response.response;
        if (response.isForMainFrame) self.lastStatus = http.statusCode;
        NSString *disposition = [http valueForHTTPHeaderField:@"Content-Disposition"];
        attachment = [disposition.lowercaseString hasPrefix:@"attachment"];
    }
    if (@available(iOS 14.5, *)) {
        if (attachment || !response.canShowMIMEType) {
            decisionHandler(WKNavigationResponsePolicyDownload);
            return;
        }
    }
    decisionHandler(WKNavigationResponsePolicyAllow);
}

- (void)webView:(WKWebView *)webView navigationAction:(WKNavigationAction *)action didBecomeDownload:(WKDownload *)download API_AVAILABLE(ios(14.5)) {
    download.delegate = (id<WKDownloadDelegate>)self;
}

- (void)webView:(WKWebView *)webView navigationResponse:(WKNavigationResponse *)response didBecomeDownload:(WKDownload *)download API_AVAILABLE(ios(14.5)) {
    download.delegate = (id<WKDownloadDelegate>)self;
}

// WKDownloadDelegate: ask the game where to save it (CefDownloadHandler.onBeforeDownload)
- (void)download:(WKDownload *)download decideDestinationUsingResponse:(NSURLResponse *)response
    suggestedFilename:(NSString *)suggestedFilename completionHandler:(void (^)(NSURL *))completionHandler API_AVAILABLE(ios(14.5)) {
    int downloadId = ++self.nextDownloadId;
    self.downloads[@(downloadId)] = [completionHandler copy];
    self.downloadIds[[NSValue valueWithNonretainedObject:download]] = @(downloadId);
    CWVPostEvent(self.handle, @[@"download", [NSString stringWithFormat:@"%d", downloadId],
        response.URL.absoluteString ?: @"", suggestedFilename ?: @"download", response.MIMEType ?: @"",
        [NSString stringWithFormat:@"%lld", response.expectedContentLength]]);
}

- (void)downloadDidFinish:(WKDownload *)download API_AVAILABLE(ios(14.5)) {
    NSNumber *downloadId = self.downloadIds[[NSValue valueWithNonretainedObject:download]];
    CWVPostEvent(self.handle, @[@"downloaddone", downloadId.stringValue ?: @"0", @"1"]);
}

- (void)download:(WKDownload *)download didFailWithError:(NSError *)error resumeData:(NSData *)resumeData API_AVAILABLE(ios(14.5)) {
    NSNumber *downloadId = self.downloadIds[[NSValue valueWithNonretainedObject:download]];
    CWVPostEvent(self.handle, @[@"downloaddone", downloadId.stringValue ?: @"0", @"0"]);
}

- (void)continueDownload:(int)downloadId path:(NSString *)path {
    void (^handler)(NSURL *) = self.downloads[@(downloadId)];
    if (!handler) return;
    [self.downloads removeObjectForKey:@(downloadId)];
    if (path.length == 0) {
        handler(nil); // cancels the download
        return;
    }
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:nil];
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    handler([NSURL fileURLWithPath:path]);
}

// Links that want a new window: the game decides (CefLifeSpanHandler.onBeforePopup)
- (WKWebView *)webView:(WKWebView *)webView createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
    forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)windowFeatures {
    CWVPostEvent(self.handle, @[@"popup", action.request.URL.absoluteString ?: @"", action.targetFrame.request.URL.absoluteString ?: @""]);
    return nil;
}

// Nobody can answer page dialogs while they are hidden: never block the page on them
- (void)webView:(WKWebView *)webView runJavaScriptAlertPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(void))completionHandler {
    CWVPostEvent(self.handle, @[@"console", [@"alert: " stringByAppendingString:message ?: @""]]);
    completionHandler();
}

- (void)webView:(WKWebView *)webView runJavaScriptConfirmPanelWithMessage:(NSString *)message
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(BOOL))completionHandler {
    CWVPostEvent(self.handle, @[@"console", [@"confirm (answered no): " stringByAppendingString:message ?: @""]]);
    completionHandler(NO);
}

- (void)webView:(WKWebView *)webView runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
    defaultText:(NSString *)defaultText initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSString *))completionHandler {
    completionHandler(defaultText);
}

- (void)webViewDidClose:(WKWebView *)webView {
    CWVPostEvent(self.handle, @[@"closerequest"]);
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    if (![message.body isKindOfClass:NSDictionary.class]) return;
    NSDictionary *body = message.body;
    NSString *type = body[@"t"];
    if ([type isEqualToString:@"cursor"]) {
        CWVPostEvent(self.handle, @[@"cursor", [body[@"v"] description] ?: @"default"]);
    } else if ([type isEqualToString:@"copy"]) {
        NSString *text = [body[@"v"] description];
        if (text.length) UIPasteboard.generalPasteboard.string = text;
    } else if ([type isEqualToString:@"paste"]) {
        NSString *text = UIPasteboard.generalPasteboard.string;
        if (text.length) [self callHelper:[NSString stringWithFormat:@"paste(%@)", CWVJSString(text)]];
    }
}

- (void)close {
    [self.displayLink invalidate];
    self.displayLink = nil;
    for (id value in self.downloads.allValues) {
        void (^handler)(NSURL *) = value;
        handler(nil);
    }
    [self.downloads removeAllObjects];
    for (NSString *key in @[@"URL", @"title", @"loading", @"canGoBack", @"canGoForward"]) {
        [self.webView removeObserver:self forKeyPath:key];
    }
    [self.webView.configuration.userContentController removeScriptMessageHandlerForName:@"crystall"];
    [self.webView stopLoading];
    [self.webView removeFromSuperview];
    self.webView.navigationDelegate = nil;
    self.webView.UIDelegate = nil;
    self.webView = nil;
}

@end

#pragma mark - JNI

static NSString *CWVString(JNIEnv *env, jstring string) {
    // UTF-16 both ways: JNI's "UTF" functions use modified UTF-8, which breaks emoji
    if (!string) return nil;
    const jchar *chars = (*env)->GetStringChars(env, string, NULL);
    if (!chars) return nil;
    NSString *result = [NSString stringWithCharacters:chars length:(NSUInteger)(*env)->GetStringLength(env, string)];
    (*env)->ReleaseStringChars(env, string, chars);
    return result;
}

static jstring CWVJavaString(JNIEnv *env, NSString *string) {
    NSUInteger length = string.length;
    unichar *chars = malloc(MAX(length, 1) * sizeof(unichar));
    [string getCharacters:chars range:NSMakeRange(0, length)];
    jstring result = (*env)->NewString(env, chars, (jsize)length);
    free(chars);
    return result;
}

// Runs a block on the main thread with the browser, in call order
static void CWVOnMain(jlong handle, void (^block)(CWVBrowser *browser)) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [gLock lock];
        CWVBrowser *browser = gBrowsers[@(handle)];
        [gLock unlock];
        if (browser.webView) block(browser);
    });
}

#define CWV_JNI(ret, name) JNIEXPORT ret JNICALL Java_net_crystall_mcef_NativeWebView_##name

CWV_JNI(jlong, nCreate)(JNIEnv *env, jclass clazz, jstring jurl, jint width, jint height, jboolean transparent) {
    CWVInitGlobals();
    NSString *url = CWVString(env, jurl) ?: @"about:blank";
    CWVBrowser *browser = [CWVBrowser new];
    browser.transparent = transparent;
    browser.pixelWidth = MAX(width, 1);
    browser.pixelHeight = MAX(height, 1);
    browser.frameRate = 30;
    browser.downloads = [NSMutableDictionary new];
    browser.downloadIds = [NSMutableDictionary new];
    [gLock lock];
    jlong handle = ++gNextHandle;
    browser.handle = handle;
    gBrowsers[@(handle)] = browser;
    gEvents[@(handle)] = [NSMutableArray new];
    gFrameInfo[@(handle)] = [NSValue valueWithCGRect:CGRectZero];
    [gLock unlock];
    dispatch_async(dispatch_get_main_queue(), ^{
        [browser setUpWithURL:url];
    });
    return handle;
}

CWV_JNI(void, nClose)(JNIEnv *env, jclass clazz, jlong handle) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [gLock lock];
        CWVBrowser *browser = gBrowsers[@(handle)];
        [gBrowsers removeObjectForKey:@(handle)];
        [gEvents removeObjectForKey:@(handle)];
        [gFrames removeObjectForKey:@(handle)];
        [gFrameInfo removeObjectForKey:@(handle)];
        [gFrameRequested removeObjectForKey:@(handle)];
        [gLock unlock];
        [browser close];
    });
}

CWV_JNI(void, nResize)(JNIEnv *env, jclass clazz, jlong handle, jint width, jint height) {
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser resizeToWidth:width height:height];
    });
}

CWV_JNI(void, nLoadURL)(JNIEnv *env, jclass clazz, jlong handle, jstring jurl) {
    NSString *url = CWVString(env, jurl);
    if (!url) return;
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser loadURL:url];
    });
}

CWV_JNI(void, nExecuteJavaScript)(JNIEnv *env, jclass clazz, jlong handle, jstring jcode) {
    NSString *code = CWVString(env, jcode);
    if (!code) return;
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser.webView evaluateJavaScript:code completionHandler:nil];
    });
}

// Runs a script and reports its result as an "eval" event with the given request number
CWV_JNI(void, nEvaluate)(JNIEnv *env, jclass clazz, jlong handle, jint requestId, jstring jcode) {
    NSString *code = CWVString(env, jcode);
    if (!code) return;
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser.webView evaluateJavaScript:code completionHandler:^(id result, NSError *error) {
            NSString *text = [result isKindOfClass:NSString.class] ? result : (result ? [result description] : @"");
            CWVPostEvent(browser.handle, @[@"eval", [NSString stringWithFormat:@"%d", requestId], text]);
        }];
    });
}

CWV_JNI(void, nNavigate)(JNIEnv *env, jclass clazz, jlong handle, jint action) {
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        switch (action) {
            case 0: [browser.webView goBack]; break;
            case 1: [browser.webView goForward]; break;
            case 2: [browser.webView reload]; break;
            case 3: [browser.webView reloadFromOrigin]; break;
            case 4: [browser.webView stopLoading]; break;
        }
    });
}

CWV_JNI(void, nSetZoom)(JNIEnv *env, jclass clazz, jlong handle, jdouble factor) {
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        if (@available(iOS 14.0, *)) browser.webView.pageZoom = MAX(0.25, MIN(5.0, factor));
    });
}

CWV_JNI(void, nSetFrameRate)(JNIEnv *env, jclass clazz, jlong handle, jint fps) {
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        browser.frameRate = MAX(1, MIN(60, fps));
        browser.displayLink.preferredFramesPerSecond = browser.frameRate;
    });
}

// Mouse: type 0 move, 1 press, 2 release. x/y in browser pixels, button in GLFW numbering.
CWV_JNI(void, nMouse)(JNIEnv *env, jclass clazz, jlong handle, jint type, jint x, jint y, jint button, jint mods, jint clicks) {
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        CGFloat s = browser.cssScale;
        double cx = x / s, cy = y / s;
        if (type == 0) {
            browser.pendingMoveX = cx;
            browser.pendingMoveY = cy;
            browser.hasPendingMove = YES;
            return;
        }
        [browser flushMove];
        int domButton = button == 1 ? 2 : button == 2 ? 1 : 0; // GLFW right=1, middle=2
        int mask = domButton == 0 ? 1 : domButton == 2 ? 2 : 4;
        if (type == 1) browser.buttonsDown |= mask; else browser.buttonsDown &= ~mask;
        [browser callHelper:[NSString stringWithFormat:@"%@(%.1f,%.1f,%d,%d,%d)", type == 1 ? @"down" : @"up",
            cx, cy, domButton, mods, MAX(clicks, 1)]];
    });
}

CWV_JNI(void, nScroll)(JNIEnv *env, jclass clazz, jlong handle, jint x, jint y, jdouble dx, jdouble dy) {
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        CGFloat s = browser.cssScale;
        [browser flushMove];
        [browser callHelper:[NSString stringWithFormat:@"wheel(%.1f,%.1f,%.1f,%.1f)", x / s, y / s, dx, dy]];
    });
}

// Keys: type 0 keydown, 1 keyup; key/code are DOM names, keyCode the legacy number
CWV_JNI(void, nKey)(JNIEnv *env, jclass clazz, jlong handle, jint type, jstring jkey, jstring jcode, jint keyCode, jint mods) {
    NSString *key = CWVString(env, jkey) ?: @"", *code = CWVString(env, jcode) ?: @"";
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser callHelper:[NSString stringWithFormat:@"key(%@,%@,%@,%d,%d)", type == 0 ? @"'keydown'" : @"'keyup'",
            CWVJSString(key), CWVJSString(code), keyCode, mods]];
    });
}

CWV_JNI(void, nText)(JNIEnv *env, jclass clazz, jlong handle, jstring jtext) {
    NSString *text = CWVString(env, jtext);
    if (!text.length) return;
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser callHelper:[NSString stringWithFormat:@"text(%@)", CWVJSString(text)]];
    });
}

CWV_JNI(void, nFocus)(JNIEnv *env, jclass clazz, jlong handle, jboolean focused) {
    if (focused) return;
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser callHelper:@"blur()"];
    });
}

CWV_JNI(void, nFind)(JNIEnv *env, jclass clazz, jlong handle, jstring jtext, jboolean forward, jboolean matchCase) {
    NSString *text = CWVString(env, jtext) ?: @"";
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        NSString *js = text.length
            ? [NSString stringWithFormat:@"window.find(%@,%@,%@,true)", CWVJSString(text), matchCase ? @"true" : @"false", forward ? @"false" : @"true"]
            : @"getSelection().removeAllRanges()";
        [browser.webView evaluateJavaScript:js completionHandler:nil];
    });
}

CWV_JNI(void, nStartDownload)(JNIEnv *env, jclass clazz, jlong handle, jstring jurl) {
    NSString *url = CWVString(env, jurl);
    if (!url) return;
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        if (@available(iOS 14.5, *)) {
            NSURL *nsurl = [NSURL URLWithString:url];
            if (!nsurl) return;
            [browser.webView startDownloadUsingRequest:[NSURLRequest requestWithURL:nsurl] completionHandler:^(WKDownload *download) {
                download.delegate = (id<WKDownloadDelegate>)browser;
            }];
        }
    });
}

CWV_JNI(void, nContinueDownload)(JNIEnv *env, jclass clazz, jlong handle, jint downloadId, jstring jpath) {
    NSString *path = CWVString(env, jpath);
    CWVOnMain(handle, ^(CWVBrowser *browser) {
        [browser continueDownload:downloadId path:path];
    });
}

CWV_JNI(jstring, nPollEvent)(JNIEnv *env, jclass clazz, jlong handle) {
    if (!gLock) return NULL;
    [gLock lock];
    NSMutableArray *queue = gEvents[@(handle)];
    NSString *line = queue.firstObject;
    if (line) [queue removeObjectAtIndex:0];
    [gLock unlock];
    return line ? CWVJavaString(env, line) : NULL;
}

// Copies the newest frame into dst (RGBA, top row first). Returns the frame number, lastSerial
// when there is nothing new, or -2 when dst is too small (size holds the needed width and height).
CWV_JNI(jint, nCopyFrame)(JNIEnv *env, jclass clazz, jlong handle, jobject dst, jint lastSerial, jintArray size) {
    if (!gLock) return lastSerial;
    [gLock lock];
    gFrameRequested[@(handle)] = @(CACurrentMediaTime());
    NSMutableData *frame = gFrames[@(handle)];
    CGRect info = gFrameInfo[@(handle)].CGRectValue;
    int serial = (int)info.origin.x, width = (int)info.size.width, height = (int)info.size.height;
    jint result = lastSerial;
    if (frame && serial != lastSerial) {
        jint dims[2] = {width, height};
        (*env)->SetIntArrayRegion(env, size, 0, 2, dims);
        void *bytes = dst ? (*env)->GetDirectBufferAddress(env, dst) : NULL;
        jlong capacity = dst ? (*env)->GetDirectBufferCapacity(env, dst) : 0;
        if (!bytes || capacity < (jlong)frame.length) {
            result = -2;
        } else {
            memcpy(bytes, frame.bytes, frame.length);
            result = serial;
        }
    }
    [gLock unlock];
    return result;
}
