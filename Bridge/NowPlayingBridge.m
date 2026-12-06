// NowPlayingBridge: reads and controls macOS "Now Playing" (any app or website) via MediaRemote.
// macOS limits MediaRemote to Apple-signed processes, so NotchIsland loads this library inside
// /usr/bin/perl and talks to it over stdout (JSON lines) and argv (commands).
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <CommonCrypto/CommonDigest.h>

typedef void (*GetInfoFn)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*GetPidFn)(dispatch_queue_t, void (^)(int));
typedef void (*GetPlayingFn)(dispatch_queue_t, void (^)(Boolean));
typedef void (*RegisterFn)(dispatch_queue_t);
typedef Boolean (*SendFn)(int, NSDictionary *);
typedef void (*SetElapsedFn)(double);

static void *mr(void) {
    static void *h;
    if (!h) h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    return h;
}

static NSString *artDir(void) {
    NSString *d = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/app.notchisland.NotchIsland/art"];
    [[NSFileManager defaultManager] createDirectoryAtPath:d withIntermediateDirectories:YES attributes:nil error:nil];
    return d;
}

static NSString *saveArtwork(NSData *data) {
    if (data.length == 0) return @"";
    unsigned char md[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, md);
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < 8; i++) [hex appendFormat:@"%02x", md[i]];
    NSString *path = [artDir() stringByAppendingPathComponent:[hex stringByAppendingString:@".img"]];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) [data writeToFile:path atomically:YES];
    return path;
}

static void emit(void) {
    GetInfoFn info = (GetInfoFn)dlsym(mr(), "MRMediaRemoteGetNowPlayingInfo");
    GetPidFn pid = (GetPidFn)dlsym(mr(), "MRMediaRemoteGetNowPlayingApplicationPID");
    GetPlayingFn playing = (GetPlayingFn)dlsym(mr(), "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    dispatch_queue_t q = dispatch_get_global_queue(QOS_CLASS_UTILITY, 0);
    info(q, ^(NSDictionary *d) {
        pid(q, ^(int p) {
            playing(q, ^(Boolean isPlaying) {
                NSMutableDictionary *o = [NSMutableDictionary dictionary];
                o[@"title"] = d[@"kMRMediaRemoteNowPlayingInfoTitle"] ?: @"";
                o[@"artist"] = d[@"kMRMediaRemoteNowPlayingInfoArtist"] ?: @"";
                o[@"album"] = d[@"kMRMediaRemoteNowPlayingInfoAlbum"] ?: @"";
                o[@"duration"] = d[@"kMRMediaRemoteNowPlayingInfoDuration"] ?: @0;
                o[@"elapsed"] = d[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] ?: @0;
                o[@"rate"] = d[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] ?: @(-1);   // -1 = not reported
                NSDate *ts = d[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                o[@"timestamp"] = @(ts ? ts.timeIntervalSince1970 : NSDate.date.timeIntervalSince1970);
                o[@"playing"] = @(isPlaying);
                o[@"pid"] = @(p);
                NSString *bundle = [NSRunningApplication runningApplicationWithProcessIdentifier:p].bundleIdentifier;
                o[@"bundle"] = bundle ?: @"";
                o[@"artwork"] = saveArtwork(d[@"kMRMediaRemoteNowPlayingInfoArtworkData"]);
                NSData *json = [NSJSONSerialization dataWithJSONObject:o options:0 error:nil];
                if (json) {
                    @synchronized ([NSFileHandle class]) {
                        fwrite(json.bytes, 1, json.length, stdout);
                        fputc('\n', stdout);
                        fflush(stdout);
                    }
                }
            });
        });
    });
}

/// Streams one JSON line per change (and every 2 s as a heartbeat). Never returns.
void np_stream(void) {
    RegisterFn reg = (RegisterFn)dlsym(mr(), "MRMediaRemoteRegisterForNowPlayingNotifications");
    reg(dispatch_get_main_queue());
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    for (NSString *n in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                          @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                          @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [nc addObserverForName:n object:nil queue:nil usingBlock:^(NSNotification *note) { emit(); }];
    }
    [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t) { emit(); }];
    emit();
    CFRunLoopRun();
}

/// Sends one command from the NP_CMD environment variable: "toggle", "play", "pause", "next", "previous", "seek:<seconds>".
void np_send(void) {
    const char *raw = getenv("NP_CMD");
    if (!raw) return;
    NSString *cmd = @(raw);
    if ([cmd hasPrefix:@"seek:"]) {
        SetElapsedFn seek = (SetElapsedFn)dlsym(mr(), "MRMediaRemoteSetElapsedTime");
        if (seek) seek([[cmd substringFromIndex:5] doubleValue]);
        return;
    }
    NSDictionary *map = @{@"play": @0, @"pause": @1, @"toggle": @2, @"next": @4, @"previous": @5};
    NSNumber *c = map[cmd];
    SendFn send = (SendFn)dlsym(mr(), "MRMediaRemoteSendCommand");
    if (c && send) send(c.intValue, nil);
    usleep(100000);
}
