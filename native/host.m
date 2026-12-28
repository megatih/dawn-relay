#import <AppKit/AppKit.h>
#import <MetalKit/MetalKit.h>
#import <MetalFX/MetalFX.h>
#import <simd/simd.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>

typedef struct {
    float elapsed, aspect, x, y;
    uint32_t left, right, moved, clicked, pause, pulse, enter, inactive, priority, heavy, up, down, back, forward;
    float orbitX,orbitY,panX,panY,zoom;
    uint32_t reset,hide,pick;
} Input;
typedef struct {
    float eye[3], yaw, pitch, lens, aspect, time, region, width, height, shimmer;
} Camera;
typedef struct {
    float x, y, w, h;
    uint32_t color;
    float opacity, radius, angle, size;
    uint32_t style, align, length;
} Panel;
typedef struct {
    float center[3];
    uint32_t kind;
    float size[3], yaw, pitch, roll;
    uint32_t color;
    float glow;
} Instance;
_Static_assert(sizeof(Instance) == 48 && offsetof(Instance, glow) == 44, "Metal instance layout");

static NSWindow *window;
static MTKView *view;
static id<MTLDevice> gpu;
static id<MTLCommandQueue> queue;
static id<MTLRenderPipelineState> world, sky, shadowPass, particles, overlay;
static id<MTLDepthStencilState> testDepth, readDepth;
static id<MTLTexture> shadowMap, blank;
static id<MTLBuffer> buffers[3];
static id<MTLBuffer> grid;
static id<MTLBuffer> vertices, meshIndices, visible[3], arguments[3];
static id<MTLComputePipelineState> classify;
static id<MTLRenderPipelineState> finish;
static id<MTLTexture> sceneColor, sceneDepth, enlarged;
static id<MTLFXSpatialScaler> scaler;
static _Atomic(float) lastGPU;
static uint32_t drawGroups;
static NSData *meshBank;
static const uint32_t (*spans)[4];
static id<MTLTexture> finishes, currents, opaque;
static id<MTLRenderPipelineState> river;
static id<MTLComputePipelineState> riverResolve;
static id<MTLBuffer> metadata;
enum { PartCount = 151, Levels = 3 };
static uint32_t capacity[PartCount+1];
static dispatch_semaphore_t inflight;
static NSCache<NSString *,id<MTLTexture>> *labels;
static void prepareHUD(void);
static AVAudioEngine *mixer;
static _Atomic(uint64_t) triggers[2];
static _Atomic(float) effectsGain;
typedef struct { float *stereo; size_t frames, cursor; } Voice;
static Voice voices[128];
static CADisplayLink *displayLink;
static double lastFrame, refreshTime;
static const short frameEvent = 0x524c;
static Input keys;
static bool done;
static uint64_t frameID;


static NSString *resource(NSString *file, NSString *folder) {
    NSString *bundled = [NSBundle.mainBundle pathForResource:file ofType:nil];
    return bundled ?: [folder stringByAppendingPathComponent:file];
}

// Both musical and effects clocks advance on the same sample timeline.
// Do the one-time 48 kHz to 44.1 kHz conversion before the device starts.
enum { Rate = 44100, Beat = Rate/2, Phrase = Rate*16 };
typedef struct { float l, r; } Stereo;
static Stereo *orchestra, *impacts;
static _Atomic(float) scoreGain, danger, bearing;
static _Atomic(uint32_t) scene;
static Stereo *loadAudio(NSString *name, NSInteger seconds) {
    NSURL *url = [NSURL fileURLWithPath:resource(name, @"assets/audio")];
    NSError *error = nil;
    AVAudioFile *file = [[AVAudioFile alloc] initForReading:url error:&error];
    if (!file || file.processingFormat.channelCount != 2 || file.processingFormat.sampleRate != 48000) {
        NSLog(@"Missing stereo track %@ %@", name, error);
        return NULL;
    }
    NSUInteger frames = seconds*48000;
    AVAudioPCMBuffer *pcm = [[AVAudioPCMBuffer alloc] initWithPCMFormat:file.processingFormat frameCapacity:8192];
    Stereo *out = calloc(seconds*Rate, sizeof(Stereo));
    if (!out) return NULL;
    // Keep codec reads bounded. Carry the last sample across chunk boundaries
    // for continuous interpolation at 44.1 kHz.
    Stereo previous = {0};
    NSUInteger j=0;
    for (NSUInteger start=0;start<frames;) {
        AVAudioFrameCount requested=(AVAudioFrameCount)MIN(frames-start,8192);
        if (![file readIntoBuffer:pcm frameCount:requested error:&error] || !pcm.floatChannelData || !pcm.frameLength) {
            NSLog(@"Short audio track %@ at %lu %@", name,start,error);
            free(out);
            return NULL;
        }
        const float *l=pcm.floatChannelData[0], *r=pcm.floatChannelData[1];
        for (NSUInteger i=0;i<pcm.frameLength;i++) {
            double p=j*48000./Rate;
            if (j<seconds*Rate && p<=start+i) {
                float a=(float)(start+i-p);
                out[j++]=(Stereo){l[i]+(previous.l-l[i])*a,r[i]+(previous.r-r[i])*a};
            }
            previous=(Stereo){l[i],r[i]};
        }
        start+=pcm.frameLength;
    }
    return out;
}

void dawn_score(uint64_t suite, float intensity, float pan) {
    atomic_store(&scene,(uint32_t)MIN(7,suite));
    atomic_store(&danger,intensity);
    atomic_store(&bearing,pan);
}

typedef struct { float start, length, pitch, gain; } Slice;
static const Slice cuts[] = {
    {5.992,.16,1,.28}, {2,.57,1.32,.32}, {6.21,.14,1.24,.21}, {6.03,.23,1.08,.23},
    {4.25,.74,.96,.40}, {10.01,.31,1.31,.26}, {10.03,.52,.82,.36}, {14,.94,.93,.44},
    {14,.43,1.44,.27}, {19.824,2.31,1,.43}, {26,.61,.87,.28}, {28.12,1.29,.9,.11},
    {28,1.46,.69,.13}, {6.23,.13,1.73,.19}, {10.02,.22,1.74,.22}, {10.08,.47,1.14,.27},
    {4.247,.72,.71,.36}, {10.01,1.25,.62,.41}, {14,1.85,.71,.39}, {19.824,4.37,.81,.53},
    {0}, {25.995,1.39,1,.37}, {0}, {2,.74,.79,.37}
};
typedef struct { float pos, step, left, right; int start, length; } Echo;
static Echo echoes[32];
static uint64_t clockFrames, available[24];
static void triggerCuts(uint64_t bits) {
    static unsigned next;
    static uint32_t seed = 198251;
    for (; bits; bits &= bits-1) {
        unsigned n = __builtin_ctzll(bits);
        if (!impacts || n>=24 || !cuts[n].gain || clockFrames < available[n]) continue;
        Slice s = cuts[n];
        // Debounce a squad firing in unison and leave room for the tail of a blast.
        available[n] = clockFrames + (n==9 ? Rate/4 : n==8 ? Rate/10 : Rate/22);
        seed = seed*1664525u+1013904223u;
        float v = (float)(seed>>16)/32768.f-1;
        float pan = fmaxf(-.92f,fminf(.92f,atomic_load(&bearing)+.21f*v));
        echoes[next++%32]=(Echo){0,s.pitch*(1+.063f*v),s.gain*sqrtf(1-pan),s.gain*sqrtf(1+pan),
            (int)(s.start*Rate),(int)(s.length*Rate)};
    }
}

static void mixScore(float *left, float *right, unsigned count, float gain) {
    for (int v=0;v<32;v++) {
        Echo *e = &echoes[v];
        for (unsigned i=0; i<count && e->pos<e->length; i++, e->pos+=e->step) {
            int k = (int)e->pos;
            float f = e->pos-k;
            float envelope = gain*fminf(1,fminf(e->pos/86,(e->length-e->pos)/1280));
            Stereo a = impacts[e->start+k], b = impacts[e->start+k+1];
            left[i] += e->left*envelope*(a.l+(b.l-a.l)*f);
            right[i] += e->right*envelope*(a.r+(b.r-a.r)*f);
        }
    }
    if (!orchestra) { clockFrames+=count; return; }
    static float level, energy, duck, weight[8]={1};
    static unsigned section;
    float target = atomic_load(&scoreGain)*.84f;
    float pressure = atomic_load(&danger);
    for (unsigned i=0; i<count; i++,clockFrames++) {
        unsigned u = clockFrames%Phrase, pulse = u%Beat;
        if (!pulse) {
            section = atomic_load(&scene);
            // Develop the colony theme every other phrase while the player builds.
            if (section==0 && (clockFrames/Phrase)%2) section=1;
        }
        float l=0,r=0;
        for (unsigned j=0; j<8; ++j) {
            weight[j] += ((j==section)-weight[j])*.000043f;
            if (weight[j]<.0001f) continue;
            Stereo sample=orchestra[j*Phrase+u];
            float w=sqrtf(weight[j]);
            l+=sample.l*w;
            r+=sample.r*w;
        }
        float seam=fminf(1.f,fminf(u,Phrase-u)/816.f);
        level+=(target-level)*.001f;
        energy+=(pressure-energy)*.00018f;
        float transient=fminf(1.f,fabsf(left[i])+fabsf(right[i]));
        duck+=(transient-duck)*(transient>duck ? .004f:.00021f);
        // Beat-locked drums, a syncopated octave bass pulse, and a slow release
        // on sidechain compression keep the melody audible between impacts.
        float beat=(float)pulse/Rate;
        float bass=sinf(2*M_PI*beat*(u/Beat%4==3 ? 110.f:55.f));
        float kick=impacts ? impacts[pulse].l : 0;
        float groove=energy*(.19f*kick*(u/Beat%2 ? .58f:1.f)+.067f*bass*expf(-14.f*fmodf(beat,.25f)));
        float amp=level*(1.f-.41f*duck);
        left[i]+=amp*(l*seam+groove);
        right[i]+=amp*(r*seam+groove);
    }
}

// AppKit owns pointer compositing. The tip remains the event location even
// when MetalFX reduces scene resolution or another display changes scale.
static NSCursor *relayPointer(CGFloat height, unsigned state) {
    CGFloat scale = height / 40.;
    NSImage *img = [NSImage imageWithSize:NSMakeSize(34*scale,height) flipped:YES
        drawingHandler:^BOOL(NSRect bounds) {
            NSAffineTransform *transform = [NSAffineTransform transform];
            [transform scaleBy:scale];
            [transform concat];
            NSColor *rim = [NSColor colorWithSRGBRed:.025 green:.071 blue:.113 alpha:1];
            NSColor *light = state ? [NSColor colorWithSRGBRed:1 green:.69 blue:.12 alpha:1] :
                [NSColor colorWithSRGBRed:.19 green:.94 blue:1 alpha:1];
            NSBezierPath *hull = [NSBezierPath bezierPath];
            [hull moveToPoint:NSMakePoint(2,2)];
            [hull lineToPoint:NSMakePoint(31,20)];
            [hull lineToPoint:NSMakePoint(19,22)];
            [hull lineToPoint:NSMakePoint(25,33)];
            [hull lineToPoint:NSMakePoint(18,37)];
            [hull lineToPoint:NSMakePoint(12,25)];
            [hull lineToPoint:NSMakePoint(5,33)];
            [hull closePath];
            hull.lineJoinStyle=NSLineJoinStyleRound;
            hull.lineWidth=3;
            [rim setStroke];
            [hull stroke];
            [(state==2 ? light : NSColor.whiteColor) setFill];
            [hull fill];
            NSBezierPath *core = [NSBezierPath bezierPath];
            [core moveToPoint:NSMakePoint(5,7)];
            [core lineToPoint:NSMakePoint(25,19)];
            [core lineToPoint:NSMakePoint(15,20)];
            [core lineToPoint:NSMakePoint(22,33)];
            [core lineToPoint:NSMakePoint(19,34)];
            [core lineToPoint:NSMakePoint(12,21)];
            [core lineToPoint:NSMakePoint(7,27)];
            [core closePath];
            [rim setFill];
            [core fill];
            NSBezierPath *inlay = [NSBezierPath bezierPath];
            [inlay moveToPoint:NSMakePoint(7,10)];
            [inlay lineToPoint:NSMakePoint(20,18)];
            [inlay lineToPoint:NSMakePoint(12,18.6)];
            [inlay lineToPoint:NSMakePoint(8,23)];
            [inlay closePath];
            [light setFill];
            [inlay fill];
            return YES;
        }];
    return [[NSCursor alloc] initWithImage:img hotSpot:NSMakePoint(2*scale,2*scale)];
}

@interface RelayView : MTKView
@property(nonatomic,strong) NSCursor *pointer;
@end
@implementation RelayView
- (void)resetCursorRects {
    [super resetCursorRects];
    if (self.pointer && self.window.isKeyWindow) [self addCursorRect:self.visibleRect cursor:self.pointer];
}
@end

void dawn_pointer(float logicalHeight, uint32_t size, uint32_t hot) {
    static NSCursor *variants[3];
    static CGFloat previous, backing;
    RelayView *surface=(RelayView *)view;
    CGFloat height=round(MAX(28.,MIN(72.,view.bounds.size.height*36./MAX(logicalHeight,1.)))*(1.+.25*MIN(size,2u)));
    if (previous!=height || backing!=window.backingScaleFactor) {
        for (unsigned i=0;i<3;i++) variants[i]=relayPointer(height,i);
        previous=height;
        backing=window.backingScaleFactor;
    }
    NSCursor *next=variants[(NSEvent.pressedMouseButtons&1) ? 2 : (hot ? 1 : 0)];
    if (surface.pointer!=next) {
        surface.pointer=next;
        [window invalidateCursorRectsForView:surface];
        if (window.isKeyWindow && NSPointInRect([surface convertPoint:window.mouseLocationOutsideOfEventStream fromView:nil],surface.visibleRect))
            [next set];
    }
}

@interface WindowEvents : NSObject <NSWindowDelegate, MTKViewDelegate>
@property(nonatomic, copy) void (^renderFrame)(void);
@end
@implementation WindowEvents
- (void)refresh:(CADisplayLink *)sender {
    // Wake the event pump. Drawing stays synchronous with the borrowed Blood slices.
    if (!refreshTime) {
        [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined
            location:NSZeroPoint modifierFlags:0 timestamp:sender.timestamp windowNumber:window.windowNumber
            context:nil subtype:frameEvent data1:0 data2:0] atStart:NO];
    }
    refreshTime = sender.timestamp;
}
- (void)mtkView:(MTKView *)sender drawableSizeWillChange:(CGSize)size {}
- (void)drawInMTKView:(MTKView *)sender {
    if (_renderFrame) _renderFrame();
}
- (void)windowDidBecomeKey:(NSNotification *)note { displayLink.paused = NO; [window invalidateCursorRectsForView:view]; }
- (void)windowWillClose:(NSNotification *)note { done = true; }
- (void)windowDidResignKey:(NSNotification *)note {
    displayLink.paused = YES;
    [window invalidateCursorRectsForView:view];
    keys.inactive = 1;
    keys.left = keys.right = 0;
}
- (void)quit:(id)sender { done = true; }
@end
static WindowEvents *events;

static id<MTLRenderPipelineState> pipeline(id<MTLLibrary> library, NSString *vs, NSString *fs, BOOL blend) {
    MTLRenderPipelineDescriptor *p = [MTLRenderPipelineDescriptor new];
    p.vertexFunction = [library newFunctionWithName:vs];
    BOOL screen = [vs isEqualToString:@"overlayVertex"] || [fs isEqualToString:@"finish"];
    p.rasterSampleCount = 1;
    p.depthAttachmentPixelFormat = MTLPixelFormatDepth32Float;
    if (fs) {
        p.fragmentFunction = [library newFunctionWithName:fs];
        p.colorAttachments[0].pixelFormat = screen ? MTLPixelFormatBGRA8Unorm : MTLPixelFormatRGBA16Float;
        p.colorAttachments[0].blendingEnabled = blend;
        p.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        p.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    }
    NSError *err = nil;
    id<MTLRenderPipelineState> result = [gpu newRenderPipelineStateWithDescriptor:p error:&err];
    if (!result) NSLog(@"Pipeline %@: %@", vs, err);
    return result;
}

static BOOL setupGraphics(void) {
    NSError *err = nil;
    NSString *compiled = [NSBundle.mainBundle pathForResource:@"relay" ofType:@"metallib"];
    id<MTLLibrary> library;
    if (compiled) {
        library = [gpu newLibraryWithURL:[NSURL fileURLWithPath:compiled] error:&err];
    } else {
        NSString *src = [NSString stringWithContentsOfFile:@"shaders/relay.metal" encoding:NSUTF8StringEncoding error:&err];
        if (src) library = [gpu newLibraryWithSource:src options:nil error:&err];
    }
    if (!library) { NSLog(@"Metal library: %@", err); return NO; }
    queue = [gpu newCommandQueue];
    // Procedural terrain and trim share a grid. The ninth column is
    // distinct on terrain and wraps around to the first on closed solids.
    uint16_t indices[240];
    unsigned n = 0;
    for (unsigned y = 0; y < 5; y++) {
        for (unsigned x = 0; x < 8; x++) {
            unsigned a = y * 9 + x;
            indices[n++] = a;
            indices[n++] = a + 1;
            indices[n++] = a + 10;
            indices[n++] = a + 10;
            indices[n++] = a + 9;
            indices[n++] = a;
        }
    }
    grid = [gpu newBufferWithBytes:indices length:sizeof indices options:MTLResourceStorageModeShared];
    NSData *models = [NSData dataWithContentsOfFile:resource(@"models.bin", @"assets/images/forge")];
    const uint32_t *header = models.bytes;
    // One span per part per detail level, high bank first. Keep the backing store alive.
    if (models.length < 16 || header[0] != 0x44524d33 || header[1] != PartCount*Levels ||
        !header[2] || header[2]%32 || header[3]%12)
        return NO;
    NSUInteger headerBytes=16+16*header[1];
    if (models.length != headerBytes+header[2]+header[3]+6*128*128*4+5*512*96*4) return NO;
    meshBank=models;
    drawGroups=header[1]+1;
    spans=(const uint32_t (*)[4])(header+4);
    const uint32_t *ix=header+(headerBytes+header[2])/4;
    uint64_t end=0;
    for (uint32_t j=0; j<header[1]; j++) {
        if (spans[j][2] >= 6 || spans[j][0]!=end || !spans[j][1] || spans[j][1]%3) return NO;
        end+=spans[j][1];
    }
    if (end!=header[3]/4) return NO;
    for (uint64_t i=0;i<end;i++) if (ix[i]>=header[2]/32) return NO;
    metadata = [gpu newBufferWithBytes:spans length:PartCount*sizeof(*spans) options:MTLResourceStorageModeShared];
    MTLTextureDescriptor *finishDesc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:128 height:128 mipmapped:YES];
    finishDesc.textureType = MTLTextureType2DArray;
    finishDesc.arrayLength = 6;
    finishDesc.usage = MTLTextureUsageShaderRead;
    finishes = [gpu newTextureWithDescriptor:finishDesc];
    if (!metadata || !finishes) return NO;
    for (NSUInteger i=0;i<6;i++) {
        [finishes replaceRegion:MTLRegionMake2D(0,0,128,128) mipmapLevel:0 slice:i
            withBytes:ix+end+i*128*128 bytesPerRow:128*4 bytesPerImage:128*128*4];
    }
    MTLTextureDescriptor *map=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:512 height:96 mipmapped:NO];
    map.textureType=MTLTextureType2DArray;
    map.arrayLength=5;
    map.usage=MTLTextureUsageShaderRead;
    currents=[gpu newTextureWithDescriptor:map];
    for (NSUInteger i=0;i<5;i++) {
        [currents replaceRegion:MTLRegionMake2D(0,0,512,96) mipmapLevel:0 slice:i
            withBytes:ix+end+6*128*128+i*512*96 bytesPerRow:512*4 bytesPerImage:512*96*4];
    }
    river=pipeline(library,@"worldVertex",@"riverFragment",NO);
    riverResolve=[gpu newComputePipelineStateWithFunction:[library newFunctionWithName:@"riverResolve"] error:&err];
    if (!currents || !river || !riverResolve) { NSLog(@"Water pipeline: %@",err); return NO; }
    id<MTLCommandBuffer> upload = [queue commandBuffer];
    id<MTLBlitCommandEncoder> blit = [upload blitCommandEncoder];
    [blit generateMipmapsForTexture:finishes];
    [blit endEncoding];
    [upload commit];
    vertices = [gpu newBufferWithBytes:header+headerBytes/4 length:header[2] options:MTLResourceStorageModeShared];
    meshIndices = [gpu newBufferWithBytes:(const char*)header+headerBytes+header[2] length:header[3] options:MTLResourceStorageModeShared];
    for (int j=0; j<3; j++) arguments[j] = [gpu newBufferWithLength:2*drawGroups*sizeof(MTLDrawIndexedPrimitivesIndirectArguments)
        options:MTLResourceStorageModeShared];
    classify = [gpu newComputePipelineStateWithFunction:[library newFunctionWithName:@"classify"] error:&err];
    if (!classify) { NSLog(@"Geometry: %@",err); return NO; }
    finish = pipeline(library, @"fullscreen", @"finish", NO);
    sky = pipeline(library, @"fullscreen", @"sky", NO);
    world = pipeline(library, @"worldVertex", @"worldFragment", NO);
    shadowPass = pipeline(library, @"shadowVertex", nil, NO);
    particles = pipeline(library, @"effectVertex", @"effectFragment", YES);
    overlay = pipeline(library, @"overlayVertex", @"overlayFragment", YES);
    MTLDepthStencilDescriptor *depth = [MTLDepthStencilDescriptor new];
    depth.depthCompareFunction = MTLCompareFunctionLess;
    depth.depthWriteEnabled = YES;
    testDepth = [gpu newDepthStencilStateWithDescriptor:depth];
    depth.depthWriteEnabled = NO;
    readDepth = [gpu newDepthStencilStateWithDescriptor:depth];
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
        width:2048 height:2048 mipmapped:NO];
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    d.storageMode = MTLStorageModePrivate;
    shadowMap = [gpu newTextureWithDescriptor:d];
    blank = [gpu newTextureWithDescriptor:[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR8Unorm
        width:1 height:1 mipmapped:NO]];
    labels = [NSCache new];
    labels.countLimit = 384;
    labels.totalCostLimit = 24 * 1024 * 1024;
    prepareHUD();
    inflight = dispatch_semaphore_create(3);
    return vertices && meshIndices && finish && grid && sky && world && shadowPass && particles && overlay && shadowMap;
}

uint64_t dawn_date(void) {
    @autoreleasepool {
        NSCalendar *cal=[[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        NSDateComponents *d=[cal components:(NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay|NSCalendarUnitHour|NSCalendarUnitMinute) fromDate:NSDate.date];
        return ((((d.year*100+d.month)*100+d.day)*100+d.hour)*100+d.minute);
    }
}

int32_t dawn_open(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        gpu = MTLCreateSystemDefaultDevice();
        if (!gpu || !setupGraphics()) return 1;
        events = [WindowEvents new];
        NSMenu *menu = [NSMenu new];
        NSMenuItem *appItem = [menu addItemWithTitle:@"Dawn Relay" action:nil keyEquivalent:@""];
        appItem.submenu = [NSMenu new];
        [appItem.submenu addItemWithTitle:@"Hide Dawn Relay" action:@selector(hide:) keyEquivalent:@"h"];
        NSMenuItem *quit = [appItem.submenu addItemWithTitle:@"Quit Dawn Relay" action:@selector(quit:) keyEquivalent:@"q"];
        quit.target = events;
        NSMenuItem *display = [menu addItemWithTitle:@"Window" action:nil keyEquivalent:@""];
        display.submenu = [[NSMenu alloc] initWithTitle:@"Window"];
        [display.submenu addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
        [display.submenu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
        NSMenuItem *full = [display.submenu addItemWithTitle:@"Toggle Full Screen" action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
        full.keyEquivalentModifierMask = NSEventModifierFlagControl | NSEventModifierFlagCommand;
        NSApp.mainMenu = menu;
        [NSApp finishLaunching];
        NSSize room = NSScreen.mainScreen.visibleFrame.size;
        double width = MIN(1440, MIN(room.width * .92, (room.height - 60) * 16/9));
        NSRect rect = NSMakeRect(0, 0, width, width*9/16);
        window = [[NSWindow alloc] initWithContentRect:rect styleMask:NSWindowStyleMaskTitled |
            NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
            backing:NSBackingStoreBuffered defer:NO];
        window.title = @"Dawn Relay";
        window.releasedWhenClosed = NO;
        window.acceptsMouseMovedEvents = YES;
        window.contentMinSize = NSMakeSize(900, 540);
        window.delegate = events;
        window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        view = [[RelayView alloc] initWithFrame:rect device:gpu];
        view.sampleCount = 1;
        view.delegate = events;
        view.paused = YES;
        view.enableSetNeedsDisplay = NO;
        view.autoResizeDrawable = NO;
        view.depthStencilPixelFormat = MTLPixelFormatDepth32Float;
        window.contentView = view;
        [window center];
        [window makeKeyAndOrderFront:nil];
        [NSApp activateIgnoringOtherApps:YES];
        orchestra = loadAudio(@"Ascension.m4a",128);
        impacts = loadAudio(@"Impulse.m4a",32);
        displayLink = [window displayLinkWithTarget:events selector:@selector(refresh:)];
        displayLink.preferredFrameRateRange = CAFrameRateRangeMake(60, 60, 60);
        [displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSDefaultRunLoopMode];
        return 0;
    }
}

void dawn_sound(uint64_t index, const float *data, size_t length) {
    if (mixer || index >= 128 || !length || length % 2 || voices[index].stereo) return;
    float *samples = calloc(length, sizeof(float));
    if (!samples) return;
    memcpy(samples, data, length * sizeof(float));
    voices[index] = (Voice){samples, length / 2, 0};
}

// Only the audio callback touches the playback cursors. Rendering never waits
// for a seek, device startup, or a free player when several cues fire together.
static OSStatus mixEffects(BOOL *silent, const AudioTimeStamp *time __unused, AVAudioFrameCount frames,
                           AudioBufferList *output) {
    static uint64_t active[2];
    static float focus;
    static unsigned hold;
    if (atomic_load(&triggers[1]) & (UINT64_C(511)<<32)) hold=Rate/3;
    hold=hold>frames ? hold-frames:0;
    focus+=(hold ? 1.f-focus : -focus)*fminf(1.f,frames/(hold ? 570.f:5600.f));
    float gain = atomic_load(&effectsGain)*.75f;
    float *left = output->mBuffers[0].mData;
    float *right = output->mBuffers[1].mData;
    memset(left, 0, frames * sizeof(float));
    memset(right, 0, frames * sizeof(float));
    *silent = YES;
    for (unsigned bank=0; bank<2; bank++) {
        uint64_t fresh = atomic_exchange(&triggers[bank], 0);
        if (bank) triggerCuts(fresh);
        active[bank] |= fresh;
        if (active[bank] && gain > 0) *silent = NO;
        for (uint64_t bits = active[bank]; bits; bits &= bits - 1) {
            unsigned channel = __builtin_ctzll(bits);
            uint64_t bit = UINT64_C(1) << channel;
            Voice *v = &voices[channel + bank*64];
            if (fresh & bit) v->cursor = 0;
            size_t n = MIN(frames, v->frames - v->cursor);
            BOOL weapon=bank ? channel<8 || (channel>=13 && channel<=18) :
                channel==6 || (channel>=27 && channel<=38) || (channel>=43 && channel<=53);
            float volume=gain*(bank ? (channel>=32 ? 1.28f:.53f):.78f)*(weapon ? 1.f-.54f*focus:1.f);
            for (size_t i = 0; i < n; i++) {
                left[i] += volume * v->stereo[2 * (v->cursor + i)];
                right[i] += volume * v->stereo[2 * (v->cursor + i) + 1];
            }
            v->cursor += n;
            if (v->cursor == v->frames) active[bank] &= ~bit;
        }
    }
    mixScore(left,right,frames,gain);
    *silent = NO;
    {
        for (size_t i = 0; i < frames; i++) {
            float peak = fmaxf(fabsf(left[i]), fabsf(right[i]));
            if (peak > .85f) {
                float scale = (.85f + .15f * (peak - .85f) / (peak - .70f)) / peak;
                left[i] *= scale;
                right[i] *= scale;
            }
        }
    }
    return noErr;
}

static void startMixer(void) {
    NSError *error = nil;
    atomic_store(&triggers[0], 0);
    atomic_store(&triggers[1], 0);
    if (![mixer startAndReturnError:&error]) NSLog(@"Sound effects unavailable: %@", error);
}

static void setupMixer(void) {
    mixer = [AVAudioEngine new];
    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:2];
    AVAudioSourceNode *source = [[AVAudioSourceNode alloc] initWithFormat:format
        renderBlock:^OSStatus(BOOL *silent, const AudioTimeStamp *time, AVAudioFrameCount n, AudioBufferList *out) {
            return mixEffects(silent, time, n, out);
        }];
    [mixer attachNode:source];
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270000
    if (@available(macOS 27, *)) {
        NSError *error = nil;
        if (![mixer connect:source to:mixer.mainMixerNode format:format error:&error]) {
            NSLog(@"Cannot connect sound effects: %@", error);
            return;
        }
    } else
#endif
    {
        [mixer connect:source to:mixer.mainMixerNode format:format];
    }
    [mixer prepare];
    startMixer();
    [NSNotificationCenter.defaultCenter addObserverForName:AVAudioEngineConfigurationChangeNotification
        object:mixer queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note __unused) {
            if (!mixer.running) startMixer();
        }];
}

static void handle(NSEvent *e) {
    // An orbit begins on the same button as focus. Commit a selection only
    // on release, once a drag has been ruled out.
    static BOOL picking;
    static NSPoint downPoint;
    if (e.window == window) {
        if (e.type==NSEventTypeLeftMouseDown) {
            picking=YES;
            downPoint=e.locationInWindow;
        } else if (e.type==NSEventTypeLeftMouseDragged) {
            if (hypot(downPoint.x-e.locationInWindow.x,downPoint.y-e.locationInWindow.y)>3.) picking=NO;
            keys.orbitX+=e.deltaX;
            keys.orbitY+=e.deltaY;
        } else if (e.type==NSEventTypeLeftMouseUp) {
            keys.pick=picking;
            picking=NO;
        } else if (e.type==NSEventTypeRightMouseDragged) {
            keys.panX+=e.deltaX;
            keys.panY+=e.deltaY;
        } else if (e.type==NSEventTypeScrollWheel) {
            keys.zoom+=e.scrollingDeltaY*(e.hasPreciseScrollingDeltas ? .012 : .13);
        } else if (e.type==NSEventTypeMagnify) {
            keys.zoom+=e.magnification;
        }
    }
    if (e.window == window && (e.type==NSEventTypeMouseMoved || e.type==NSEventTypeLeftMouseDragged ||
                              e.type==NSEventTypeLeftMouseDown) && e.locationInWindow.y >= 0 &&
                              e.locationInWindow.y < view.bounds.size.height) {
        if (!keys.clicked) {
            keys.x = e.locationInWindow.x / view.bounds.size.width;
            keys.y = 1.0 - e.locationInWindow.y / view.bounds.size.height;
            keys.moved = 1;
            if (e.type == NSEventTypeLeftMouseDown) keys.clicked = 1;
        }
    }
    if ((e.type==NSEventTypeKeyDown || e.type==NSEventTypeKeyUp) &&
        !(e.modifierFlags & NSEventModifierFlagCommand)) {
        BOOL down = e.type == NSEventTypeKeyDown;
        if (down && !e.isARepeat) {
            if (e.keyCode==126) keys.up=1;
            if (e.keyCode==125 || e.keyCode==48) keys.down=1;
            if (e.keyCode==123) keys.back=1;
            if (e.keyCode==124) keys.forward=1;
        }
        switch (e.keyCode) {
            case 126: case 125: case 48: return;
            case 0: case 123: keys.left = down; return;
            case 2: case 124: keys.right = down; return;
            case 15: if (down && !e.isARepeat) keys.reset=1; return;
            case 4: if (down && !e.isARepeat) keys.hide=1; return;
            case 12: if (down && !e.isARepeat) keys.priority = 1; return;
            case 14: if (down && !e.isARepeat) keys.heavy = 1; return;
            case 53: if (down && !e.isARepeat) keys.pause = 1; return;
            case 49: if (down && !e.isARepeat) keys.pulse = 1; return;
            case 36: if (down && !e.isARepeat) keys.enter = 1; return;
        }
    }
    [NSApp sendEvent:e];
}

int32_t dawn_next(Input *out) {
    @autoreleasepool {
        if (!mixer) setupMixer();
        // A hidden or disconnected screen may stop sending display callbacks.
        NSDate *until = [NSDate dateWithTimeIntervalSinceNow:window.isKeyWindow ? .05 : .12];
        for (;;) {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
            if (done) {
                [displayLink invalidate];
                [mixer stop];
                return 0;
            }
            if (!e) break;
            if (e.type == NSEventTypeApplicationDefined && e.subtype == frameEvent) break;
            handle(e);
        }
        [NSApp updateWindows];
        double now = refreshTime > 0 ? refreshTime : CACurrentMediaTime();
        refreshTime = 0;
        keys.elapsed = lastFrame > 0 ? fmin(.1, fmax(0, now - lastFrame)) : 1./60;
        lastFrame = now;
        NSSize size = view.bounds.size;
        if (size.width < 1 || size.height < 1) return 0;
        double scale = MIN(window.backingScaleFactor, MIN(3840/size.width,2160/size.height));
        CGSize pixels = CGSizeMake(round(size.width*scale),round(size.height*scale));
        // Keep the resolve target and multisample attachments at the same pixel size.
        CAMetalLayer *layer = (CAMetalLayer *)view.layer;
        if (!CGSizeEqualToSize(view.drawableSize,pixels) || !CGSizeEqualToSize(layer.drawableSize,pixels)) {
            view.drawableSize = pixels;
            layer.drawableSize = pixels;
        }
        // Reproject hover targets after resizing or switching Spaces. A
        // stationary pointer must never steer the squad on its own.
        static NSSize hoverSize;
        if (!NSEqualSizes(hoverSize,size) && window.isKeyWindow && !keys.moved) {
            NSPoint p=[view convertPoint:window.mouseLocationOutsideOfEventStream fromView:nil];
            keys.x=p.x/size.width;
            keys.y=1.0-p.y/size.height;
        }
        hoverSize=window.isKeyWindow ? size : NSZeroSize;
        keys.aspect = size.width/size.height;
        if (!window.isKeyWindow) keys.inactive = 1;
        *out = keys;
        keys.orbitX=keys.orbitY=keys.panX=keys.panY=keys.zoom=0;
        keys.reset=keys.hide=keys.pick=0;
        keys.up = keys.down = keys.back = keys.forward = 0;
        keys.heavy = keys.priority = keys.clicked = keys.moved = keys.enter = keys.pause = keys.pulse = keys.inactive = 0;
        return !done;
    }
}

static id<MTLTexture> rasterize(NSUInteger w, NSUInteger h, void (^draw)(void)) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:w pixelsHigh:h
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:w*4 bitsPerPixel:32];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    draw();
    [NSGraphicsContext restoreGraphicsState];
    id<MTLTexture> t = [gpu newTextureWithDescriptor:[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:h mipmapped:NO]];
    [t replaceRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0 withBytes:bitmap.bitmapData bytesPerRow:w*4];
    return t;
}

// Static captions and SF Symbols use a bounded, individually evictable cache.
static id<MTLTexture> glyph(NSString *s, Panel p) {
    NSString *key = [NSString stringWithFormat:@"%u/%.1f/%@",p.style,p.size,s];
    id<MTLTexture> t = [labels objectForKey:key];
    if (t) return t;
    CGFloat points = p.size*2;
    NSFont *font = [NSFont systemFontOfSize:points weight:NSFontWeightMedium];
    if (p.style==2) font = [NSFont systemFontOfSize:points weight:NSFontWeightBold];
    if (p.style==3) font = [NSFont fontWithName:@"AvenirNextCondensed-HeavyItalic" size:points] ?: font;
    if (p.style==4) font = [NSFont monospacedSystemFontOfSize:points weight:NSFontWeightBold];
    if (p.style==6) font = [NSFont fontWithName:@"AvenirNext-DemiBold" size:points] ?: font;
    NSDictionary *attrs = @{NSFontAttributeName:font,NSForegroundColorAttributeName:NSColor.whiteColor,
        NSKernAttributeName:@(p.style==4?1.65:0.0)};
    NSImage *symbol = nil;
    if (p.style==5) {
        symbol = [[NSImage imageWithSystemSymbolName:s accessibilityDescription:nil]
            imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:points weight:NSFontWeightSemibold]];
    }
    NSSize sz = symbol ? symbol.size : [s sizeWithAttributes:attrs];
    NSUInteger w = ceil(sz.width)+12, h = ceil(sz.height)+6;
    t = rasterize(w, h, ^{
        if (symbol) [symbol drawAtPoint:NSMakePoint(6,3) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1];
        else [s drawAtPoint:NSMakePoint(6,3) withAttributes:attrs];
    });
    if (t) [labels setObject:t forKey:key cost:w*h*4];
    return t;
}

// One horizontal strip per combat font, including padding for linear filtering.
typedef struct {
    id<MTLTexture> texture;
    float advance, cell;
    uint8_t first, count;
} Atlas;
static Atlas hud[27];

static void prepareHUD(void) {
    for (int size = 13; size <= 26; size++) {
        if (size > 16 && size != 22 && size != 26) continue;
        BOOL digits = size >= 22;
        NSFont *font = digits ? [NSFont monospacedDigitSystemFontOfSize:size*2 weight:NSFontWeightBold]
                              : [NSFont monospacedSystemFontOfSize:size*2 weight:NSFontWeightBold];
        NSDictionary *attrs = @{NSFontAttributeName:font, NSForegroundColorAttributeName:NSColor.whiteColor};
        NSSize sz = [@"0" sizeWithAttributes:attrs];
        NSUInteger w = ceil(sz.width)+12, h = ceil(sz.height)+6;
        Atlas *a = &hud[size];
        a->advance = (sz.width + (digits ? 0 : 1.65)) * .5;
        a->cell = w * .5;
        a->first = digits ? '0' : ' ';
        a->count = digits ? 10 : 'Z' - ' ' + 2;
        a->texture = rasterize(w * a->count, h, ^{
            for (int i = 0; i < a->count; i++) {
                unichar c = a->first + i;
                if (c == 'Z' + 1) c = 0x2212;
                NSString *s = [NSString stringWithCharacters:&c length:1];
                [s drawAtPoint:NSMakePoint(i*w+6,3) withAttributes:attrs];
            }
        });
    }
    for (NSString *name in @[@"person.2.fill", @"shield.fill", @"bolt.fill", @"pause.fill"]) {
        glyph(name, (Panel){.style=5, .size=[name isEqualToString:@"pause.fill"] ? 20 : 19});
    }
}

// Return zero for any unsupported run so localized or mixed-case labels use AppKit.
static size_t layoutHUD(Panel *p, const uint8_t *text, uint8_t *cells, id<MTLTexture> *texture) {
    if (!p->length || p->length > 64 || p->size < 13 || p->size > 26) return 0;
    if (p->style != (p->size >= 22 ? 2 : 4)) return 0;
    Atlas *a = &hud[(int)p->size];
    if (!a->texture) return 0;
    size_t n = 0;
    for (size_t i = 0; i < p->length; i++) {
        unsigned c = text[i];
        if (c == 0xe2 && i+2 < p->length && text[i+1] == 0x88 && text[i+2] == 0x92) {
            c = 'Z' + 1;
            i += 2;
        } else if (c > 'Z') return 0;
        if (c < a->first || c >= a->first + a->count) return 0;
        cells[n++] = c - a->first;
    }
    *texture = a->texture;
    p->w = a->cell;
    p->h = a->texture.height * .5f;
    p->style = 7;
    p->angle = a->advance;
    p->radius = 1.f / a->count;
    return n;
}

static void drawOverlays(id<MTLRenderCommandEncoder> enc, const Panel *panels, size_t total,
                         const uint8_t *text, size_t length) {
    [enc setRenderPipelineState:overlay];
    [enc setDepthStencilState:nil];
    uint8_t cells[64] = {0};
    [enc setVertexBytes:cells length:sizeof cells atIndex:2];
    for (size_t i=0;i<total;i++) {
        Panel p=panels[i];
        id<MTLTexture> texture = blank;
        size_t instances = 1;
        if (p.style) {
            if (p.length>length) break;
            size_t n = layoutHUD(&p, text, cells, &texture);
            if (n) {
                [enc setVertexBytes:cells length:n atIndex:2];
                instances = n;
            } else {
                NSString *s = [[NSString alloc] initWithBytes:text length:p.length encoding:NSUTF8StringEncoding];
                texture=glyph(s,p);
                p.w=texture.width*.5;
                p.h=texture.height*.5;
            }
            text+=p.length;
            length-=p.length;
            float width = p.w + (instances-1) * p.angle;
            p.x-=p.align==1?width*.5:(p.align==2?width:3);
            p.y-=p.h*.5;
        }
        [enc setVertexBytes:&p length:sizeof p atIndex:0];
        [enc setFragmentBytes:&p length:sizeof p atIndex:0];
        [enc setFragmentTexture:texture atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6 instanceCount:instances];
    }
}

// Compact the visible indices on device. Each model and detail level has a
// separate indirect draw count. Shadow visibility is independent of the camera.
static void prepareMeshes(id<MTLCommandBuffer> cb, size_t slot, size_t count, const Camera *cam) {
    // Reserve one slot per input for each possible LOD/pass. The GPU
    // still chooses visibility and LOD, without a readback or a huge sparse grid.
    memset(capacity,0,sizeof capacity);
    Instance *items = buffers[slot].contents;
    for (size_t j=0; j<count; j++) {
        uint32_t kind=items[j].kind;
        if (kind>16+PartCount) continue;
        uint32_t part=kind<17 ? 0 : kind-16;
        capacity[part]++;
        if (part) items[j].color=(items[j].color & 0xf8ffffff) | (spans[part-1][2]<<24);
    }
    uint32_t base=0;
    size_t size = sizeof(uint32_t)*2*Levels*count;
    if (visible[slot].length < size)
        visible[slot] = [gpu newBufferWithLength:size + 262144 options:MTLResourceStorageModePrivate];
    MTLDrawIndexedPrimitivesIndirectArguments *a = arguments[slot].contents;
    for (int i=0; i<2*drawGroups; i++) {
        int k = i%drawGroups;
        a[i] = (MTLDrawIndexedPrimitivesIndirectArguments){
            k ? spans[k-1][1] : 240, 0, k ? spans[k-1][0] : 0, 0, base};
        base+=capacity[k ? (k-1)%PartCount+1 : 0];
    }
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:classify];
    [enc setBuffer:buffers[slot] offset:0 atIndex:0];
    [enc setBuffer:arguments[slot] offset:0 atIndex:1];
    [enc setBuffer:visible[slot] offset:0 atIndex:2];
    [enc setBytes:cam length:sizeof *cam atIndex:3];
    uint32_t parts=PartCount;
    [enc setBuffer:metadata offset:0 atIndex:5];
    [enc setBytes:&parts length:sizeof parts atIndex:4];
    [enc dispatchThreads:MTLSizeMake(count,1,1) threadsPerThreadgroup:MTLSizeMake(128,1,1)];
    [enc endEncoding];
}

static void drawSolids(id<MTLRenderCommandEncoder> enc, size_t slot, BOOL shadow) {
    [enc setVertexBuffer:vertices offset:0 atIndex:3];
    [enc setVertexBuffer:visible[slot] offset:0 atIndex:4];
    for (int k=0;k<drawGroups;k++) if ((!k || (k-1)%PartCount!=134-17) && capacity[k ? (k-1)%PartCount+1 : 0])
        [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle
            indexType:k ? MTLIndexTypeUInt32 : MTLIndexTypeUInt16
            indexBuffer:k ? meshIndices : grid indexBufferOffset:0 indirectBuffer:arguments[slot]
            indirectBufferOffset:(k+(shadow ? drawGroups : 0))*sizeof(MTLDrawIndexedPrimitivesIndirectArguments)];
}

static id<MTLTexture> target(NSUInteger w, NSUInteger h, MTLPixelFormat format, MTLTextureUsage usage) {
    MTLTextureDescriptor *d=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:w height:h mipmapped:NO];
    d.storageMode=MTLStorageModePrivate;
    d.usage=usage;
    return [gpu newTextureWithDescriptor:d];
}

static MTLRenderPassDescriptor *scenePass(NSUInteger w, NSUInteger h) {
    static unsigned quality=0, pressure=0, calm=0;
    static NSUInteger ow=0, oh=0;
    float ms=atomic_load(&lastGPU);
    pressure = ms>15.0 ? pressure+1 : 0;
    calm = ms>0 && ms<9.4 ? calm+1 : 0;
    if (pressure>=7 && quality<3) { quality++; pressure=0; }
    if (calm>=150 && quality>0) { quality--; calm=0; }
    if (w!=ow || h!=oh) { quality=w*h>5500000 ? 1:0; ow=w; oh=h; sceneColor=nil; }
    NSUInteger sw=w*(100-quality*10)/100, sh=h*(100-quality*10)/100;
    if (sceneColor.width!=sw || sceneColor.height!=sh) {
        scaler=nil;
        enlarged=nil;
        if (quality && [MTLFXSpatialScalerDescriptor supportsDevice:gpu]) {
            MTLFXSpatialScalerDescriptor *d=[MTLFXSpatialScalerDescriptor new];
            d.inputWidth=sw; d.inputHeight=sh;
            d.outputWidth=w; d.outputHeight=h;
            d.colorTextureFormat=MTLPixelFormatRGBA16Float;
            d.outputTextureFormat=MTLPixelFormatRGBA16Float;
            d.colorProcessingMode=MTLFXSpatialScalerColorProcessingModeHDR;
            scaler=[d newSpatialScalerWithDevice:gpu];
            if (scaler) enlarged=target(w,h,MTLPixelFormatRGBA16Float,MTLTextureUsageShaderRead|scaler.outputTextureUsage);
        }
        sceneColor=target(sw,sh,MTLPixelFormatRGBA16Float,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead|scaler.colorTextureUsage);
        sceneDepth=target(sw,sh,MTLPixelFormatDepth32Float,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead);
    }
    MTLRenderPassDescriptor *p=[MTLRenderPassDescriptor renderPassDescriptor];
    p.colorAttachments[0].texture=sceneColor;
    p.colorAttachments[0].loadAction=MTLLoadActionDontCare;
    p.colorAttachments[0].storeAction=MTLStoreActionStore;
    p.depthAttachment.texture=sceneDepth;
    p.depthAttachment.loadAction=MTLLoadActionClear;
    p.depthAttachment.storeAction=MTLStoreActionStore;
    p.depthAttachment.clearDepth=1;
    return p;
}

static unsigned effectVertices(const Instance *m, const Camera *cam) {
    if (m->kind == 2) return 240;
    if (m->kind == 7 && cam->shimmer>.2f && m->size[0]>1.15f)
        return cam->shimmer>.65f ? 198 : 78;
    return 6;
}

static void render(const Camera *cam, const Instance *instances, size_t count,
                   const Instance *effects, size_t effectCount,
                   const Panel *panels, size_t total, const uint8_t *text, size_t length);

void dawn_draw(const Camera *cam,const Instance *instances,size_t count,
               const Instance *effects,size_t effectCount,const Panel *panels,size_t total,
               const uint8_t *text,size_t length,uint64_t cue,uint64_t extra,float volume,float fx) {
    @autoreleasepool {
        atomic_store(&scoreGain,volume);
        atomic_store(&effectsGain, fx);
        if (cue && fx > 0) atomic_fetch_or(&triggers[0], cue);
        if (extra && fx > 0) atomic_fetch_or(&triggers[1], extra);
        if (window.miniaturized || count==0) return;
        // MetalKit acquires a fresh drawable for each synchronous draw call.
        // The Blood slices are borrowed until this function returns.
        events.renderFrame = ^{
            render(cam, instances, count, effects, effectCount, panels, total, text, length);
        };
        [view draw];
        events.renderFrame = nil;
    }
}

static void render(const Camera *cam, const Instance *instances, size_t count,
                   const Instance *effects, size_t effectCount,
                   const Panel *panels, size_t total, const uint8_t *text, size_t length) {
    @autoreleasepool {
        dispatch_semaphore_wait(inflight,DISPATCH_TIME_FOREVER);
        MTLRenderPassDescriptor *pass = view.currentRenderPassDescriptor;
        id<CAMetalDrawable> drawable = view.currentDrawable;
        if (!pass || !drawable) {
            dispatch_semaphore_signal(inflight);
            return;
        }
        size_t index = frameID++ % 3;
        size_t bytes = (count + effectCount) * sizeof(Instance);
        if (buffers[index].length < bytes) {
            buffers[index] = [gpu newBufferWithLength:MAX(bytes + 65536, 8192 * sizeof(Instance))
                options:MTLResourceStorageModeShared];
        }
        Instance *data = buffers[index].contents;
        memcpy(data, instances, count*sizeof(*data));
        if (effectCount) memcpy(data + count, effects, effectCount * sizeof(Instance));
        id<MTLCommandBuffer> cb = [queue commandBuffer];
        prepareMeshes(cb,index,count,cam);
        MTLRenderPassDescriptor *light = [MTLRenderPassDescriptor renderPassDescriptor];
        light.depthAttachment.texture = shadowMap;
        light.depthAttachment.clearDepth = 1;
        light.depthAttachment.loadAction = MTLLoadActionClear;
        light.depthAttachment.storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:light];
        [enc setDepthStencilState:testDepth];
        [enc setRenderPipelineState:shadowPass];
        [enc setVertexBuffer:buffers[index] offset:0 atIndex:0];
        [enc setVertexBytes:cam length:sizeof *cam atIndex:1];
        [enc setDepthBias:1.1 slopeScale:1.4 clamp:.005];
        drawSolids(enc,index,YES);
        [enc endEncoding];
        MTLRenderPassDescriptor *scene=scenePass(drawable.texture.width,drawable.texture.height);
        enc = [cb renderCommandEncoderWithDescriptor:scene];
        MTLViewport viewport = {0, 0, sceneColor.width, sceneColor.height, 0, 1};
        [enc setViewport:viewport];
        [enc setRenderPipelineState:sky];
        [enc setFragmentBytes:cam length:sizeof *cam atIndex:1];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
        [enc setRenderPipelineState:world];
        [enc setDepthStencilState:testDepth];
        [enc setVertexBuffer:buffers[index] offset:0 atIndex:0];
        [enc setVertexBytes:cam length:sizeof *cam atIndex:1];
        [enc setFragmentTexture:shadowMap atIndex:0];
        [enc setFragmentTexture:finishes atIndex:1];
        // Limit dynamic lighting to the four strongest local fireballs.
        struct { float pos[4], color[4]; } lights[4] = {0};
        for (size_t i = 0; i < effectCount; i++) {
            const Instance *e = &effects[i];
            if (e->kind != 7) continue;
            float energy = e->glow * e->size[0] * 1.6f;
            if (energy <= lights[3].pos[3]) continue;
            int n = 3;
            while (n > 0 && energy > lights[n-1].pos[3]) {
                lights[n] = lights[n-1];
                n--;
            }
            memcpy(lights[n].pos, e->center, sizeof e->center);
            lights[n].pos[3] = energy;
            for (int j=0;j<3;j++) lights[n].color[j]=((e->color>>(16-8*j))&255)/255.f;
        }
        [enc setVertexBytes:lights length:sizeof lights atIndex:2];
        [enc setFragmentBytes:lights length:sizeof lights atIndex:2];
        drawSolids(enc,index,NO);
        if (capacity[134-16] && sceneColor.width>1 && sceneColor.height>1) {
            // Preserve only half resolution colour and depth before drawing
            // refractive surfaces. The translucent effects still run last.
            [enc endEncoding];
            NSUInteger rw=sceneColor.width/2,rh=sceneColor.height/2;
            if (opaque.width!=rw || opaque.height!=rh)
                opaque=target(rw,rh,MTLPixelFormatRGBA16Float,MTLTextureUsageShaderWrite|MTLTextureUsageShaderRead);
            id<MTLComputeCommandEncoder> resolve=[cb computeCommandEncoder];
            [resolve setComputePipelineState:riverResolve];
            [resolve setTexture:sceneColor atIndex:0];
            [resolve setTexture:sceneDepth atIndex:1];
            [resolve setTexture:opaque atIndex:2];
            [resolve dispatchThreads:MTLSizeMake(rw,rh,1) threadsPerThreadgroup:MTLSizeMake(16,8,1)];
            [resolve endEncoding];
            scene.colorAttachments[0].loadAction=MTLLoadActionLoad;
            scene.depthAttachment.loadAction=MTLLoadActionLoad;
            enc=[cb renderCommandEncoderWithDescriptor:scene];
            [enc setViewport:viewport];
            [enc setRenderPipelineState:river];
            [enc setDepthStencilState:testDepth];
            [enc setVertexBuffer:buffers[index] offset:0 atIndex:0];
            [enc setVertexBytes:cam length:sizeof *cam atIndex:1];
            [enc setVertexBytes:lights length:sizeof lights atIndex:2];
            [enc setVertexBuffer:vertices offset:0 atIndex:3];
            [enc setVertexBuffer:visible[index] offset:0 atIndex:4];
            [enc setFragmentBytes:cam length:sizeof *cam atIndex:1];
            [enc setFragmentTexture:opaque atIndex:0];
            [enc setFragmentTexture:currents atIndex:1];
            [enc setFragmentTexture:shadowMap atIndex:2];
            uint32_t steps=sceneColor.width>3200 || atomic_load(&lastGPU)>14.8f ? 5:9;
            [enc setFragmentBytes:&steps length:sizeof steps atIndex:3];
            for(int lod=0;lod<Levels;lod++)
                [enc drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexType:MTLIndexTypeUInt32
                    indexBuffer:meshIndices indexBufferOffset:0 indirectBuffer:arguments[index]
                    indirectBufferOffset:(134-16+lod*PartCount)*sizeof(MTLDrawIndexedPrimitivesIndirectArguments)];
        }
        if (effectCount) {
            [enc setRenderPipelineState:particles];
            [enc setDepthStencilState:readDepth];
            // Split at domes instead of sorting translucent effects out of blend order.
            for (size_t start = 0, end; start < effectCount; start = end) {
                unsigned n = effectVertices(effects+start,cam);
                end = start + 1;
                while (end < effectCount && effectVertices(effects+end,cam) == n) end++;
                [enc setVertexBufferOffset:(count + start) * sizeof(Instance) atIndex:0];
                [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:n
                    instanceCount:end - start];
            }
        }
        [enc endEncoding];
        if (scaler) {
            scaler.colorTexture=sceneColor;
            scaler.outputTexture=enlarged;
            [scaler encodeToCommandBuffer:cb];
        }
        enc = [cb renderCommandEncoderWithDescriptor:pass];
        [enc setRenderPipelineState:finish];
        [enc setFragmentTexture:enlarged ?: sceneColor atIndex:0];
        [enc setFragmentTexture:sceneDepth atIndex:1];
        [enc setFragmentBytes:cam length:sizeof *cam atIndex:1];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:6];
        [enc setVertexBytes:cam length:sizeof *cam atIndex:1];
        drawOverlays(enc,panels,total,text,length);
        [enc endEncoding];
        [cb presentDrawable:drawable];
        [cb addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
            atomic_store(&lastGPU,(float)(1000*(buffer.GPUEndTime-buffer.GPUStartTime)));
            if (buffer.error) NSLog(@"Metal: %@",buffer.error);
            dispatch_semaphore_signal(inflight);
        }];
        [cb commit];
    }
}
