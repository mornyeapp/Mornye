#import "./include/audio_service/AudioServicePlugin.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#import <sys/stat.h>
#if TARGET_OS_IOS
#import <CommonCrypto/CommonDigest.h>
#import <dlfcn.h>
#endif

// If you'd like to help, please see the TODO comments below, then open a
// GitHub issue to announce your intention to work on a particular feature, and
// submit a pull request. We have an open discussion over at issue #10 about
// all things iOS if you'd like to discuss approaches or ask for input. Thank
// you for your support!

static NSHashTable<AudioServicePlugin *> *plugins = nil;
static FlutterMethodChannel *handlerChannel = nil;
static FlutterResult startResult = nil;
static MPRemoteCommandCenter *commandCenter = nil;
static NSMutableDictionary *mediaItem = nil;
static long actionBits = 0;
static NSMutableArray *commands;
static BOOL _controlsUpdated = NO;
static enum AudioProcessingState processingState = ApsIdle;
static BOOL playing = NO;
static NSNumber *position = nil;
static NSNumber *bufferedPosition = nil;
static NSNumber *updateTime = nil;
static NSNumber *speed = nil;
static NSNumber *repeatMode = nil;
static NSNumber *shuffleMode = nil;
static NSNumber *fastForwardInterval = nil;
static NSNumber *rewindInterval = nil;
static MPMediaItemArtwork* artwork = nil;
// The file artwork was read from, reused while that file is unchanged.
static NSString *artworkPath = nil;
static struct stat artworkFile;
static NSMutableDictionary *nowPlayingInfo = nil;
static BOOL nowPlayingPublishPending = NO;
#if TARGET_OS_IOS
static NSString *contentIdentifier = nil;
static NSNumber *playbackQueueIndex = nil;
static NSInteger playbackQueueCount = 0;
static id routeObserver = nil;
static NSUInteger routeGeneration = 0;

// The moving cover the app offers, and the song and cover it belongs to.
static NSString *movingCoverItem = nil;
static NSString *movingCoverArtUri = nil;
static NSString *movingCoverPath = nil;
// An MPMediaItemAnimatedArtwork made from movingCoverFile, for movingCoverKey.
static id movingCover = nil;
static NSString *movingCoverKey = nil;
static struct stat movingCoverFile;
static NSUInteger movingCoverGeneration = 0;

// iOS takes the sender of a song from the signature. CarPlay's full page drops
// it when re-signing left another app ID there, so name this app instead.
static void nameNowPlayingApp(void) {
    // Private calls, looked up by name: without them nothing changes.
    CFTypeRef (*createTask)(CFAllocatorRef) = dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CFTypeRef (*copyEntitlement)(CFTypeRef, CFStringRef, CFErrorRef *) =
        dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    if (!createTask || !copyEntitlement) return;
    CFTypeRef task = createTask(kCFAllocatorDefault);
    if (!task) return;
    id signedID = CFBridgingRelease(copyEntitlement(task, CFSTR("application-identifier"), NULL));
    CFRelease(task);
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier;
    if (![signedID isKindOfClass:[NSString class]] ||
        ![AudioServicePlugin applicationIdentifier:signedID differsFromBundleID:bundleID]) return;

    void *mediaRemote = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!mediaRemote) return;
    void *(*localOrigin)(void) = dlsym(mediaRemote, "MRMediaRemoteGetLocalOrigin");
    void (*setParentApplication)(void *, CFStringRef) = dlsym(mediaRemote, "MRMediaRemoteSetParentApplication");
    if (localOrigin && setParentApplication) {
        setParentApplication(localOrigin(), (__bridge CFStringRef)bundleID);
    }
}
#endif

@implementation AudioServicePlugin {
    FlutterMethodChannel *_channel;
}

#if TARGET_OS_IOS
+ (BOOL)applicationIdentifier:(NSString *)applicationIdentifier differsFromBundleID:(NSString *)bundleID {
    if (!applicationIdentifier.length || !bundleID.length) return NO;
    // The app ID starts with the ten characters of the signing team.
    NSRange dot = [applicationIdentifier rangeOfString:@"."];
    NSString *signedBundleID = dot.location == 10
        ? [applicationIdentifier substringFromIndex:11]
        : applicationIdentifier;
    return ![signedBundleID isEqualToString:bundleID];
}
#endif

+ (void)registerWithRegistrar:(NSObject<FlutterPluginRegistrar>*)registrar {
    @synchronized(self) {
        if (!plugins) {
            plugins = [NSHashTable weakObjectsHashTable];
        }
        AudioServicePlugin *instance = [[AudioServicePlugin alloc] initWithRegistrar:registrar];
        [registrar addMethodCallDelegate:instance channel:instance.channel];
        [plugins addObject:instance];
        if (!handlerChannel) {
            processingState = ApsIdle;
            position = @(0);
            bufferedPosition = @(0);
            long long msSinceEpoch = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
            updateTime = [NSNumber numberWithLongLong: msSinceEpoch];
            speed = [NSNumber numberWithDouble: 1.0];
            repeatMode = @(0);
            shuffleMode = @(0);
            nowPlayingInfo = [NSMutableDictionary new];
            handlerChannel = [FlutterMethodChannel
                methodChannelWithName:@"com.ryanheise.audio_service.handler.methods"
                      binaryMessenger:[registrar messenger]];
            [registrar addMethodCallDelegate:instance channel:handlerChannel];
#if TARGET_OS_IOS
            nameNowPlayingApp();
            for (NSNotificationName name in @[
                NSProcessInfoPowerStateDidChangeNotification,
                UIAccessibilityReduceMotionStatusDidChangeNotification,
            ]) {
                [[NSNotificationCenter defaultCenter] addObserverForName:name
                                                                  object:nil
                                                                   queue:[NSOperationQueue mainQueue]
                                                              usingBlock:^(NSNotification *note) {
                    [AudioServicePlugin prepareMovingCover];
                }];
            }
#endif
        }
    }
}

- (instancetype)initWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar {
    self = [super init];
    NSAssert(self, @"super init cannot be nil");
    _channel = [FlutterMethodChannel
        methodChannelWithName:@"com.ryanheise.audio_service.client.methods"
              binaryMessenger:[registrar messenger]];
    return self;
}

- (FlutterMethodChannel *)channel {
    return _channel;
}

- (void)invokeClientMethod:(NSString *)method arguments:(id _Nullable)arguments {
    for (AudioServicePlugin *plugin in plugins) {
        [plugin.channel invokeMethod:method arguments:arguments];
    }
}

- (void)invokeClientMethod:(NSString *)method arguments:(id _Nullable)arguments result:(FlutterResult)result {
    for (AudioServicePlugin *plugin in plugins) {
        [plugin.channel invokeMethod:method arguments:arguments result:result];
    }
}

#if TARGET_OS_IOS
static BOOL hasCarAudio(void) {
    for (AVAudioSessionPortDescription *port in [AVAudioSession sharedInstance].currentRoute.outputs) {
        if ([port.portType isEqualToString:AVAudioSessionPortCarAudio]) return YES;
    }
    return NO;
}

- (void)scheduleRouteRefresh {
    if (!playing || processingState != ApsReady) return;
    // A route switch can clear the system card after the notification.
    // Coalesce the burst and publish the latest item once the route settles.
    NSUInteger generation = ++routeGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation != routeGeneration || !commandCenter || !mediaItem ||
            !playing || processingState != ApsReady) return;
        if (!hasCarAudio() && [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo.count) return;
        [self updateControls];
        [self updateNowPlayingInfoForce:YES];
    });
}
#endif

- (void)activateCommandCenter {
    //NSLog(@"### activateCommandCenter");
    commandCenter = [MPRemoteCommandCenter sharedCommandCenter];
#if TARGET_OS_IOS
    __weak AudioServicePlugin *weakSelf = self;
    routeObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:AVAudioSessionRouteChangeNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
                    [weakSelf scheduleRouteRefresh];
                }];
#endif
    commands = [NSMutableArray new];
    [commands addObjectsFromArray:@[
        commandCenter.stopCommand,
        commandCenter.pauseCommand,
        commandCenter.playCommand,
        commandCenter.skipBackwardCommand,
        commandCenter.previousTrackCommand,
        commandCenter.nextTrackCommand,
        commandCenter.skipForwardCommand,
        [NSNull null],
        [NSNull null], // changePlaybackPositionCommand, put below
        commandCenter.togglePlayPauseCommand,
        [NSNull null],
        [NSNull null],
        [NSNull null],
        [NSNull null],
        [NSNull null],
        [NSNull null],
        [NSNull null],
        [NSNull null],
        commandCenter.changeRepeatModeCommand,
        [NSNull null],
        [NSNull null],
        commandCenter.changeShuffleModeCommand,
        commandCenter.seekBackwardCommand,
        commandCenter.seekForwardCommand,
        commandCenter.changePlaybackRateCommand,
    ]];
    if (@available(iOS 9.1, macOS 10.12.2, *)) {
        commands[8] = commandCenter.changePlaybackPositionCommand;
    }
    [commandCenter.changePlaybackRateCommand setEnabled:YES];
    [commandCenter.togglePlayPauseCommand setEnabled:YES];
    [commandCenter.togglePlayPauseCommand addTarget:self action:@selector(togglePlayPause:)];
    // TODO: enable more commands
    // Language options
    if (@available(iOS 9.0, macOS 10.12.2, *)) {
        [commandCenter.enableLanguageOptionCommand setEnabled:NO];
        [commandCenter.disableLanguageOptionCommand setEnabled:NO];
    }
    // Rating
    [commandCenter.ratingCommand setEnabled:NO];
    // Feedback
    [commandCenter.likeCommand setEnabled:NO];
    [commandCenter.dislikeCommand setEnabled:NO];
    [commandCenter.bookmarkCommand setEnabled:NO];
}

- (void)handleMethodCall:(FlutterMethodCall*)call result:(FlutterResult)result {
    if ([@"configure" isEqualToString:call.method]) {
        NSDictionary *args = (NSDictionary *)call.arguments;
        NSDictionary *configMap = (NSDictionary *)args[@"config"];
        fastForwardInterval = configMap[@"fastForwardInterval"];
        rewindInterval = configMap[@"rewindInterval"];
        result(@{});
    } else if ([@"setState" isEqualToString:call.method]) {
        NSDictionary *args = (NSDictionary *)call.arguments;
        NSDictionary *stateMap = (NSDictionary *)args[@"state"];
        long long msSinceEpoch;
        if (stateMap[@"updateTime"] != [NSNull null]) {
            msSinceEpoch = [stateMap[@"updateTime"] longLongValue];
        } else {
            msSinceEpoch = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
        }
        actionBits = 0;
        NSArray *controlsArray = stateMap[@"controls"];
        for (int i = 0; i < controlsArray.count; i++) {
            NSDictionary *control = (NSDictionary *)controlsArray[i];
            NSNumber *actionIndex = (NSNumber *)control[@"action"];
            int actionCode = 1 << [actionIndex intValue];
            actionBits |= actionCode;
        }
        NSArray *systemActionsArray = stateMap[@"systemActions"];
        for (int i = 0; i < systemActionsArray.count; i++) {
            NSNumber *actionIndex = (NSNumber *)systemActionsArray[i];
            int actionCode = 1 << [actionIndex intValue];
            actionBits |= actionCode;
        }
        BOOL indexChanged = NO;
#if TARGET_OS_IOS
        BOOL wasReady = playing && processingState == ApsReady;
        NSNumber *index = stateMap[@"queueIndex"];
        if (![index isKindOfClass:[NSNumber class]] || index.integerValue < 0) index = nil;
        indexChanged = index != playbackQueueIndex && ![index isEqual:playbackQueueIndex];
        playbackQueueIndex = index;
#endif
        processingState = [stateMap[@"processingState"] intValue];
        BOOL oldPlaying = playing;
        NSNumber *oldSpeed = speed;
        NSNumber *oldPosition = position;
        playing = [stateMap[@"playing"] boolValue];
        position = stateMap[@"updatePosition"];
        bufferedPosition = stateMap[@"bufferedPosition"];
        speed = stateMap[@"speed"];
        repeatMode = stateMap[@"repeatMode"];
        shuffleMode = stateMap[@"shuffleMode"];
        updateTime = [NSNumber numberWithLongLong: msSinceEpoch];
        if (playing && !commandCenter) {
#if TARGET_OS_IPHONE
            [AVAudioSession sharedInstance];
#endif
            [self activateCommandCenter];
        }
        [self updateControls];
        if (indexChanged || playing != oldPlaying ||
            speed.doubleValue != oldSpeed.doubleValue ||
            position.longLongValue != oldPosition.longLongValue) {
            [self updateNowPlayingInfo];
        }
#if TARGET_OS_IOS
        // CarPlay may already be connected when playback starts.
        if (!playing || processingState != ApsReady) {
            ++routeGeneration;
        } else if (!wasReady) {
            [self scheduleRouteRefresh];
        }
#endif
        result(@{});
    } else if ([@"setQueue" isEqualToString:call.method]) {
        result(@{});
#if TARGET_OS_IOS
    } else if ([@"setQueueCount" isEqualToString:call.method]) {
        NSInteger count = [call.arguments integerValue];
        if (count != playbackQueueCount) {
            playbackQueueCount = count;
            if (commandCenter && mediaItem && processingState != ApsIdle &&
                (playing || [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo.count)) {
                [self updateNowPlayingInfo];
            }
        }
        result(nil);
#endif
    } else if ([@"setMediaItem" isEqualToString:call.method]) {
        NSDictionary *args = (NSDictionary *)call.arguments;
#if TARGET_OS_IOS
        NSString *identifier = [AudioServicePlugin string:args[@"mediaItem"][@"id"]];
        if (!identifier.length) {
            contentIdentifier = nil;
        } else if (![identifier isEqual:mediaItem[@"id"]]) {
            // Local media IDs can contain private file paths or URLs.
            NSData *data = [identifier dataUsingEncoding:NSUTF8StringEncoding];
            unsigned char digest[CC_SHA256_DIGEST_LENGTH];
            CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
            contentIdentifier = [[NSData dataWithBytes:digest length:sizeof(digest)] base64EncodedStringWithOptions:0];
        }
#endif
        mediaItem = args[@"mediaItem"];
        NSString* artUri = mediaItem[@"artUri"];
        NSString* artCacheFilePath = (NSString *)[NSNull null];
        if (![artUri isEqual: [NSNull null]]) {
            NSDictionary* extras = mediaItem[@"extras"];
            if (![extras isEqual: [NSNull null]]) {
                artCacheFilePath = extras[@"artCacheFile"];
            }
        }
        artwork = [self artworkForFile:artCacheFilePath];
        [self updateNowPlayingInfo];
        result(@{});
    } else if ([@"setPlaybackInfo" isEqualToString:call.method]) {
        result(@{});
    } else if ([@"notifyChildrenChanged" isEqualToString:call.method]) {
        result(@{});
    } else if ([@"androidForceEnableMediaButtons" isEqualToString:call.method]) {
        result(@{});
    } else if ([@"refreshNowPlayingInfo" isEqualToString:call.method]) {
        // A foreground video/session change can remove the system card while
        // our metadata cache stays unchanged. Re-publish the current snapshot,
        // but never resurrect a stopped service or activate audio ourselves.
        if (commandCenter && mediaItem && processingState != ApsIdle) {
            [self updateControls];
            [self updateNowPlayingInfoForce:YES];
        }
        result(@{});
#if TARGET_OS_IOS
    } else if ([@"setMovingCover" isEqualToString:call.method]) {
        NSDictionary *args = (NSDictionary *)call.arguments;
        movingCoverItem = [AudioServicePlugin string:args[@"id"]];
        movingCoverArtUri = [AudioServicePlugin string:args[@"artUri"]];
        movingCoverPath = [AudioServicePlugin string:args[@"path"]];
        [AudioServicePlugin prepareMovingCover];
        result(@{});
#endif
    } else if ([@"stopService" isEqualToString:call.method]) {
#if TARGET_OS_IOS
        ++routeGeneration;
        if (routeObserver) {
            [[NSNotificationCenter defaultCenter] removeObserver:routeObserver];
            routeObserver = nil;
        }
        playbackQueueIndex = nil;
#endif
        [commandCenter.changePlaybackRateCommand setEnabled:NO];
        [commandCenter.togglePlayPauseCommand setEnabled:NO];
        [commandCenter.togglePlayPauseCommand removeTarget:nil];
        [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
        // The center holds none of these fields now; the next update sends all.
        nowPlayingPublishPending = NO;
        [nowPlayingInfo removeAllObjects];
        processingState = ApsIdle;
        actionBits = 0;
        [self updateControls];
        _controlsUpdated = NO;
        startResult = nil;
        commandCenter = nil;
        result(@{});
    }
}

- (MPRemoteCommandHandlerStatus) play: (MPRemoteCommandEvent *) event {
    //NSLog(@"play");
    [handlerChannel invokeMethod:@"play" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) pause: (MPRemoteCommandEvent *) event {
    //NSLog(@"pause");
    [handlerChannel invokeMethod:@"pause" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

// Each artwork object is a new Now Playing value, so a media item that
// changes only its duration or tags would read and republish the cover.
- (MPMediaItemArtwork *)artworkForFile:(NSString *)path {
    if (![path isKindOfClass:[NSString class]]) {
        artworkPath = nil;
        return nil;
    }
    char cPath[PATH_MAX];
    struct stat file;
    BOOL known = [path getFileSystemRepresentation:cPath maxLength:sizeof(cPath)] &&
        stat(cPath, &file) == 0;
    if (known && artwork != nil && [path isEqualToString:artworkPath] &&
        file.st_dev == artworkFile.st_dev && file.st_ino == artworkFile.st_ino &&
        file.st_size == artworkFile.st_size &&
        file.st_mtimespec.tv_sec == artworkFile.st_mtimespec.tv_sec &&
        file.st_mtimespec.tv_nsec == artworkFile.st_mtimespec.tv_nsec) {
        return artwork;
    }
    artworkPath = nil;
#if TARGET_OS_IPHONE
    UIImage* artImage = [UIImage imageWithContentsOfFile:path];
#else
    NSImage* artImage = [[NSImage alloc] initWithContentsOfFile:path];
#endif
    if (artImage == nil) return nil;
    if (known) {
        artworkPath = path;
        artworkFile = file;
    }
#if TARGET_OS_IPHONE
    return [[MPMediaItemArtwork alloc] initWithBoundsSize:artImage.size requestHandler:^UIImage* _Nonnull(CGSize aSize) {
        return artImage;
    }];
#else
    return [[MPMediaItemArtwork alloc] initWithBoundsSize:artImage.size requestHandler:^NSImage* _Nonnull(CGSize aSize) {
        return artImage;
    }];
#endif
}

#if TARGET_OS_IOS
+ (NSString *)string:(id)value {
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

// Makes the artwork for movingCoverPath, or takes the shown one away: there
// is no video, or the phone saves power or reduces motion.
+ (void)prepareMovingCover {
    if (@available(iOS 26.0, *)) {
        NSUInteger generation = ++movingCoverGeneration;
        NSString *path = movingCoverPath;
        char cPath[PATH_MAX];
        struct stat file;
        // A file that is only in the cloud would be downloaded by opening it.
        BOOL usable = path != nil &&
            !NSProcessInfo.processInfo.lowPowerModeEnabled &&
            !UIAccessibilityIsReduceMotionEnabled() &&
            MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys.count > 0 &&
            [path getFileSystemRepresentation:cPath maxLength:sizeof(cPath)] &&
            stat(cPath, &file) == 0 && !(file.st_flags & SF_DATALESS);
        if (!usable) {
            movingCover = nil;
            movingCoverKey = nil;
            [self publishMovingCover];
            return;
        }
        // The next song of an album shows the same video: keep it moving.
        if (movingCover != nil && file.st_dev == movingCoverFile.st_dev &&
            file.st_ino == movingCoverFile.st_ino &&
            file.st_size == movingCoverFile.st_size &&
            file.st_mtimespec.tv_sec == movingCoverFile.st_mtimespec.tv_sec) {
            [self publishMovingCover];
            return;
        }
        movingCover = nil;
        movingCoverKey = nil;
        [self publishMovingCover];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSURL *url = [self localVideo:path file:file];
            if (url == nil) return;
            [self loadMovingCover:url file:file completion:^(id cover, NSString *key) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (generation != movingCoverGeneration) return;
                    movingCover = cover;
                    movingCoverKey = key;
                    movingCoverFile = file;
                    [self publishMovingCover];
                });
            }];
        });
    }
}

+ (void)publishMovingCover {
    if (commandCenter && mediaItem && processingState != ApsIdle) {
        [plugins.anyObject updateNowPlayingInfo];
    }
}

// The system reads the video itself, so one in a folder the person picked is
// copied into the app; on the same volume the copy shares its storage.
+ (NSURL *)localVideo:(NSString *)path file:(struct stat)file {
    NSString *home = [NSHomeDirectory() stringByResolvingSymlinksInPath];
    if ([[path stringByResolvingSymlinksInPath] hasPrefix:[home stringByAppendingString:@"/"]]) {
        return [NSURL fileURLWithPath:path];
    }
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"moving_cover"];
    NSString *name = [NSString stringWithFormat:@"%llu-%lld-%ld.mp4",
        (unsigned long long)file.st_ino, (long long)file.st_size, (long)file.st_mtimespec.tv_sec];
    NSString *target = [folder stringByAppendingPathComponent:name];
    @synchronized(self) {
        if ([files fileExistsAtPath:target]) return [NSURL fileURLWithPath:target];
        [files removeItemAtPath:folder error:nil];
        [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
        // Under another name until it is whole.
        NSString *partial = [target stringByAppendingString:@".partial"];
        if (![files copyItemAtPath:path toPath:partial error:nil] ||
            ![files moveItemAtPath:partial toPath:target error:nil]) {
            [files removeItemAtPath:partial error:nil];
            return nil;
        }
    }
    return [NSURL fileURLWithPath:target];
}

// Answers with the artwork and the Now Playing key of its shape, or with nil
// when the system has no place for that shape.
+ (void)loadMovingCover:(NSURL *)url
                   file:(struct stat)file
             completion:(void (^)(id cover, NSString *key))completion API_AVAILABLE(ios(26.0)) {
    AVURLAsset *asset = [AVURLAsset assetWithURL:url];
    [asset loadTracksWithMediaType:AVMediaTypeVideo completionHandler:^(NSArray<AVAssetTrack *> *tracks, NSError *error) {
        AVAssetTrack *track = tracks.firstObject;
        CGSize size = track == nil ? CGSizeZero
            : CGRectApplyAffineTransform((CGRect){CGPointZero, track.naturalSize}, track.preferredTransform).size;
        double ratio = size.height == 0 ? 0 : fabs(size.width / size.height);
        NSString *key = fabs(ratio - 1) <= 0.03 ? MPNowPlayingInfoProperty1x1AnimatedArtwork
            : fabs(ratio - 0.75) <= 0.03 ? MPNowPlayingInfoProperty3x4AnimatedArtwork
            : nil;
        if (key == nil || ![MPNowPlayingInfoCenter.supportedAnimatedArtworkKeys containsObject:key]) {
            completion(nil, nil);
            return;
        }
        // Read ahead, so the first frame is there when the Lock Screen asks.
        [self firstFrameOf:url size:CGSizeMake(1200, 1200) completion:^(UIImage *image) {
            NSString *identifier = [NSString stringWithFormat:@"%@-%llu-%lld-%ld", key,
                (unsigned long long)file.st_ino, (long long)file.st_size, (long)file.st_mtimespec.tv_sec];
            completion([[MPMediaItemAnimatedArtwork alloc]
                initWithArtworkID:identifier
                previewImageRequestHandler:^(CGSize requested, void (^done)(UIImage *)) {
                    if (image != nil) {
                        done(image);
                    } else {
                        [self firstFrameOf:url size:requested completion:done];
                    }
                }
                videoAssetFileURLRequestHandler:^(CGSize requested, void (^done)(NSURL *)) {
                    done([url checkResourceIsReachableAndReturnError:nil] ? url : nil);
                }], key);
        }];
    }];
}

+ (void)firstFrameOf:(NSURL *)url size:(CGSize)size completion:(void (^)(UIImage *))completion API_AVAILABLE(ios(16.0)) {
    AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:[AVURLAsset assetWithURL:url]];
    generator.appliesPreferredTrackTransform = YES;
    generator.maximumSize = size;
    generator.requestedTimeToleranceBefore = kCMTimeZero;
    generator.requestedTimeToleranceAfter = kCMTimeZero;
    [generator generateCGImageAsynchronouslyForTime:kCMTimeZero completionHandler:^(CGImageRef image, CMTime time, NSError *error) {
        // Named here, so the generator lives until it has answered.
        (void)generator;
        completion(image == NULL ? nil : [UIImage imageWithCGImage:image]);
    }];
}

// Whether the prepared cover belongs to the item shown: that song, or one
// with the same still cover until the app has answered for it.
- (BOOL)movingCoverFits {
    if (movingCover == nil) return NO;
    if ([movingCoverItem isEqual:mediaItem[@"id"]]) return YES;
    return movingCoverArtUri != nil && [movingCoverArtUri isEqual:mediaItem[@"artUri"]];
}
#endif

- (BOOL)updateNowPlayingField:(NSString *)field value:(id)value {
    // A null value matches a missing field ([nil isEqual:] is always NO), so
    // an item without an album or live flag does not republish every call.
    if (value == [NSNull null]) value = nil;
    if (value == nil ? nowPlayingInfo[field] != nil : ![value isEqual:nowPlayingInfo[field]]) {
        if (value != nil) {
            //NSLog(@"### %@ = '%@'", field, value);
            nowPlayingInfo[field] = value;
        } else {
            //NSLog(@"### %@ = nil", field);
            [nowPlayingInfo removeObjectForKey:field];
        }
        return YES;
    }
    return NO;
}

- (void) updateNowPlayingInfo {
    [self updateNowPlayingInfoForce:NO];
}

+ (void)publishNowPlayingInfo {
    NSDictionary *snapshot = nowPlayingInfo;
#if TARGET_OS_IOS
    // Project only the outgoing snapshot. Keep the cached position tied to
    // updateTime so a later queue or artwork update cannot rewind the scrubber.
    if (playing && processingState == ApsReady && updateTime.longLongValue > 0) {
        double age = [[NSDate date] timeIntervalSince1970] - updateTime.doubleValue / 1000;
        double elapsed = position.doubleValue / 1000 + MAX(0, age) * speed.doubleValue;
        NSMutableDictionary *projected = [nowPlayingInfo mutableCopy];
        projected[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(elapsed);
        snapshot = projected;
    }
#endif
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = snapshot;
}

- (void) updateNowPlayingInfoForce:(BOOL)force {
    BOOL updated = NO;
    if (mediaItem) {
        updated |= [self updateNowPlayingField:MPMediaItemPropertyTitle value:mediaItem[@"title"]];
        updated |= [self updateNowPlayingField:MPMediaItemPropertyAlbumTitle value:mediaItem[@"album"]];
        updated |= [self updateNowPlayingField:MPMediaItemPropertyArtist value:mediaItem[@"artist"]];
        NSNumber *duration = mediaItem[@"duration"];
        if (duration == (id)[NSNull null]) duration = @(0);
        updated |= [self updateNowPlayingField:MPMediaItemPropertyPlaybackDuration value:([NSNumber numberWithDouble: ([duration doubleValue] / 1000)])];
        if (@available(iOS 3.0, macOS 10.13.2, *)) {
            updated |= [self updateNowPlayingField:MPMediaItemPropertyArtwork value:artwork];
        }
#if TARGET_OS_IOS
        BOOL inQueue = playbackQueueIndex && playbackQueueIndex.integerValue < playbackQueueCount;
        updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyExternalContentIdentifier value:contentIdentifier];
        updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyPlaybackQueueCount value:inQueue ? @(playbackQueueCount) : nil];
        updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyPlaybackQueueIndex value:inQueue ? playbackQueueIndex : nil];
        if (@available(iOS 26.0, *)) {
            for (NSString *key in @[
                MPNowPlayingInfoProperty1x1AnimatedArtwork,
                MPNowPlayingInfoProperty3x4AnimatedArtwork,
            ]) {
                BOOL shown = [key isEqualToString:movingCoverKey] && [self movingCoverFits];
                updated |= [self updateNowPlayingField:key value:shown ? movingCover : nil];
            }
        }
#endif
    }

    if (@available(iOS 10.0, macOS 10.12.2, *)) {
        updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyMediaType value:@(MPNowPlayingInfoMediaTypeAudio)];
    }
    updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyPlaybackRate value:(playing ? speed : [NSNumber numberWithDouble: 0.0])];
#if TARGET_OS_IOS
    updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyDefaultPlaybackRate value:(speed.doubleValue > 0 ? speed : @1)];
#else
    updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyDefaultPlaybackRate value:(playing ? speed : [NSNumber numberWithDouble: 0.0])];
#endif
    double elapsed = [position doubleValue] / 1000;
#if !TARGET_OS_IOS
    if (force && playing && processingState == ApsReady) {
        double now = [[NSDate date] timeIntervalSince1970];
        elapsed += MAX(0, now - [updateTime doubleValue] / 1000) * [speed doubleValue];
    }
#endif
    updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyElapsedPlaybackTime value:@(elapsed)];
    MPNowPlayingInfoCenter *center = [MPNowPlayingInfoCenter defaultCenter];
#if TARGET_OS_OSX
    if (@available(iOS 13.0, macOS 10.12.2, *)) {
        center.playbackState = playing ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
    }
#endif
    if (@available(iOS 10.0, macOS 10.12.2, *)) {
        updated |= [self updateNowPlayingField:MPNowPlayingInfoPropertyIsLiveStream value:mediaItem[@"isLive"]];
    }
#if TARGET_OS_IOS
    // The cache can outlive the system card, even for an identical item.
    if (!force && !updated && !nowPlayingPublishPending && commandCenter && mediaItem &&
        playing && processingState == ApsReady && !center.nowPlayingInfo.count) {
        force = YES;
    }
#endif
    if (force) {
        nowPlayingPublishPending = NO;
        [AudioServicePlugin publishNowPlayingInfo];
    } else if (updated && !nowPlayingPublishPending) {
        // Coalesce paired setState + setMediaItem calls (e.g. lyric ticks)
        // into a single MediaRemote XPC write on the next main runloop turn.
        nowPlayingPublishPending = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            // Stopping the service clears the flag. An idle session that
            // was just restored can still show its song.
            if (!nowPlayingPublishPending) return;
            nowPlayingPublishPending = NO;
            [AudioServicePlugin publishNowPlayingInfo];
        });
    }
  
    // TODO: List of all unused "nowPlayingInfo" keys, we might want to use these at some point:
    //
    // * MPNowPlayingInfoCollectionIdentifier
    // * MPNowPlayingInfoPropertyAvailableLanguageOptions
    // * MPNowPlayingInfoPropertyAssetURL
    // * MPNowPlayingInfoPropertyChapterCount
    // * MPNowPlayingInfoPropertyChapterNumber
    // * MPNowPlayingInfoPropertyCurrentLanguageOptions
    // * MPNowPlayingInfoPropertyCurrentPlaybackDate
    // * MPNowPlayingInfoPropertyExternalUserProfileIdentifier
    // * MPNowPlayingInfoPropertyPlaybackProgress
    // * MPNowPlayingInfoPropertyServiceIdentifier
}

- (void) updateControls {
    if (!commandCenter) return;
    for (enum MediaAction action = AStop; action <= ASetSpeed; action++) {
        [self updateControl:action];
    }
    _controlsUpdated = YES;
}

- (void) updateControl:(enum MediaAction)action {
    MPRemoteCommand *command = commands[action];
    if (command == (id)[NSNull null]) return;
    // Shift the actionBits right until the least significant bit is the tested action bit, and AND that with a 1 at the same position.
    // All bytes become 0, other than the tested action bit, which will be 0 or 1 according to its status in the actionBits long.
    BOOL enable = ((actionBits >> action) & 1);
    if (_controlsUpdated && enable == command.enabled) return;
    //NSLog(@"## updateControl %@ enable=%@", @(action), @(enable));
    [command setEnabled:enable];
    switch (action) {
        case AStop:
            if (enable) {
                [commandCenter.stopCommand addTarget:self action:@selector(stop:)];
            } else {
                [commandCenter.stopCommand removeTarget:nil];
            }
            break;
        case APause:
            if (enable) {
                [commandCenter.pauseCommand addTarget:self action:@selector(pause:)];
            } else {
                [commandCenter.pauseCommand removeTarget:nil];
            }
            break;
        case APlay:
            if (enable) {
                [commandCenter.playCommand addTarget:self action:@selector(play:)];
            } else {
                [commandCenter.playCommand removeTarget:nil];
            }
            break;
        case ARewind:
            if (rewindInterval.integerValue > 0) {
                if (enable) {
                    [commandCenter.skipBackwardCommand addTarget: self action:@selector(skipBackward:)];
                    int rewindIntervalInSeconds = [rewindInterval intValue]/1000;
                    NSNumber *rewindIntervalInSec = [NSNumber numberWithInt: rewindIntervalInSeconds];
                    commandCenter.skipBackwardCommand.preferredIntervals = @[rewindIntervalInSec];
                } else {
                    [commandCenter.skipBackwardCommand removeTarget:nil];
                }
            }
            break;
        case ASkipToPrevious:
            if (enable) {
                [commandCenter.previousTrackCommand addTarget:self action:@selector(previousTrack:)];
            } else {
                [commandCenter.previousTrackCommand removeTarget:nil];
            }
            break;
        case ASkipToNext:
            if (enable) {
                [commandCenter.nextTrackCommand addTarget:self action:@selector(nextTrack:)];
            } else {
                [commandCenter.nextTrackCommand removeTarget:nil];
            }
            break;
        case AFastForward:
            if (fastForwardInterval.integerValue > 0) {
                if (enable) {
                    [commandCenter.skipForwardCommand addTarget: self action:@selector(skipForward:)];
                    int fastForwardIntervalInSeconds = [fastForwardInterval intValue]/1000;
                    NSNumber *fastForwardIntervalInSec = [NSNumber numberWithInt: fastForwardIntervalInSeconds];
                    commandCenter.skipForwardCommand.preferredIntervals = @[fastForwardIntervalInSec];
                } else {
                    [commandCenter.skipForwardCommand removeTarget:nil];
                }
            }
            break;
        case ASetRating:
            // TODO:
            // commandCenter.ratingCommand
            // commandCenter.dislikeCommand
            // commandCenter.bookmarkCommand
            break;
        case ASeekTo:
            if (@available(iOS 9.1, macOS 10.12.2, *)) {
                if (enable) {
                    [commandCenter.changePlaybackPositionCommand addTarget:self action:@selector(changePlaybackPosition:)];
                } else {
                    [commandCenter.changePlaybackPositionCommand removeTarget:nil];
                }
            }
            break;
        case APlayPause:
            // Automatically enabled.
            break;
        case ASetRepeatMode:
            if (enable) {
                [commandCenter.changeRepeatModeCommand addTarget:self action:@selector(changeRepeatMode:)];
            } else {
                [commandCenter.changeRepeatModeCommand removeTarget:nil];
            }
            break;
        case ASetShuffleMode:
            if (enable) {
                [commandCenter.changeShuffleModeCommand addTarget:self action:@selector(changeShuffleMode:)];
            } else {
                [commandCenter.changeShuffleModeCommand removeTarget:nil];
            }
            break;
        case ASeekBackward:
            if (enable) {
                [commandCenter.seekBackwardCommand addTarget:self action:@selector(seekBackward:)];
            } else {
                [commandCenter.seekBackwardCommand removeTarget:nil];
            }
            break;
        case ASeekForward:
            if (enable) {
                [commandCenter.seekForwardCommand addTarget:self action:@selector(seekForward:)];
            } else {
                [commandCenter.seekForwardCommand removeTarget:nil];
            }
            break;
        case ASetSpeed:
            if (enable) {
//                [commandCenter.changePlaybackRateCommand setSupportedPlaybackRates:@[@(1),@(1.5),@(2)]]
                [commandCenter.changePlaybackRateCommand addTarget:self action:@selector(changePlaybackRate:)];
            } else {
                [commandCenter.changePlaybackRateCommand removeTarget:nil];
            }
            break;
        default:
            break;
    }
}

- (MPRemoteCommandHandlerStatus) togglePlayPause: (MPRemoteCommandEvent *) event {
    //NSLog(@"togglePlayPause");
    [handlerChannel invokeMethod:@"click" arguments:@{
        @"button":@(0)
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) stop: (MPRemoteCommandEvent *) event {
    //NSLog(@"stop");
    [handlerChannel invokeMethod:@"stop" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) nextTrack: (MPRemoteCommandEvent *) event {
    //NSLog(@"nextTrack");
    [handlerChannel invokeMethod:@"skipToNext" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) previousTrack: (MPRemoteCommandEvent *) event {
    //NSLog(@"previousTrack");
    [handlerChannel invokeMethod:@"skipToPrevious" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) changePlaybackPosition: (MPChangePlaybackPositionCommandEvent *) event {
    //NSLog(@"changePlaybackPosition");
    [handlerChannel invokeMethod:@"seek" arguments: @{
        @"position":@((long long) (event.positionTime * 1000000.0))
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) skipForward: (MPRemoteCommandEvent *) event {
    //NSLog(@"skipForward");
    [handlerChannel invokeMethod:@"fastForward" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) skipBackward: (MPRemoteCommandEvent *) event {
    //NSLog(@"skipBackward");
    [handlerChannel invokeMethod:@"rewind" arguments:@{}];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) seekForward: (MPSeekCommandEvent *) event {
    //NSLog(@"seekForward");
    BOOL begin = event.type == MPSeekCommandEventTypeBeginSeeking;
    [handlerChannel invokeMethod:@"seekForward" arguments:@{
        @"begin":@(begin)
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) seekBackward: (MPSeekCommandEvent *) event {
    //NSLog(@"seekBackward");
    BOOL begin = event.type == MPSeekCommandEventTypeBeginSeeking;
    [handlerChannel invokeMethod:@"seekBackward" arguments:@{
        @"begin":@(begin)
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) changeRepeatMode: (MPChangeRepeatModeCommandEvent *) event {
    //NSLog(@"changeRepeatMode");
    int modeIndex;
    switch (event.repeatType) {
        case MPRepeatTypeOff:
            modeIndex = 0;
            break;
        case MPRepeatTypeOne:
            modeIndex = 1;
            break;
        // MPRepeatTypeAll
        default:
            modeIndex = 2;
            break;
    }
    [handlerChannel invokeMethod:@"setRepeatMode" arguments:@{
        @"repeatMode":@(modeIndex)
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) changePlaybackRate: (MPChangePlaybackRateCommandEvent *) event {
    //NSLog(@"changePlaybackRate");
    [handlerChannel invokeMethod:@"setSpeed" arguments:@{
        @"speed":@(event.playbackRate)
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (MPRemoteCommandHandlerStatus) changeShuffleMode: (MPChangeShuffleModeCommandEvent *) event {
    //NSLog(@"changeShuffleMode");
    int modeIndex;
    switch (event.shuffleType) {
        case MPShuffleTypeOff:
            modeIndex = 0;
            break;
        case MPShuffleTypeItems:
            modeIndex = 1;
            break;
        // MPShuffleTypeCollections
        default:
            modeIndex = 2;
            break;
    }
    [handlerChannel invokeMethod:@"setShuffleMode" arguments:@{
        @"shuffleMode":@(modeIndex)
    }];
    return MPRemoteCommandHandlerStatusSuccess;
}

- (void) dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
