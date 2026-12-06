// VizScreenTap - runs inside apps. Taps the audio the app renders to the
// speaker, does a 2048-pt FFT, folds it into 64 log-spaced bands (0...255) and
// ships them to SpringBoard through Darwin notify *state* (8 bands per uint64),
// so no IPC library is needed and it works from inside the app sandbox.
//
// Taps:  RemoteIO / VoiceProcessingIO units (AudioComponentInstanceNew, AUGraph)
//        AudioQueue output queues (official AudioQueueProcessingTap)
// Not covered: AVPlayer-based apps (Apple Music, Podcasts, Safari, ...) because
//        their audio is rendered out-of-process in mediaserverd / audiomxd.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <Accelerate/Accelerate.h>
#import <notify.h>
#import <stdatomic.h>
#import <time.h>
#import "VZSShared.h"

#define VZLOG(fmt, ...) NSLog(@"[VizScreen] " fmt, ##__VA_ARGS__)

#define FFT_LOG2N 11
#define FFT_N     (1 << FFT_LOG2N)
#define RING_N    8192

static float                gRing[RING_N];
static _Atomic uint64_t     gWritePos;
static _Atomic bool         gTimerRunning;
static _Atomic uint64_t     gLastKick;
static dispatch_queue_t     gQueue;
static dispatch_source_t    gTimer;
static FFTSetup             gSetup;
static float                gWindow[FFT_N];
static double               gSampleRate = 44100;
static int                  gBandTok[VZS_N_TOKENS];
static int                  gEnabledTok;
static NSMutableSet        *gUnits;

static uint64_t vzs_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000ULL; }

#pragma mark - analyser

static void vzs_publish(const uint8_t *bands) {
    for (int t = 0; t < VZS_N_TOKENS; t++) {
        uint64_t v = 0;
        for (int j = 0; j < 8; j++) v |= (uint64_t)bands[t * 8 + j] << (8 * j);
        notify_set_state(gBandTok[t], v);
    }
    notify_post(VZS_FRAME_NOTIFY);
    static BOOL logged;
    if (!logged) { logged = YES; VZLOG(@"%@: first publish (bands[8]=%u)", NSProcessInfo.processInfo.processName, bands[8]); }
}

static void vzs_stop(void) {              // gQueue only
    if (gTimer) { dispatch_source_cancel(gTimer); gTimer = NULL; }
    atomic_store(&gTimerRunning, false);
}

static void vzs_tick(void) {              // gQueue only
    static uint64_t lastWp = 0;
    static int idle = 0;

    uint64_t en = 0; notify_get_state(gEnabledTok, &en);
    if (!en) { VZLOG(@"%@: enabled token is 0, stopping", NSProcessInfo.processInfo.processName); vzs_stop(); return; }

    uint64_t wp = atomic_load_explicit(&gWritePos, memory_order_acquire);
    if (wp == lastWp) idle++; else { idle = 0; lastWp = wp; }

    uint8_t bands[VZS_N_BANDS];
    if (idle > 6 || wp < FFT_N) {          // no samples arriving -> flatten, then stop
        memset(bands, 0, sizeof bands);
        vzs_publish(bands);
        if (idle > 45) { vzs_stop(); idle = 0; }
        return;
    }

    float in[FFT_N], re[FFT_N / 2], im[FFT_N / 2], mags[FFT_N / 2];
    uint64_t start = wp - FFT_N;
    for (int i = 0; i < FFT_N; i++) in[i] = gRing[(start + i) & (RING_N - 1)];
    vDSP_vmul(in, 1, gWindow, 1, in, 1, FFT_N);

    DSPSplitComplex sc = { re, im };
    vDSP_ctoz((const DSPComplex *)in, 2, &sc, 1, FFT_N / 2);
    vDSP_fft_zrip(gSetup, &sc, 1, FFT_LOG2N, kFFTDirection_Forward);
    vDSP_zvabs(&sc, 1, mags, 1, FFT_N / 2);
    float scale = 2.0f / FFT_N;            // -> amplitude of a sine, full scale = 1.0
    vDSP_vsmul(mags, 1, &scale, mags, 1, FFT_N / 2);

    double binHz = gSampleRate / FFT_N;
    double fLo = 40.0, fHi = MIN(16000.0, gSampleRate * 0.5 * 0.95);
    for (int i = 0; i < VZS_N_BANDS; i++) {
        double e0 = fLo * pow(fHi / fLo, (double)i / VZS_N_BANDS);
        double e1 = fLo * pow(fHi / fLo, (double)(i + 1) / VZS_N_BANDS);
        double fc = sqrt(e0 * e1), b0 = e0 / binHz, b1 = e1 / binHz;
        float a = 0;
        if (b1 - b0 < 1.0) {               // narrow low bands: interpolate instead of repeating a bin
            double pos = fc / binHz; int k = (int)pos; double fr = pos - k;
            a = (float)(mags[k] * (1 - fr) + mags[k + 1] * fr);
        } else {
            for (int k = (int)ceil(b0); k <= (int)floor(b1); k++) a = MAX(a, mags[k]);
        }
        float db = 20.0f * log10f(a + 1e-7f) + 3.0f * (float)log2(fc / 150.0);   // +3 dB/oct tilt
        float n = (db + 75.0f) / 75.0f;
        bands[i] = (uint8_t)(MAX(0.0f, MIN(1.0f, n)) * 255.0f);
    }
    vzs_publish(bands);
}

static void vzs_start(void) {             // gQueue only
    if (atomic_load(&gTimerRunning)) return;
    uint64_t en = 0; notify_get_state(gEnabledTok, &en);
    if (!en) { VZLOG(@"%@: audio seen but enabled token is 0", NSProcessInfo.processInfo.processName); return; }
    double sr = [[AVAudioSession sharedInstance] sampleRate];
    gSampleRate = sr > 8000 ? sr : 44100;
    VZLOG(@"%@: analyser started (sr=%.0f)", NSProcessInfo.processInfo.processName, gSampleRate);
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, gQueue);
    dispatch_source_set_timer(gTimer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 45, NSEC_PER_MSEC);
    dispatch_source_set_event_handler(gTimer, ^{ vzs_tick(); });
    atomic_store(&gTimerRunning, true);
    dispatch_resume(gTimer);
}

// called from audio threads: cheap, lock-free, at most one wake-up check per 500 ms
static void vzs_kick(void) {
    if (atomic_load_explicit(&gTimerRunning, memory_order_relaxed)) return;
    uint64_t now = vzs_ms(), last = atomic_load(&gLastKick);
    if (now - last < 500 || !atomic_compare_exchange_strong(&gLastKick, &last, now)) return;
    dispatch_async(gQueue, ^{ vzs_start(); });
}

#pragma mark - sample intake

static inline float vzs_sample(const void *d, UInt32 idx, UInt32 bps) {
    float v = bps == 4 ? ((const float *)d)[idx] : ((const SInt16 *)d)[idx] / 32768.0f;
    return (v > -4.0f && v < 4.0f) ? v : 0.0f;       // also kills NaN/Inf
}

static void vzs_push_abl(const AudioBufferList *abl, UInt32 frames) {
    if (!abl || !abl->mNumberBuffers || !frames || frames > RING_N / 2) return;
    const AudioBuffer *b0 = &abl->mBuffers[0];
    if (!b0->mData || !b0->mNumberChannels) return;

    UInt32 ch  = b0->mNumberChannels;
    UInt32 bps = b0->mDataByteSize / frames / ch;       // 4 = float32, 2 = int16
    if (bps != 4 && bps != 2) return;
    BOOL nonInter = abl->mNumberBuffers > 1;
    UInt32 nmix = nonInter ? MIN(abl->mNumberBuffers, 2u) : MIN(ch, 2u);
    if (nonInter) for (UInt32 c = 0; c < nmix; c++) if (!abl->mBuffers[c].mData) return;

    static BOOL loggedFirst;
    if (!loggedFirst) { loggedFirst = YES; VZLOG(@"%@: first samples frames=%u bps=%u buffers=%u ch=%u", NSProcessInfo.processInfo.processName, (unsigned)frames, (unsigned)bps, (unsigned)abl->mNumberBuffers, (unsigned)ch); }
    uint64_t pos = atomic_load_explicit(&gWritePos, memory_order_relaxed);
    for (UInt32 f = 0; f < frames; f++) {
        float acc = 0;
        for (UInt32 c = 0; c < nmix; c++)
            acc += nonInter ? vzs_sample(abl->mBuffers[c].mData, f, bps) : vzs_sample(b0->mData, f * ch + c, bps);
        gRing[(pos + f) & (RING_N - 1)] = acc / nmix;
    }
    atomic_store_explicit(&gWritePos, pos + frames, memory_order_release);
    vzs_kick();
}

#pragma mark - RemoteIO / AUGraph tap

static OSStatus vzs_render_notify(void *ref, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                                  UInt32 bus, UInt32 frames, AudioBufferList *io) {
    if (bus == 0 && (*flags & kAudioUnitRenderAction_PostRender) && io) vzs_push_abl(io, frames);
    return noErr;
}

static BOOL vzs_is_output_desc(const AudioComponentDescription *d) {
    return d->componentType == kAudioUnitType_Output &&
           (d->componentSubType == kAudioUnitSubType_RemoteIO || d->componentSubType == kAudioUnitSubType_VoiceProcessingIO);
}

static void vzs_attach(AudioUnit u) {
    if (!u) return;
    NSValue *k = [NSValue valueWithPointer:u];
    @synchronized (gUnits) { if ([gUnits containsObject:k]) return; [gUnits addObject:k]; }
    OSStatus r = AudioUnitAddRenderNotify(u, vzs_render_notify, NULL);
    VZLOG(@"%@: attached render notify to unit %p (status %d)", NSProcessInfo.processInfo.processName, u, (int)r);
}

static void vzs_attach_if_output(AudioUnit u) {
    if (!u) return;
    AudioComponent c = AudioComponentInstanceGetComponent(u);
    AudioComponentDescription d;
    if (c && AudioComponentGetDescription(c, &d) == noErr && vzs_is_output_desc(&d)) vzs_attach(u);
}

%hookf(OSStatus, AudioComponentInstanceNew, AudioComponent comp, AudioComponentInstance *out) {
    OSStatus r = %orig;
    AudioComponentDescription d;
    if (r == noErr && out && *out && AudioComponentGetDescription(comp, &d) == noErr && vzs_is_output_desc(&d))
        vzs_attach(*out);
    return r;
}

// catch units however they were created (AUGraph internals, 3rd-party wrappers, ...)
%hookf(OSStatus, AudioOutputUnitStart, AudioUnit u) {
    vzs_attach_if_output(u);
    return %orig;
}

%hookf(OSStatus, AudioUnitInitialize, AudioUnit u) {
    OSStatus r = %orig;
    if (r == noErr) vzs_attach_if_output(u);
    return r;
}

%hookf(OSStatus, AudioComponentInstanceDispose, AudioComponentInstance inst) {
    if (inst) @synchronized (gUnits) { [gUnits removeObject:[NSValue valueWithPointer:inst]]; }
    return %orig;
}

%hookf(OSStatus, AUGraphInitialize, AUGraph g) {
    OSStatus r = %orig;
    UInt32 n = 0;
    if (r == noErr && AUGraphGetNodeCount(g, &n) == noErr) {
        for (UInt32 i = 0; i < n; i++) {
            AUNode node; AudioComponentDescription d; AudioUnit u = NULL;
            if (AUGraphGetIndNode(g, i, &node) == noErr && AUGraphNodeInfo(g, node, &d, &u) == noErr && u && vzs_is_output_desc(&d))
                vzs_attach(u);
        }
    }
    return r;
}

#pragma mark - AVAudioEngine (attach to its output node, no tap installed so it can't clash with the app)

%hook AVAudioEngine
- (BOOL)startAndReturnError:(NSError **)error {
    BOOL ok = %orig;
    if (ok) {
        @try { vzs_attach(self.outputNode.audioUnit); } @catch (NSException *e) {}
    }
    return ok;
}
%end

#pragma mark - AudioQueue tap (official processing tap)

static void vzs_aq_tap(void *ud, AudioQueueProcessingTapRef tap, UInt32 frames, AudioTimeStamp *ts,
                       AudioQueueProcessingTapFlags *flags, UInt32 *outFrames, AudioBufferList *io) {
    if (AudioQueueProcessingTapGetSourceAudio(tap, frames, ts, flags, outFrames, io) == noErr && *outFrames)
        vzs_push_abl(io, *outFrames);
}

%hookf(OSStatus, AudioQueueNewOutput, const AudioStreamBasicDescription *fmt, AudioQueueOutputCallback cb, void *ud,
       CFRunLoopRef rl, CFStringRef mode, UInt32 flags, AudioQueueRef *outQ) {
    OSStatus r = %orig;
    if (r == noErr && outQ && *outQ) {
        AudioQueueProcessingTapRef tap = NULL; UInt32 maxFrames = 0; AudioStreamBasicDescription tf;
        OSStatus ts = AudioQueueProcessingTapNew(*outQ, vzs_aq_tap, NULL, kAudioQueueProcessingTap_PostEffects, &maxFrames, &tf, &tap); // failure is fine
        VZLOG(@"%@: AudioQueue tap status %d", NSProcessInfo.processInfo.processName, (int)ts);
    }
    return r;
}

#pragma mark - init

%ctor {
    @autoreleasepool {
        if ([[[NSProcessInfo processInfo] processName] isEqualToString:@"SpringBoard"]) return;
        gQueue = dispatch_queue_create("com.miron302.vizscreen.analyser", DISPATCH_QUEUE_SERIAL);
        gUnits = [NSMutableSet new];
        gSetup = vDSP_create_fftsetup(FFT_LOG2N, kFFTRadix2);
        vDSP_hann_window(gWindow, FFT_N, 0);
        for (int t = 0; t < VZS_N_TOKENS; t++) {
            char name[96]; snprintf(name, sizeof name, VZS_BAND_NOTIFY_FMT, t);
            notify_register_check(name, &gBandTok[t]);
        }
        notify_register_check(VZS_ENABLED_NOTIFY, &gEnabledTok);
        VZLOG(@"%@: tap loaded", NSProcessInfo.processInfo.processName);
        %init;
    }
}
