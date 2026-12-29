// macOS tells only its own programs what is playing. So Notch Hub starts the perl that comes with macOS and has it
// load this library. MediaRemote is not a public interface: a macOS update can break this.
#import "MediaBridge.h"
#import <Foundation/Foundation.h>
#import <dlfcn.h>

static void (*registerForNotices)(dispatch_queue_t);
static void (*getInfo)(dispatch_queue_t, void (^)(NSDictionary *));
static void (*getIsPlaying)(dispatch_queue_t, void (^)(Boolean));
static void (*getClient)(dispatch_queue_t, void (^)(id));
static Boolean (*sendCommand)(int, id);
static void (*setElapsed)(double);

static NSData *lastCover;
static NSString *lastLine;

static void print(NSDictionary *values) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:values options:NSJSONWritingSortedKeys error:nil];
    NSString *line = json ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : @"{}";
    if ([line isEqualToString:lastLine]) return;
    lastLine = line;
    puts(line.UTF8String);
    fflush(stdout);
}

static void report(void) {
    dispatch_queue_t main = dispatch_get_main_queue();
    getInfo(main, ^(NSDictionary *info) {
        getIsPlaying(main, ^(Boolean isPlaying) {
            getClient(main, ^(id client) {
                id (^value)(NSString *, Class) = ^id(NSString *name, Class kind) {
                    id found = info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]];
                    return [found isKindOfClass:kind] ? found : nil;
                };
                NSString *title = value(@"Title", NSString.class);
                if (title.length == 0) { lastCover = nil; print(@{}); return; }
                NSMutableDictionary *values = [@{@"title": title, @"playing": @(isPlaying != 0)} mutableCopy];
                values[@"artist"] = value(@"Artist", NSString.class);
                for (NSArray *pair in @[@[@"duration", @"Duration"], @[@"elapsed", @"ElapsedTime"], @[@"rate", @"PlaybackRate"]]) {
                    NSNumber *number = value(pair[1], NSNumber.class);
                    if (number && isfinite(number.doubleValue)) values[pair[0]] = number;
                }
                NSDate *date = value(@"Timestamp", NSDate.class);
                if (date) values[@"timestamp"] = @(date.timeIntervalSince1970);
                if ([client respondsToSelector:@selector(displayName)]) {
                    id name = [client valueForKey:@"displayName"];
                    if ([name isKindOfClass:NSString.class]) values[@"app"] = name;
                }
                // The picture is large, so it is sent only when it changes.
                NSData *cover = value(@"ArtworkData", NSData.class);
                values[@"hasCover"] = @(cover.length > 0);
                if (cover.length > 0 && ![cover isEqualToData:lastCover]) values[@"cover"] = [cover base64EncodedStringWithOptions:0];
                lastCover = cover;
                print(values);
            });
        });
    });
}

static void obey(NSString *line) {
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    if ([words[0] isEqualToString:@"toggle"]) sendCommand(2, nil);
    else if ([words[0] isEqualToString:@"next"]) sendCommand(4, nil);
    else if ([words[0] isEqualToString:@"previous"]) sendCommand(5, nil);
    else if ([words[0] isEqualToString:@"seek"] && words.count == 2) setElapsed(words[1].doubleValue);
}

void media_bridge_main(void) {
    void *library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!library) exit(1);
    registerForNotices = dlsym(library, "MRMediaRemoteRegisterForNowPlayingNotifications");
    getInfo = dlsym(library, "MRMediaRemoteGetNowPlayingInfo");
    getIsPlaying = dlsym(library, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    getClient = dlsym(library, "MRMediaRemoteGetNowPlayingClient");
    sendCommand = dlsym(library, "MRMediaRemoteSendCommand");
    setElapsed = dlsym(library, "MRMediaRemoteSetElapsedTime");
    if (!registerForNotices || !getInfo || !getIsPlaying || !getClient || !sendCommand || !setElapsed) exit(1);

    registerForNotices(dispatch_get_main_queue());
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { report(); }];
    }
    report();

    // The app writes commands here. When the app is gone the input ends, and so does this program.
    [NSThread detachNewThreadWithBlock:^{
        char buffer[256];
        while (fgets(buffer, sizeof buffer, stdin)) {
            NSString *line = [@(buffer) stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
            dispatch_async(dispatch_get_main_queue(), ^{ obey(line); });
        }
        exit(0);
    }];
    while (true) CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1e9, false);
}
