#import <device_ios.h>
#import <BackgroundTasks/BackgroundTasks.h>

extern void cancelNativeWalletSync(void);

static BOOL syncActive;
static int syncPercent;
static UIBackgroundTaskIdentifier gracePeriod;
static BOOL hasGracePeriod;

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
static NSString *requestID;
static BGContinuedProcessingTask *continuedTask API_AVAILABLE(ios(26.0));
#endif

BOOL setScreenAwake(BOOL isOn){
    [UIApplication sharedApplication].idleTimerDisabled = isOn;
    return isOn;
}

static void endGracePeriod(void) {
    if (hasGracePeriod) {
        [[UIApplication sharedApplication] endBackgroundTask:gracePeriod];
        hasGracePeriod = NO;
    }
}

static void startGracePeriod(void) {
    if (syncActive && !hasGracePeriod) {
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
        if (@available(iOS 26.0, *)) {
            if (continuedTask != nil) {
                return;
            }
        }
#endif
        gracePeriod = [[UIApplication sharedApplication] beginBackgroundTaskWithName:@"CryptoPower wallet sync"
                                                                 expirationHandler:^{
            endGracePeriod();
        }];
        hasGracePeriod = gracePeriod != UIBackgroundTaskInvalid;
    }
}

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
static void updateContinuedProgress(void) API_AVAILABLE(ios(26.0)) {
    if (continuedTask == nil) {
        return;
    }
    continuedTask.progress.totalUnitCount = 100;
    continuedTask.progress.completedUnitCount = MAX(syncPercent, 0);
    NSString *subtitle = syncPercent < 0 ? @"Connecting to peers"
        : [NSString stringWithFormat:@"%d%% complete", syncPercent];
    [continuedTask updateTitle:@"CryptoPower wallet sync" subtitle:subtitle];
}

static void startContinuedSync(void) API_AVAILABLE(ios(26.0)) {
    if (requestID != nil || [[UIApplication sharedApplication] applicationState] != UIApplicationStateActive) {
        return;
    }
    NSString *prefix = [[[NSBundle mainBundle] bundleIdentifier] stringByAppendingString:@".wallet-sync."];
    NSArray *permitted = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"BGTaskSchedulerPermittedIdentifiers"];
    if (![permitted containsObject:[prefix stringByAppendingString:@"*"]]) {
        return;
    }
    NSString *identifier = [prefix stringByAppendingString:[[NSUUID UUID] UUIDString]];
    BGTaskScheduler *scheduler = [BGTaskScheduler sharedScheduler];
    BOOL registered = [scheduler registerForTaskWithIdentifier:identifier usingQueue:dispatch_get_main_queue()
        launchHandler:^(BGTask *task) {
        if (!syncActive || ![requestID isEqualToString:identifier]) {
            [task setTaskCompletedWithSuccess:NO];
            return;
        }
        continuedTask = (BGContinuedProcessingTask *)task;
        task.expirationHandler = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([requestID isEqualToString:identifier]) {
                    BGContinuedProcessingTask *expiredTask = continuedTask;
                    continuedTask = nil;
                    requestID = nil;
                    cancelNativeWalletSync();
                    [expiredTask setTaskCompletedWithSuccess:NO];
                }
            });
        };
        updateContinuedProgress();
        endGracePeriod();
    }];
    if (!registered) {
        return;
    }
    BGContinuedProcessingTaskRequest *request = [[BGContinuedProcessingTaskRequest alloc]
        initWithIdentifier:identifier title:@"CryptoPower wallet sync" subtitle:@"Connecting to peers"];
    request.strategy = BGContinuedProcessingTaskRequestSubmissionStrategyFail;
    requestID = identifier;
    NSError *error = nil;
    if (![scheduler submitTaskRequest:request error:&error]) {
        NSLog(@"CryptoPower: could not start continued wallet sync: %@", error);
        requestID = nil;
    }
}
#endif

void updateWalletSync(int percent, BOOL userInitiated) {
    dispatch_async(dispatch_get_main_queue(), ^{
        static dispatch_once_t observeActivation;
        dispatch_once(&observeActivation, ^{
            [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *notification) {
                startGracePeriod();
            }];
        });
        BOOL starting = !syncActive;
        syncActive = YES;
        syncPercent = percent;
        if (starting) {
            startGracePeriod();
        }
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
        if (@available(iOS 26.0, *)) {
            if (userInitiated) {
                startContinuedSync();
            }
            updateContinuedProgress();
        }
#endif
    });
}

void finishWalletSync(BOOL success) {
    dispatch_async(dispatch_get_main_queue(), ^{
        syncActive = NO;
        endGracePeriod();
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
        if (@available(iOS 26.0, *)) {
            if (continuedTask != nil) {
                if (success) {
                    continuedTask.progress.completedUnitCount = 100;
                }
                [continuedTask setTaskCompletedWithSuccess:success];
                continuedTask = nil;
            } else if (requestID != nil) {
                [[BGTaskScheduler sharedScheduler] cancelTaskRequestWithIdentifier:requestID];
            }
            requestID = nil;
        }
#endif
    });
}
