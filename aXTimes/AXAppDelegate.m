//
//  AXAppDelegate.m
//  aXTimes
//
//  Created by fuesec on 4/27/13.
//  Copyright (c) 2013 aXimilate. All rights reserved.
//



#import "AXAppDelegate.h"

#import "NSString+AXNSStringCategory.h"
#import "NSNumber+AXNSNumberCategory.h"
#import "AXAttendanceRecorder.h"
#import "NSCalendar+AXNSCalendarCategory.h"


#import <os/log.h>

static NSString *kReadPasteboardDataQuery = @"readPasteboardData";

@interface AXAppDelegate () <WatchCommunicationAppDelegate>
@property (nonatomic) BOOL dataReady;
@property (nonatomic) BOOL readWarningPending;
@property (nonatomic) BOOL warningScheduled;
@property (nonatomic, weak) UIAlertController *storeWarning;

@property (strong, nonatomic) SettingsManager *settingsManager;

@end

@interface AXTimesSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end

@implementation AXAppDelegate

@synthesize window = _window;

#pragma mark application lifecycle

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    application.applicationSupportsShakeToEdit = YES;
    if (![AXDataStore sharedInstance].managedObjectContext || ![self setupBasicProject]) {
        // The scene presents a recovery message instead of opening an empty workspace.
        return YES;
    }
    self.dataReady = YES;
    for (NSNotificationName name in @[AXStoreReadFailed, AXStoreSaveFailed]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(storeFailed:)
                                                  name:name object:AXDataStore.sharedInstance];
    }
    self.settingsManager = [SettingsManager new];

    [self.settingsManager setupInitialWithForce:NO];
    [self setupApperance];
    
    [self.settingsManager defaultProjectCheck];

//	NSArray *allDayEntries = [[AXDataStore sharedInstance] getAllManagedObjectsForClass:[DayEntry class]];
//    for (DayEntry *entry in allDayEntries) {
////        entry.hourlyWage = @(170);
//        NSLog(@"%@", JSONDictionary);
//    }

//    NSArray *aasdf = [[AXDataStore sharedInstance] getAllManagedObjectsForClass:[DefaultPauseSetting class]];
//    for (DefaultPauseSetting *asdf in aasdf ) {
//        DebugLog(@"%@", asdf);
//    }

    // Listen for StoreKit 2 transactions from launch, including pending approvals.
    (void)[IAPProducts store];
    
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(contextDidSave:)
     name:NSManagedObjectContextDidSaveNotification
     object:[[AXDataStore sharedInstance] managedObjectContext]];

    [WatchCommunication shared].appDelegate = self;

	return YES;
}

- (UISceneConfiguration *)application:(UIApplication *)application configurationForConnectingSceneSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *configuration = [[UISceneConfiguration alloc] initWithName:@"Default Configuration" sessionRole:session.role];
    configuration.delegateClass = [AXTimesSceneDelegate class];
    return configuration;
}

- (void)storeFailed:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([notification.name isEqual:AXStoreReadFailed]) self.readWarningPending = YES;
        [self presentStoreWarning];
    });
}

- (void)presentStoreWarning {
    AXDataStore *store = AXDataStore.sharedInstance;
    BOOL saveFailed = store.hasPendingSaveFailure;
    if ((!saveFailed && !self.readWarningPending) || self.warningScheduled ||
        self.window.windowScene.activationState != UISceneActivationStateForegroundActive) return;

    UIViewController *host = self.window.rootViewController;
    while (host.presentedViewController) host = host.presentedViewController;
    if (host == self.storeWarning && host && !host.isBeingDismissed) return;
    if (!host.viewIfLoaded.window || host.isBeingPresented || host.isBeingDismissed ||
        [host isKindOfClass:UIAlertController.class]) {
        self.warningScheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
            self.warningScheduled = NO;
            [self presentStoreWarning];
        });
        return;
    }

    NSString *title = saveFailed ? NSLocalizedString(@"StoreSaveTitle", nil) : NSLocalizedString(@"StoreReadTitle", nil);
    NSString *message = saveFailed ? NSLocalizedString(@"StoreSaveMessage", nil) : NSLocalizedString(@"StoreReadMessage", nil);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    self.storeWarning = alert;
    self.readWarningPending = NO;
    if (saveFailed) {
        [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedString(@"StoreRetry", nil)
                                                 style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            self.storeWarning = nil;
            [store savePendingChanges];
        }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action) {
        self.storeWarning = nil;
        if (!saveFailed && store.hasPendingSaveFailure) [self presentStoreWarning];
    }]];
    [host presentViewController:alert animated:YES completion:nil];
}

- (void)applicationWillResignActive:(UIApplication *)application {
	// Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
	// Use this method to pause ongoing tasks, disable timers, and throttle down OpenGL ES frame rates. Games should use this method to pause the game.
    if (self.dataReady && [AXDataStore.sharedInstance savePendingChanges]) [self writeToSharedSpace];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
	// Use this method to release shared resources, save user data, invalidate timers, and store enough application state information to restore your application to its current state in case it is terminated later.
	// If your application supports background execution, this method is called instead of applicationWillTerminate: when the user quits.
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
	// Called as part of the transition from the background to the inactive state; here you can undo many of the changes made on entering the background.
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
	// Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
}

- (void)applicationWillTerminate:(UIApplication *)application {
	// Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
	// Saves changes in the application's managed object context before the application terminates.
}

#pragma mark - appearance methods

- (void)setupApperance {
    
    // Picker views
    [[UITableView appearanceWhenContainedInInstancesOfClasses:@[[UIPickerView class]]]
     setBackgroundColor:[UIColor clearColor]];
//    [[UILabel appearanceWhenContainedInInstancesOfClasses:@[[UIPickerView class]]]
//     setTextColor:[UIColor blackColor]];
    [[UIPickerView appearance] setBackgroundColor:GLOBALBACKGROUNDCOLOR];
    
    // Tabbar
    [[UITabBar appearance] setTintColor:SELECTIONCOLOR];
    [[UITabBar appearance] setBarTintColor:GLOBALBACKGROUNDCOLOR];

    // UIBarButtonItems
    [[UIBarButtonItem appearance] setTintColor:GLOBALBACKGROUNDCOLOR];
    
    // Navigationbar
    [[UINavigationBar appearance] setBarTintColor:SELECTIONCOLOR]; // background
    [[UINavigationBar appearance] setTitleTextAttributes:[NSDictionary dictionaryWithObject:GLOBALBACKGROUNDCOLOR forKey:NSForegroundColorAttributeName]];
    [[UINavigationBar appearance] setTintColor:GLOBALBACKGROUNDCOLOR];
    [[UIButton appearanceWhenContainedInInstancesOfClasses:@[[UINavigationBar class]]] setTintColor:GLOBALBACKGROUNDCOLOR];
    [UINavigationBar appearance].translucent = NO;
    UINavigationBarAppearance *navigationAppearance = [UINavigationBarAppearance new];
    [navigationAppearance configureWithOpaqueBackground];
    navigationAppearance.backgroundColor = SELECTIONCOLOR;
    navigationAppearance.titleTextAttributes = @{NSForegroundColorAttributeName: GLOBALBACKGROUNDCOLOR};
    navigationAppearance.largeTitleTextAttributes = @{NSForegroundColorAttributeName: GLOBALBACKGROUNDCOLOR};
    [UINavigationBar appearance].standardAppearance = navigationAppearance;
    [UINavigationBar appearance].scrollEdgeAppearance = navigationAppearance;
    [UINavigationBar appearance].compactAppearance = navigationAppearance;
    
    // other
    [[UITableView appearance] setBackgroundColor:GLOBALBACKGROUNDCOLOR2];
    [[UITextField appearance] setTextColor:GLOBALFONTCOLOR];
    [[UITextView appearance] setBackgroundColor:GLOBALBACKGROUNDCOLOR];
    [[UITableViewCell appearance] setBackgroundColor:GLOBALBACKGROUNDCOLOR];
    [[UITableViewCell appearance] setTintColor:SELECTIONCOLOR];
    [[UILabel appearance] setHighlightedTextColor:GLOBALFONTCOLOR];
    [[UISegmentedControl appearance] setTintColor:SELECTIONCOLOR];
}

#pragma mark - settings setup

- (BOOL)setupBasicProject {
    NSManagedObjectContext *context = [AXDataStore sharedInstance].managedObjectContext;
    NSFetchRequest *request = [context.persistentStoreCoordinator.managedObjectModel
                               fetchRequestTemplateForName:@"BasicProject_Request"];
    if (!request) return NO;
    NSError *error = nil;
    NSArray *existing = [context executeFetchRequest:request error:&error];
    if (!existing) return NO;
    if (existing.count > 0) {
        return YES;
    }
    
    NSManagedObjectContext *childContext = [AXDataStore.sharedInstance editingContext];
    Project *basicProject = [NSEntityDescription insertNewObjectForEntityForName:NSStringFromClass([Project class]) inManagedObjectContext:childContext];
    basicProject.name = BASIC_GLOBAL_PROJECT_NAME;
    basicProject.projectDescription = @"";
    basicProject.hourlyWage = [NSDecimalNumber zero];
    
    basicProject.defaultComment = @"";
    basicProject.colourAsHex = @"#359BA5"; // our selection color
    
    //net rounding
    basicProject.roundingBehaviour = [NSNumber numberWithUnsignedInteger:RoundingBehaviourDefault];
    
    //timeunit
    basicProject.timeUnit = WORKTIMEUNITS[0];
    
    basicProject.position = @(-1);
    
    //currently the project we want to check-in on
    basicProject.defaultProject = @YES;
    
    //only basic project which should not be deleted
    basicProject.basicProject = @YES;
    
    //kein Budget für dieses Projekt
    basicProject.budget = nil;
    
    //dieses projekt ist immer aktiv
    basicProject.active = @YES;
    
    basicProject.code = @"";
    
    basicProject.useSubProjectsBudget = @NO;
    basicProject.filterActive = @YES;
    basicProject.partialFilterActive = @YES;
    
    NSDate *date = [NSDate date];
    basicProject.creationDate = date;
    basicProject.lastModifiedDate = date;
    basicProject.identifier = [[NSUUID UUID] UUIDString];
    
    return [AXDataStore.sharedInstance commitEditingContext:childContext afterSave:nil] == AXEditResultSaved;
}

#pragma mark - shared space

- (void)writeToSharedSpace {
    NSString *suiteName = [NSString stringWithFormat:@"group.%@", [[NSBundle mainBundle] bundleIdentifier]];
    os_log(OS_LOG_DEFAULT, "suiteName:: %@", suiteName);

    NSUserDefaults *userDefaults = [[NSUserDefaults alloc] initWithSuiteName:suiteName];

    [userDefaults removeObjectForKey:@"checkInTime"];
    [userDefaults removeObjectForKey:@"checkOutTime"];
    [userDefaults removeObjectForKey:@"startTime"];
    [userDefaults removeObjectForKey:@"checkInTimeZone"];
    [userDefaults removeObjectForKey:@"checkOutTimeZone"];
    [userDefaults removeObjectForKey:@"comment"];
    [userDefaults removeObjectForKey:@"secondsPaused"];
    [userDefaults removeObjectForKey:@"checkoutTimeString"];
    
    [userDefaults removeObjectForKey:@"hourlyWage"];
    [userDefaults removeObjectForKey:@"currency"];
    [userDefaults removeObjectForKey:@"checkoutSalaryString"];
    
    NSDate *nowDate = [NSDate date];
    
    //for case if user has not worked yet [NSString stringWithFormat:@" 0%@00", [[NSNumberFormatter new] decimalSeparator]];
    
    DayEntry *dayEntry = [[AXDataStore sharedInstance] previousDayEntryWithCheckinLesser:nowDate];
    BOOL noPause = YES;
    
    if (dayEntry != nil) {
        if (dayEntry.checkInTime != nil && dayEntry.checkOutTime == nil) {
            // currently checked in
            [userDefaults setObject:dayEntry.checkInTime forKey:@"checkInTime"];
            [userDefaults setObject:dayEntry.checkInTimeZone forKey:@"checkInTimeZone"];
            
            Pause *pause = [dayEntry lastSortedPause];
            if (pause != nil && pause.startTime != nil && pause.endTime == nil) {
                // there is currently a pause running
                noPause = NO;
                NSString *checkoutSalaryString = [dayEntry incomeUntilNowDisplayValue];
                [userDefaults setObject:checkoutSalaryString forKey:@"checkoutSalaryString"]; // since salary wont change during a pause
                [userDefaults setObject:pause.startTime forKey:@"startTime"];
            }
            
        } else if (dayEntry.checkInTime != nil &&
                   dayEntry.checkOutTime != nil){
            // there is a last dayentry but user already checked out
            [userDefaults setObject:dayEntry.checkInTime forKey:@"checkInTime"];
            [userDefaults setObject:dayEntry.checkInTimeZone forKey:@"checkInTimeZone"];
            [userDefaults setObject:dayEntry.checkOutTime forKey:@"checkOutTime"];
            [userDefaults setObject:dayEntry.checkOutTimeZone forKey:@"checkOutTimeZone"];
            NSDecimalNumber *value = [[dayEntry netMinutes] decimalNumberByMultiplyingBy:[NSDecimalNumber sixty]];
            NSString *checkoutTimeString = [value numberAsSecondsToCountdownString];
            [userDefaults setObject:checkoutTimeString forKey:@"checkoutTimeString"];
            
            NSString *checkoutSalaryString = [dayEntry incomeDisplayValueForCounter];
            [userDefaults setObject:checkoutSalaryString forKey:@"checkoutSalaryString"];
        }
        
        if ((dayEntry.checkInTime != nil && dayEntry.checkOutTime != nil) || (dayEntry.checkInTime != nil && dayEntry.checkOutTime == nil && noPause)) {
            NSNumber *secondsPausedNumber = [NSNumber numberWithDouble:[[dayEntry minutesPausedNotZeroed] doubleValue] * 60];
            [userDefaults setObject:secondsPausedNumber forKey:@"secondsPaused"];
        }
        
        if (dayEntry.comment && ![[dayEntry.comment trim] isEqualToString:@""]) {
            [userDefaults setObject:dayEntry.comment forKey:@"comment"];
        }
        
        if (dayEntry.hourlyWage) {
            [userDefaults setObject:dayEntry.actualHourlyWage forKey:@"hourlyWage"];
        }
        
        [userDefaults setObject:[self.settingsManager currencyIso] forKey:@"currency"];
    }

    NSDictionary *dataToSend = [userDefaults dictionaryRepresentation];
    [[WatchCommunication shared] updateApplicationContext:dataToSend error:NULL];
    
    BOOL success = [userDefaults synchronize];
    if (!success) {
        DebugLog(@"Failed to synchronize");
    }
}

- (NSDictionary *)prepareDictionaryForSharedSpace:(DayEntry *)dayEntry {
    //    NSUserDefaults *userDefaults = [[NSUserDefaults alloc] initWithSuiteName:@"group.com.aximilate.axtimes"];
    NSMutableDictionary *userDefaults = [NSMutableDictionary new];
    
    BOOL noPause = YES;
    
    if (dayEntry != nil) {
        if (dayEntry.checkInTime != nil && dayEntry.checkOutTime == nil) {
            // currently checked in
            [userDefaults setObject:dayEntry.checkInTime forKey:@"checkInTime"];
            [userDefaults setObject:dayEntry.checkInTimeZone forKey:@"checkInTimeZone"];
            
            Pause *pause = [dayEntry lastSortedPause];
            if (pause != nil && pause.startTime != nil && pause.endTime == nil) {
                // there is currently a pause running
                noPause = NO;
                NSString *checkoutSalaryString = [dayEntry incomeUntilNowDisplayValue];
                [userDefaults setObject:checkoutSalaryString forKey:@"checkoutSalaryString"]; // since salary wont change during a pause
                [userDefaults setObject:pause.startTime forKey:@"startTime"];
            }
            
        } else if (dayEntry.checkInTime != nil &&
                   dayEntry.checkOutTime != nil){
            // there is a last dayentry but user already checked out
            [userDefaults setObject:dayEntry.checkInTime forKey:@"checkInTime"];
            [userDefaults setObject:dayEntry.checkInTimeZone forKey:@"checkInTimeZone"];
            [userDefaults setObject:dayEntry.checkOutTime forKey:@"checkOutTime"];
            [userDefaults setObject:dayEntry.checkOutTimeZone forKey:@"checkOutTimeZone"];
            NSDecimalNumber *value = [[dayEntry netMinutes] decimalNumberByMultiplyingBy:[NSDecimalNumber sixty]];
            NSString *checkoutTimeString = [value numberAsSecondsToCountdownString];
            [userDefaults setObject:checkoutTimeString forKey:@"checkoutTimeString"];
            
            NSString *checkoutSalaryString = [dayEntry incomeDisplayValueForCounter];
            [userDefaults setObject:checkoutSalaryString forKey:@"checkoutSalaryString"];
        }
        
        if ((dayEntry.checkInTime != nil && dayEntry.checkOutTime != nil) || (dayEntry.checkInTime != nil && dayEntry.checkOutTime == nil && noPause)) {
            NSNumber *secondsPausedNumber = [NSNumber numberWithDouble:[[dayEntry minutesPausedNotZeroed] doubleValue] * 60];
            [userDefaults setObject:secondsPausedNumber forKey:@"secondsPaused"];
        }
        
        if (dayEntry.comment && ![[dayEntry.comment trim] isEqualToString:@""]) {
            [userDefaults setObject:dayEntry.comment forKey:@"comment"];
        }
        
        if (dayEntry.hourlyWage) {
            [userDefaults setObject:dayEntry.actualHourlyWage forKey:@"hourlyWage"];
        }

        [userDefaults setObject:[self.settingsManager currencyIso] forKey:@"currency"];
    }
    
    return userDefaults;
}

#pragma mark - apple watch callback

- (void)didReceiveMessage:(NSDictionary<NSString *,id> *)message replyHandler:(void (^)(NSDictionary<NSString *,id> * _Nonnull))replyHandler {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *action = message[@"action"];
        NSDate *nowDate = [NSDate date];
        DayEntry *entry = [[AXDataStore sharedInstance] previousDayEntryWithCheckinLesser:nowDate];
        BOOL changedData = NO;

        if ([action isEqualToString:@"checkIn"]) {
            // sanity checks
            if ((entry != nil &&
                 entry.checkInTime != nil &&
                 entry.checkOutTime != nil) ||
                entry == nil) {
                // sanity guaranteed

                entry = [[[AXDataStore sharedInstance] managedObjectContext] newDayEntryEntityWithStart:nowDate];
                [AXAttendanceRecorder
                 performCheckInForEntry:entry
                 withTime:nowDate
                 withProject:nil];
                changedData = YES;
            }
        } else if ([action isEqualToString:@"checkOut"]) {
            // sanity checks
            if (entry != nil &&
                entry.checkInTime != nil &&
                entry.checkOutTime == nil) {
                Pause *pause = [entry lastSortedPause];

                if ((pause != nil &&
                     pause.startTime != nil &&
                     pause.endTime != nil) ||
                    pause == nil) {
                    // sanity guaranteed
                    [AXAttendanceRecorder performCheckOutForEntry:entry
                                                         withTime:nowDate];
                    changedData = YES;
                }
            }
        } else if ([action isEqualToString:@"pauseIn"]) {
            // sanity checks
            if (entry != nil &&
                entry.checkInTime != nil &&
                entry.checkOutTime == nil) {
                Pause *pause = [entry lastSortedPause];

                if ((pause != nil &&
                     pause.startTime != nil &&
                     pause.endTime != nil) ||
                    pause == nil) {
                    // sanity guaranteed
                    Pause *pause = [entry.managedObjectContext newPauseEntityWithStart:nowDate];
                    [entry addPausesObject:pause];
                    changedData = YES;
                }
            }
        } else if ([action isEqualToString:@"pauseOut"]) {
            // sanity checks
            if (entry != nil &&
                entry.checkInTime != nil &&
                entry.checkOutTime == nil) {
                Pause *pause = [entry lastSortedPause];

                if (pause != nil &&
                    pause.startTime != nil &&
                    pause.endTime == nil) {
                    // sanity guaranteed
                    [AXAttendanceRecorder finishPause:pause atTime:nowDate];
                    changedData = YES;
                }
            }
        } else if ([action isEqualToString:@"load"]) {
            replyHandler([self prepareDictionaryForSharedSpace:entry]);
            return;
        }


        if (changedData) {
            [[NSNotificationCenter defaultCenter] postNotificationName:NOTIFICATION_OUTSIDECHANGE_OCCURED object:nil];
            replyHandler([self prepareDictionaryForSharedSpace:entry]);
            [self writeToSharedSpace];
        } else {
            replyHandler([self prepareDictionaryForSharedSpace:entry]);
        }
    });
}

#pragma mark - import callback

- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication
         annotation:(id)annotation {
    if (!self.dataReady) return NO;
    DebugLog(@"Application launched with URL: %@", url);
    if ([sourceApplication hasPrefix:@"com.aximilate"]) {
        if ([[url query] isEqualToString:kReadPasteboardDataQuery]) {
            [self handleImportOldData:url];
            return YES;
        }
    } else {
        [self handleRestoreBackup:url];
        return YES;
    }
    return NO;
}

#pragma mark - private methods

- (void)contextDidSave:(NSNotification *)notification {
    NSSet *deletedObjects = [[notification userInfo] objectForKey:NSDeletedObjectsKey];
    NSSet *updatedObjects = [[notification userInfo] objectForKey:NSUpdatedObjectsKey];
    NSSet *insertedObjects = [[notification userInfo] objectForKey:NSInsertedObjectsKey];
    
//    NSLog(@"insertObjects: %@", [insertedObjects description]);
//    NSLog(@"deletedObjects: %@", [deletedObjects description]);
//    NSLog(@"updatedObjects: %@", [updatedObjects description]);
    
    NSDate *nowDate = [NSDate date];
    DayEntry *entry = [[AXDataStore sharedInstance] previousDayEntryWithCheckinLesser:nowDate];
    BOOL writeChangesToSharedSpace = NO;
    
    for (NSManagedObject *object in deletedObjects) {
        if ([object isKindOfClass:[DayEntry class]]) {
            DayEntry *dayEntry = (DayEntry *)object;
            if ([dayEntry isEqual:entry]) {
                writeChangesToSharedSpace = YES;
            }
        }
    }
    
    for (NSManagedObject *object in insertedObjects) {
        if ([object isKindOfClass:[DayEntry class]]) {
            DayEntry *dayEntry = (DayEntry *)object;
            if ([dayEntry isEqual:entry]) {
                writeChangesToSharedSpace = YES;
            }
        }
    }
    
    for (NSManagedObject *object in updatedObjects) {
        if ([object isKindOfClass:[DayEntry class]]) {
            DayEntry *dayEntry = (DayEntry *)object;
            if ([dayEntry isEqual:entry]) {
                writeChangesToSharedSpace = YES;
            }
        }
    }
    
    if (writeChangesToSharedSpace) {
        [self writeToSharedSpace];
    }
}

@end

@implementation AXTimesSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:[UIWindowScene class]]) return;
    AXAppDelegate *delegate = (AXAppDelegate *)UIApplication.sharedApplication.delegate;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    if (delegate.dataReady) {
        self.window.rootViewController = [[UIStoryboard storyboardWithName:@"MainStoryboard" bundle:nil] instantiateInitialViewController];
    } else {
        UIViewController *recovery = [UIViewController new];
        recovery.view.backgroundColor = UIColor.systemBackgroundColor;
        UILabel *message = [UILabel new];
        message.numberOfLines = 0;
        message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        message.adjustsFontForContentSizeCategory = YES;
        message.text = NSLocalizedString(@"database_open_failed", nil);
        message.translatesAutoresizingMaskIntoConstraints = NO;
        [recovery.view addSubview:message];
        UILayoutGuide *guide = recovery.view.layoutMarginsGuide;
        [NSLayoutConstraint activateConstraints:@[
            [message.leadingAnchor constraintEqualToAnchor:guide.leadingAnchor],
            [message.trailingAnchor constraintEqualToAnchor:guide.trailingAnchor],
            [message.centerYAnchor constraintEqualToAnchor:guide.centerYAnchor]
        ]];
        self.window.rootViewController = recovery;
    }
    delegate.window = self.window;
    [self.window makeKeyAndVisible];

}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    AXAppDelegate *delegate = (AXAppDelegate *)UIApplication.sharedApplication.delegate;
    if (!delegate.dataReady) return;
    AXDataStore *store = AXDataStore.sharedInstance;
    if (store.hasPendingSaveFailure) [store savePendingChanges];
    [delegate presentStoreWarning];
}

- (void)sceneWillResignActive:(UIScene *)scene {
    [(AXAppDelegate *)UIApplication.sharedApplication.delegate applicationWillResignActive:UIApplication.sharedApplication];
}
@end
