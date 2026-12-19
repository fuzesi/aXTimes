//
//  AXDataStore.m
//  aXTimes
//
//  Created by fuesec on 5/9/13.
//  Copyright (c) 2013 aXimilate. All rights reserved.
//

#import "AXDataStore.h"

#import "NSDate+AXNSDateCategory.h"
#import "NSString+AXNSStringCategory.h"
#import "NSCalendar+AXNSCalendarCategory.h"

@interface AXDataStore ()
@property (nonatomic, strong) NSPersistentContainer *container;
@property (nonatomic) BOOL saving;
@property (nonatomic, copy) void (^pendingEditCompletion)(void);
@property (nonatomic, readwrite) BOOL hasPendingSaveFailure;
@end

static NSString *const dataModelName = @"DataModel";
static NSString *const storeName = @"aXTimes.sqlite";
static NSString *const storeOpenedKey = @"AXHasOpenedLocalSQLiteStore";

NSNotificationName const AXStoreReadFailed = @"AXStoreReadFailed";
NSNotificationName const AXStoreSaveFailed = @"AXStoreSaveFailed";

@implementation AXDataStore

static AXDataStore *sharedInstance = nil;

#pragma mark - lifecycle methods
+ (AXDataStore *)sharedInstance {
	DEFINE_SHARED_INSTANCE_USING_BLOCK (^{
											sharedInstance = [self new];
											return sharedInstance;
										});
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    NSURL *modelURL = [NSBundle.mainBundle URLForResource:dataModelName withExtension:@"momd"];
    NSManagedObjectModel *model = modelURL ? [[NSManagedObjectModel alloc] initWithContentsOfURL:modelURL] : nil;
    NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory
                                                          inDomains:NSUserDomainMask].lastObject;
    NSURL *url = [directory URLByAppendingPathComponent:storeName isDirectory:NO];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSError *error = nil;
    // Older versions only recorded SettingConstants.launchedOnce.
    BOOL existingInstall = [defaults boolForKey:storeOpenedKey] || [defaults boolForKey:@"settings_launchedOnce"];
    _container = [AXDataStore openStoreAtURL:url model:model allowCreation:!existingInstall error:&error];
    if (_container) {
        [defaults setBool:YES forKey:storeOpenedKey];
        [self setupObservers];
    } else {
        NSLog(@"Core Data store unavailable (%@, %ld)", error.domain, (long)error.code);
    }
    return self;
}

- (instancetype)initWithContainer:(NSPersistentContainer *)container {
    if (!container) return nil;
    self = [super init];
    if (self) {
        _container = container;
        [self setupObservers];
    }
    return self;
}

- (void)reportReadFailure:(NSError *)error {
    NSLog(@"Core Data read failed (%@, %ld)", error.domain, (long)error.code);
    [NSNotificationCenter.defaultCenter postNotificationName:AXStoreReadFailed object:self];
}

- (NSArray *)readRequest:(NSFetchRequest *)request inContext:(NSManagedObjectContext *)context {
    NSError *error = nil;
    NSArray *rows = [context executeFetchRequest:request error:&error];
    if (!rows) [self reportReadFailure:error];
    return rows;
}

- (NSUInteger)readCount:(NSFetchRequest *)request {
    NSError *error = nil;
    NSUInteger count = [self.managedObjectContext countForFetchRequest:request error:&error];
    if (error || count == NSNotFound) {
        [self reportReadFailure:error];
        return NSNotFound;
    }
    return count;
}

- (NSFetchedResultsController *)loadController:(NSFetchedResultsController *)controller {
    NSError *error = nil;
    if ([controller performFetch:&error]) return controller;
    [self reportReadFailure:error];
    return nil;
}

- (NSManagedObjectContext *)managedObjectContext {
    return self.container.viewContext;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setupObservers {
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(handleDataModelChange:)
     name:NSManagedObjectContextObjectsDidChangeNotification
     object:[self managedObjectContext]];
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(contextDidSave:)
     name:NSManagedObjectContextDidSaveNotification
     object:[self managedObjectContext]];
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(contextWillSave:)
     name:NSManagedObjectContextWillSaveNotification
     object:[self managedObjectContext]];
}

#pragma mark - public methods
// http://stackoverflow.com/questions/3256195/how-to-deal-with-temporary-nsmanagedobject-instances
- (NSManagedObject *)temporayManagedObjectForClass:(Class)clazz {
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass(clazz) inManagedObjectContext:self.managedObjectContext];
	NSManagedObject *unassociatedObject = [[NSManagedObject alloc] initWithEntity:entity insertIntoManagedObjectContext:nil];

	return unassociatedObject;
}

// http://stackoverflow.com/questions/3256195/how-to-deal-with-temporary-nsmanagedobject-instances
- (void)insertDetachedObject:(NSManagedObject *)object {
    NSManagedObjectContext *context = [self managedObjectContext];

    [context insertObject:object];
}

// http://stackoverflow.com/questions/5035057/how-to-get-core-data-object-from-specific-object-id
- (NSManagedObject *)fetchObjectWithManagedObjectIDWithChildContext:(NSManagedObjectID *)objectID andContext:(NSManagedObjectContext *)childContext {
    if (childContext.parentContext == nil) {
        NSManagedObjectContext *context = [self managedObjectContext];
        childContext.parentContext = context;
    }
    
    NSError *error = nil;
    NSManagedObject *returnObject = nil;
    returnObject = [childContext existingObjectWithID:objectID error:&error];
    if (!returnObject) [self reportReadFailure:error];
    return returnObject;
    //might be interesting in future http://www.cocoawithlove.com/2008/08/safely-fetching-nsmanagedobject-by-uri.html
}

- (NSManagedObjectContext *)editingContext {
    NSManagedObjectContext *draft = [[NSManagedObjectContext alloc] initWithConcurrencyType:NSMainQueueConcurrencyType];
    draft.parentContext = self.managedObjectContext;
    return draft;
}

- (AXEditResult)commitEditingContext:(NSManagedObjectContext *)draft afterSave:(void (^)(void))afterSave {
    NSManagedObjectContext *parent = self.managedObjectContext;
    if (!NSThread.isMainThread || !parent || draft.concurrencyType != NSMainQueueConcurrencyType ||
        draft.parentContext != parent || self.saving || self.restoringData || self.preservingImportedMetadata) {
        return AXEditResultRejected;
    }
    // Never mix a new edit with a previous failed transaction.
    if (parent.hasChanges && ![self savePendingChanges]) return AXEditResultRejected;
    if (parent.hasChanges) return AXEditResultRejected;

    NSError *error = nil;
    self.saving = YES;
    BOOL accepted = [draft save:&error];
    self.saving = NO;
    if (!accepted) {
        NSLog(@"Core Data edit rejected (%@, %ld)", error.domain, (long)error.code);
        return AXEditResultRejected;
    }
    // Once staged, retry only the parent. Replaying a draft could duplicate inserts.
    self.pendingEditCompletion = afterSave;
    return [self savePendingChanges] ? AXEditResultSaved : AXEditResultPending;
}

- (void)deleteObject:(NSManagedObject *)object {
	NSManagedObjectContext *context = [self managedObjectContext];

	[context deleteObject:object];
}

- (NSArray *)getAllManagedObjectsForClass:(Class)clazz {
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass(clazz) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

- (NSUInteger)getCountForAllManagedObjectsForClass:(Class)clazz {
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass(clazz) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

    return [self readCount:fetchRequest];
}

- (NSArray *)getListDayEntriesDateBetween:(NSDate *)fromDate andDate:(NSDate *)toDate {
	return [self standardFetchWithBeginDate:fromDate andEndDate:toDate];
}

- (NSArray<DayEntry *> *)getDayEntriesForDate:(NSDate *)date {
	NSCalendar *cal = [NSCalendar defaultCalendar_Static:YES];
	NSDateComponents *components = [cal components:CALENDARUNITCOMPONENTS fromDate:date];

	[components setHour:0];
	[components setMinute:0];
	[components setSecond:0];

	NSDate *todayMidnightDate = [cal dateFromComponents:components];

	[components setHour:23];
	[components setMinute:59];
	[components setSecond:59];

	NSDate *todayEndDate =  [NSDate dateWithTimeInterval:0.999 sinceDate:[cal dateFromComponents:components]];

	NSArray *fetchedObjects = [self standardFetchWithBeginDate:todayMidnightDate andEndDate:todayEndDate];

	if (fetchedObjects == nil) {
		return nil;
	} else if ([fetchedObjects count] == 0) {
		return fetchedObjects;
	}
	return fetchedObjects;
}

- (NSArray *)standardFetchWithBeginDate:(NSDate *)checkInDate andEndDate:(NSDate *)checkOutDate {
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription
                                   entityForName:NSStringFromClass([DayEntry class])
                                   inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];
	NSPredicate *predicate = [NSPredicate
                              predicateWithFormat:@"((checkInTime >= %@) AND (checkInTime <= %@))",
                              checkInDate,
                              checkOutDate];
	[fetchRequest setPredicate:predicate];
    
	NSSortDescriptor *sortDescriptor = [[NSSortDescriptor alloc]
                                        initWithKey:@"checkInTime"
                                        ascending:YES];
    [fetchRequest setSortDescriptors:@[sortDescriptor]];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

- (NSArray *)getListDayEntryForMonthInDetailView:(NSDate *)date {
    NSCalendar *cal = [NSCalendar defaultCalendar_Static:YES];

	NSDateComponents *components = [cal components:CALENDARUNITCOMPONENTS fromDate:date];

	[components setHour:0];
	[components setMinute:0];
	[components setSecond:0];
	[components setDay:1];

	NSDate *monthStart = [cal dateFromComponents:components];

	[components setHour:23];
	[components setMinute:59];
	[components setSecond:59];

	NSRange days = [cal rangeOfUnit:NSCalendarUnitDay
							 inUnit:NSCalendarUnitMonth
							forDate:date];

	[components setDay:days.length];

	NSDate *monthEnd = [NSDate dateWithTimeInterval:0.999 sinceDate:[cal dateFromComponents:components]];

	return [self standardFetchWithBeginDate:monthStart andEndDate:monthEnd];
}

#pragma mark - working week settings methods
- (NSArray *)getListWorkingWeekSettingsForDate:(NSDate *)date {
	NSNumberFormatter *numberFormatter = [NSNumberFormatter new];

	[numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
	NSDateFormatter *dateFormatter = [NSDateFormatter new];
	[dateFormatter setLocale:[NSLocale currentLocale]];
	[dateFormatter setDateFormat:@"yyyy"];
	NSNumber *yearNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];
	[dateFormatter setDateFormat:@"MM"];
	NSNumber *monthNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];
	[dateFormatter setDateFormat:@"dd"];
	NSNumber *dayNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];

	NSString *predicateForDate = [NSString stringWithFormat:@"((year = %@) AND (month = %@) AND (day >= %@)) OR ((year = %@) AND (month > %@) AND (day >=%@))  OR ((year > %@) AND (month => %@) AND (day => %@))",
                                  yearNumber,
                                  monthNumber,
                                  dayNumber,
                                  yearNumber,
                                  monthNumber,
                                  @1,
                                  yearNumber,
                                  @1,
                                  @1];

	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([WorkingWeekSetting class])
                                              inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"validUntil" ascending:YES];
	[fetchRequest setSortDescriptors:[NSArray arrayWithObject:dateSort]];

	//	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"(%@ <= validUntil)", date];
	NSPredicate *predicate = [NSPredicate predicateWithFormat:predicateForDate];
	[fetchRequest setPredicate:predicate];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

- (NSArray *)standardSummaryFetchWorkingWeekSettingsWithPredicate:(NSString *)predicate {
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([WorkingWeekSetting class]) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"year" ascending:YES];
	[fetchRequest setSortDescriptors:[NSArray arrayWithObject:dateSort]];
	NSPredicate *tempPredicate = [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%@", predicate]];

	[fetchRequest setPredicate:tempPredicate];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

- (WorkingWeekSetting *)getLatestWorkingWeekSettingForDate:(NSDate *)date {
    return [self getLatestWorkingWeekSettingForDate:date readFailed:NULL];
}

- (WorkingWeekSetting *)getLatestWorkingWeekSettingForDate:(NSDate *)date readFailed:(BOOL *)failed {
	NSNumberFormatter *numberFormatter = [NSNumberFormatter new];

	[numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
	NSDateFormatter *dateFormatter = [NSDateFormatter new];
	[dateFormatter setLocale:[NSLocale currentLocale]];
	[dateFormatter setDateFormat:@"yyyy"];
	NSNumber *yearNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];
	[dateFormatter setDateFormat:@"MM"];
	NSNumber *monthNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];
	[dateFormatter setDateFormat:@"dd"];
	NSNumber *dayNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];

	NSString *predicateForDate = [NSString stringWithFormat:@"((year = %@) AND (month = %@) AND (day >= %@)) OR ((year = %@) AND (month > %@) AND (day >=%@))  OR ((year > %@) AND (month => %@) AND (day => %@))", yearNumber, monthNumber, dayNumber, yearNumber, monthNumber, [NSNumber numberWithInt:1], yearNumber, [NSNumber numberWithInt:1], [NSNumber numberWithInt:1]];

	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([WorkingWeekSetting class]) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"validUntil" ascending:YES];
	[fetchRequest setSortDescriptors:[NSArray arrayWithObject:dateSort]];

	[fetchRequest setFetchLimit:1];

	//	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"(%@ <= validUntil)", date];
	NSPredicate *predicate = [NSPredicate predicateWithFormat:predicateForDate];
	[fetchRequest setPredicate:predicate];

	NSArray *rows = [self readRequest:fetchRequest inContext:self.managedObjectContext];
    if (failed) *failed = (rows == nil);
    return rows.firstObject;
}

#pragma mark - day types methods
- (NSArray *)getListDayTypesForTimeUnit:(SummaryUnit)unit andDate:(NSDate *)date withType:(DayTypus)type {
	NSArray *returnArray = [NSArray new];

	switch (unit) {
		case SummaryUnitWeek :
			returnArray = [self getListDayTypesForWeek:date withType:type];
			break;
		case SummaryUnitMonth :
			returnArray = [self getListDayTypesForMonth:date withType:type];
			break;
		case SummaryUnitYear :
			returnArray = [self getListDayTypesForYear:date withType:type];
			break;
		default :
			break;
	}
	return returnArray;
}

- (NSArray *)getListDayTypesForMonth:(NSDate *)date withType:(DayTypus)type {
	NSNumberFormatter *numberFormatter = [NSNumberFormatter new];

	[numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
	NSDateFormatter *dateFormatter = [NSDateFormatter new];
	[dateFormatter setLocale:[NSLocale currentLocale]];
	[dateFormatter setDateFormat:@"yyyy"];
	NSNumber *yearNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];
	[dateFormatter setDateFormat:@"MM"];
	NSNumber *monthNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];

	return [self standardSummaryFetchDayTypesWithType:type withPredicateStart:[NSString stringWithFormat:@"(year == %@) AND (month == %@)", yearNumber, monthNumber]];
}

- (NSArray *)getListDayTypesForWeek:(NSDate *)date withType:(DayTypus)type {
	NSNumberFormatter *numberFormatter = [NSNumberFormatter new];

	[numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
	NSDateFormatter *dateFormatter = [NSDateFormatter new];
	[dateFormatter setLocale:[NSLocale currentLocale]];
	[dateFormatter setDateFormat:@"yyyy"];
	NSNumber *yearNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];
	[dateFormatter setDateFormat:@"MM"];
	NSNumber *monthNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];

    NSDate *weekStart = [date weekBeginning];

	[dateFormatter setDateFormat:@"dd"];
	NSNumber *weekStartNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:weekStart]];

	NSLog(@"Original date is %@ and beginning of week is %@", date, weekStart);

    NSDate *weekEnd = [[weekStart addDays:7] addMinutes:-1];
	NSNumber *weekEndNumber = [numberFormatter numberFromString:[dateFormatter stringFromDate:weekEnd]];

	[dateFormatter setDateFormat:@"yyyy"];
	NSNumber *yearNumberEnd = [numberFormatter numberFromString:[dateFormatter stringFromDate:weekEnd]];
	[dateFormatter setDateFormat:@"MM"];
	NSNumber *monthNumberEnd = [numberFormatter numberFromString:[dateFormatter stringFromDate:weekEnd]];

	NSString *predicate = @"";
	if ([monthNumber compare:monthNumberEnd] != NSOrderedSame) {
        // woche schneidet zwei monate
        // und jahr könnte auch anders sein
		predicate = [NSString stringWithFormat:@"(((year == %@) AND (month == %@) AND (day => %@) AND (day =< 31)) OR ((year == %@) AND (month == %@) AND (day => 1) AND (day =< %@)))", yearNumber, monthNumber, weekStartNumber, yearNumberEnd, monthNumberEnd, weekEndNumber];
	} else {
		predicate = [NSString stringWithFormat:@"((year == %@) AND (month == %@) AND (day => %@) AND (day =< %@))", yearNumber, monthNumber, weekStartNumber, weekEndNumber];
	}

	DebugLog(@"Original date is %@ and end of week is %@", date, weekEnd);

	return [self standardSummaryFetchDayTypesWithType:type
                                   withPredicateStart:predicate];
}

- (NSArray *)getListDayTypesForYear:(NSDate *)date withType:(DayTypus)type {
	NSNumberFormatter *numberFormatter = [NSNumberFormatter new];

	[numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
	NSDateFormatter *dateFormatter = [NSDateFormatter new];
	[dateFormatter setLocale:[NSLocale currentLocale]];
	[dateFormatter setDateFormat:@"yyyy"];
	NSNumber *numberToLookFor = [numberFormatter numberFromString:[dateFormatter stringFromDate:date]];

	return [self standardSummaryFetchDayTypesWithType:type
                                   withPredicateStart:[NSString stringWithFormat:@"(year == %@)", numberToLookFor]];
}

- (NSArray *)standardSummaryFetchDayTypesWithType:(DayTypus)type withPredicateStart:(NSString *)predicate {
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([DayType class]) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	// TODO sort descriptor?
	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"year" ascending:YES];
	[fetchRequest setSortDescriptors:[NSArray arrayWithObject:dateSort]];
	NSPredicate *tempPredicate = nil;
	NSNumber *yesBoolean = [NSNumber numberWithBool:YES];
	switch (type) {
		case DayTypusVacationDay :
			tempPredicate = [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%@ AND (vacation == %@)", predicate, yesBoolean]];
			break;
		case DayTypusSickDay :
			tempPredicate = [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%@ AND (sickness == %@)", predicate, yesBoolean]];
			break;
		case DayTypusHoliday :
			tempPredicate = [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%@ AND (holiday == %@)", predicate, yesBoolean]];
			break;
		case DayTypusNotAWorkingDay : {
			NSNumber *noBoolean = [NSNumber numberWithBool:NO];

			tempPredicate = [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%@ AND (holiday == %@) AND (sickness == %@) AND (vacation == %@) AND (work == %@)", predicate, noBoolean, noBoolean, noBoolean, noBoolean]];
			break;
		}

		default :
			tempPredicate = [NSPredicate predicateWithFormat:[NSString stringWithFormat:@"%@", predicate]];
			break;
	}

	[fetchRequest setPredicate:tempPredicate];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

- (DayType *)getDayTypeForCalendarDay:(NSDate *)calendarDate {
    return [self getDayTypeForCalendarDay:calendarDate readFailed:NULL];
}

- (DayType *)getDayTypeForCalendarDay:(NSDate *)calendarDate readFailed:(BOOL *)failed {
	NSDateFormatter *dayFormatter = [NSDateFormatter new];

	[dayFormatter setLocale:[NSLocale currentLocale]];
	[dayFormatter setDateFormat:@"yyyy_MM_dd"];
	NSString *calendarDay = [dayFormatter stringFromDate:calendarDate];

	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([DayType class]) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"(calendarDay == %@)", calendarDay];
	[fetchRequest setPredicate:predicate];

	NSArray *rows = [self readRequest:fetchRequest inContext:self.managedObjectContext];
    if (failed) *failed = (rows == nil);
    return rows.firstObject;
}

#pragma mark - comment methods
- (Comment *)getComment:(NSString *)comment {
    return [self getComment:comment readFailed:NULL];
}

- (Comment *)getComment:(NSString *)comment readFailed:(BOOL *)failed {
    return [self getComment:comment inContext:self.managedObjectContext readFailed:failed];
}

- (Comment *)getComment:(NSString *)comment inContext:(NSManagedObjectContext *)context readFailed:(BOOL *)failed {
    NSFetchRequest *request = [NSFetchRequest fetchRequestWithEntityName:NSStringFromClass(Comment.class)];
    request.fetchLimit = 1;
    request.predicate = [NSPredicate predicateWithFormat:@"commentText == %@", comment.trim];
    NSArray *rows = [self readRequest:request inContext:context];
    if (failed) *failed = (rows == nil);
    return rows.firstObject;
}

- (NSUInteger)getCountCommentsAll{
    NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([Comment class]) inManagedObjectContext:self.managedObjectContext];
    
	[fetchRequest setEntity:entity];
    
	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"lastUsedDate" ascending:NO];
    NSSortDescriptor *usedSort = [[NSSortDescriptor alloc] initWithKey:@"usage" ascending:NO];

	[fetchRequest setSortDescriptors:[NSArray arrayWithObjects:dateSort, usedSort, nil]];
    
    return [self readCount:fetchRequest];
}

- (NSUInteger)getCountCommentsFrequent{
    NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([Comment class]) inManagedObjectContext:self.managedObjectContext];
    
	[fetchRequest setEntity:entity];
    
    NSSortDescriptor *usedSort = [[NSSortDescriptor alloc] initWithKey:@"usage" ascending:NO];
	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"lastUsedDate" ascending:NO];
    
	[fetchRequest setSortDescriptors:[NSArray arrayWithObjects:usedSort, dateSort, nil]];

    NSDate *currentDate = [NSDate date];
    NSLog(@"Current Date = %@", currentDate);
    
    NSDateComponents *dateComponents = [NSDateComponents new];
    dateComponents.month = -6;
    
    NSDate *newDate = [[NSCalendar currentCalendar] dateByAddingComponents:dateComponents toDate:currentDate options:0];
    NSLog(@"Date = %@", newDate);
    
	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"lastUsedDate > %@", newDate];
	[fetchRequest setPredicate:predicate];
    
    return [self readCount:fetchRequest];
}

- (NSArray *)getCommentsAllWithLimit:(NSUInteger)limit withOffset:(NSUInteger)offset{
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([Comment class]) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"lastUsedDate" ascending:NO];
    NSSortDescriptor *usedSort = [[NSSortDescriptor alloc] initWithKey:@"usage" ascending:NO];
    
	[fetchRequest setSortDescriptors:[NSArray arrayWithObjects:dateSort, usedSort, nil]];
	[fetchRequest setFetchLimit:limit];
    
    [fetchRequest setFetchOffset:offset];
    
//    NSDictionary *entityProperties = [entity propertiesByName];
//    [fetchRequest setReturnsDistinctResults:YES];
//    [fetchRequest setPropertiesToFetch:[NSArray arrayWithObject:[entityProperties objectForKey:@"comment"]]];
//    [fetchRequest setResultType:NSDictionaryResultType];

//	// http://stackoverflow.com/questions/22083156/core-data-nspredicate-to-filter-out-empty-string-working-incorrect
//	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"comment MATCHES %@", @".{1,}"];
//	[fetchRequest setPredicate:predicate];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

- (NSArray *)getCommentsFrequentWithLimit:(NSUInteger)limit withOffset:(NSUInteger)offset;{
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([Comment class]) inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];
    [fetchRequest setFetchOffset:offset];

    NSSortDescriptor *usedSort = [[NSSortDescriptor alloc] initWithKey:@"usage" ascending:NO];
	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"lastUsedDate" ascending:NO];
    
	[fetchRequest setSortDescriptors:[NSArray arrayWithObjects:usedSort, dateSort, nil]];
	[fetchRequest setFetchLimit:limit];
    
    NSDate *currentDate = [NSDate date];
    NSLog(@"Current Date = %@", currentDate);
    
    NSDateComponents *dateComponents = [NSDateComponents new];
    dateComponents.month = -6;
    
    NSDate *newDate = [[NSCalendar currentCalendar] dateByAddingComponents:dateComponents toDate:currentDate options:0];
    NSLog(@"Date = %@", newDate);
    
	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"lastUsedDate > %@", newDate];
	[fetchRequest setPredicate:predicate];

    return [self readRequest:fetchRequest inContext:self.managedObjectContext];
}

#pragma mark - summary fetch day entries

- (NSArray *)getListDayEntryForMonth:(NSDate *)date {
	NSDate *monthStart = [date monthBeginning];
	DebugLog(@"Original date is %@ and beginning of month is %@", date, monthStart);

    NSDate *monthEnd = [monthStart addMonths:1];
	DebugLog(@"Original date is %@ and end of month is %@", date, monthEnd);
    
	return [self standardSummaryFetchWithCheckIn:monthStart
                                     andCheckOut:monthEnd];
}

- (NSArray *)getListDayEntryForYear:(NSDate *)date {
    NSCalendar *cal = [NSCalendar defaultCalendar_Static:YES];

	NSDateComponents *components = [cal components:CALENDARUNITCOMPONENTS fromDate:date];

	[components setHour:0];
	[components setMinute:0];
	[components setSecond:0];
	[components setDay:1];
	[components setMonth:1];

	NSDate *yearStart = [cal dateFromComponents:components];
	DebugLog(@"Original date is %@ and beginning of year is %@", date, yearStart);

    NSDate *yearEnd = [yearStart addYears:1];

    DebugLog(@"Original date is %@ and end of year is %@", date, yearEnd);

	return [self standardSummaryFetchWithCheckIn:yearStart andCheckOut:yearEnd];
}

- (NSArray *)standardSummaryFetchWithCheckIn:(NSDate *)checkInDate andCheckOut:(NSDate *)checkOutDate {
	NSDate *timeZoneIncludedBeginDate = [checkInDate addDays:-1];
	NSDate *timeZoneIncludedEndDate = [checkOutDate addDays:1]; //TODO warum

	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription
                                   entityForName:NSStringFromClass([DayEntry class])
                                   inManagedObjectContext:self.managedObjectContext];

	[fetchRequest setEntity:entity];

	NSSortDescriptor *dateSort = [[NSSortDescriptor alloc] initWithKey:@"checkInTime" ascending:YES];
	[fetchRequest setSortDescriptors:[NSArray arrayWithObject:dateSort]];

	NSPredicate *predicate = [NSPredicate
                              predicateWithFormat:@"(checkOutTime != nil AND (checkInTime >= %@) AND (checkInTime <= %@))",
                              timeZoneIncludedBeginDate,
                              timeZoneIncludedEndDate];
	[fetchRequest setPredicate:predicate];

    NSArray *fetchedResults = [self readRequest:fetchRequest inContext:self.managedObjectContext];
    if (!fetchedResults) {
        return nil;
	} else {
		NSMutableArray *tempFetchedResults = [NSMutableArray arrayWithArray:fetchedResults];

		NSArray *actuallyNotInThisMonth = [tempFetchedResults filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"(checkInTime < %@ OR checkInTime > %@)", checkInDate, checkOutDate]];

		for (DayEntry *entry in actuallyNotInThisMonth) {
			if ([entry.checkInTimeZone isEqualToString:[[NSTimeZone systemTimeZone] name]]) {
				[tempFetchedResults removeObject:entry];
			} else {
				if (([entry.checkInTime compare:checkInDate] == NSOrderedAscending &&
                     ![entry.checkInTime isSameDay:checkInDate withReceiverTimeZoneName:entry.checkInTimeZone andInputTimeZoneName:[[NSTimeZone systemTimeZone] name]]) ||
                    ([entry.checkInTime compare:checkOutDate] == NSOrderedDescending &&
                     ![entry.checkInTime isSameDay:checkOutDate withReceiverTimeZoneName:entry.checkInTimeZone andInputTimeZoneName:[[NSTimeZone systemTimeZone] name]])) {
					[tempFetchedResults removeObject:entry];
				}
			}
		}

		return tempFetchedResults;
	}
}

#pragma mark - project methods

- (Project *)getBasicProject {
    return [self getBasicProjectWithContext:nil];
}

- (Project *)getBasicProjectWithContext:(NSManagedObjectContext *)context {
    // create a fetch request from template
    NSManagedObjectContext *currentContext;
    NSFetchRequest *fetchRequest;
    NSArray *fetchedObjects;
    
    if (context == nil) {
        currentContext = self.managedObjectContext;
    } else {
        currentContext = context;
    }
    
    fetchRequest = [self.container.managedObjectModel
                    fetchRequestTemplateForName:@"BasicProject_Request"];
    
    fetchedObjects = [self readRequest:fetchRequest inContext:currentContext];
    if ([fetchedObjects firstObject]) {
        return [fetchedObjects firstObject];
    }
    DebugLog(@"SEVERE: project should not be nil");
    return nil;
}

- (NSFetchedResultsController *)getAllActiveCustomersWithContext:(NSManagedObjectContext *)context {
    NSFetchRequest *fetchRequest;
    NSEntityDescription *entity;
    NSFetchedResultsController *aFetchedResultsController;
    NSSortDescriptor *sortDescriptor;
    NSArray *sortDescriptors;
    NSPredicate *predicate;
    
    fetchRequest = [NSFetchRequest new];
    entity = [NSEntityDescription
              entityForName:NSStringFromClass([Customer class])
              inManagedObjectContext:context];
    [fetchRequest setEntity:entity];
    
    sortDescriptor = [[NSSortDescriptor alloc]
                      initWithKey:@"displayName"
                      ascending:YES];
    sortDescriptors = @[sortDescriptor];
    [fetchRequest setSortDescriptors:sortDescriptors];
    
    predicate = [NSPredicate
                 predicateWithFormat:@"active == %@", @YES];
    [fetchRequest setPredicate:predicate];
    
    aFetchedResultsController = [[NSFetchedResultsController alloc]
                                 initWithFetchRequest:fetchRequest
                                 managedObjectContext:context
                                 sectionNameKeyPath:nil cacheName:nil];
    return [self loadController:aFetchedResultsController];
}

- (NSFetchedResultsController *)getAllEntitiesFetchedResultsControllerForClass:(Class)clazz withSortDescriptorKey:(NSString *)descriptorKey sectionNameKeyPath:(NSString *)sectionNameKey {
    NSFetchRequest *fetchRequest = [NSFetchRequest new];
    NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass(clazz) inManagedObjectContext:self.managedObjectContext];
    
    [fetchRequest setEntity:entity];
    // Edit the sort key as appropriate.
    
    NSSortDescriptor *sortDescriptor = [[NSSortDescriptor alloc] initWithKey:descriptorKey ascending:YES];
    NSArray *sortDescriptors = @[sortDescriptor];
    
    [fetchRequest setSortDescriptors:sortDescriptors];
    
    NSFetchedResultsController *aFetchedResultsController = [[NSFetchedResultsController alloc] initWithFetchRequest:fetchRequest managedObjectContext:self.managedObjectContext sectionNameKeyPath:sectionNameKey cacheName:nil];
    
    return [self loadController:aFetchedResultsController];
}

- (NSFetchedResultsController *)getAllDayEntryEntities {
    return [self getAllEntitiesFetchedResultsControllerForClass:[DayEntry class] withSortDescriptorKey:@"checkInTime" sectionNameKeyPath:@"dayKey"];
}

- (NSFetchedResultsController *)getAllDayEntryEntitiesHonouringFilter {
    NSFetchRequest *fetchRequest = [NSFetchRequest new];
    NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([DayEntry class]) inManagedObjectContext:self.managedObjectContext];
    
    [fetchRequest setEntity:entity];
    // Edit the sort key as appropriate.
    
    NSSortDescriptor *sortDescriptor = [[NSSortDescriptor alloc] initWithKey:@"checkInTime" ascending:YES];
    NSArray *sortDescriptors = @[sortDescriptor];
    
    [fetchRequest setSortDescriptors:sortDescriptors];
    
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"project.filterActive == %@", @YES];
    [fetchRequest setPredicate:predicate];
    
    
    NSFetchedResultsController *aFetchedResultsController = [[NSFetchedResultsController alloc] initWithFetchRequest:fetchRequest managedObjectContext:self.managedObjectContext sectionNameKeyPath:@"dayKey" cacheName:nil];
    
    return [self loadController:aFetchedResultsController];
}

- (NSFetchedResultsController *)getAllDayTypeEntities {
    return [self getAllEntitiesFetchedResultsControllerForClass:[DayType class] withSortDescriptorKey:@"calendarDate" sectionNameKeyPath:@"dayKey"];
}

- (NSFetchedResultsController *)getAllWorkingWeekSettingEntities {
    return [self getAllEntitiesFetchedResultsControllerForClass:[WorkingWeekSetting class] withSortDescriptorKey:@"validUntil" sectionNameKeyPath:@"dayKey"];
}

- (NSFetchedResultsController *)getAllActiveProjects {
    return [self getAllActiveProjectsWithContext:nil];
}

- (NSFetchedResultsController *)getAllActiveProjectsWithContext:(NSManagedObjectContext *)context {
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"active == %@ AND name != %@ AND basicProject == %@ AND parent == %@", @YES, BASIC_GLOBAL_PROJECT_NAME, @NO, nil];
    return [self getProjectsWithPredicate:predicate
                              withContext:context];
}

- (NSFetchedResultsController *)getAllProjects {
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"parent == %@", nil];
    
    return [self getProjectsWithPredicate:predicate
                              withContext:nil];
}

- (NSFetchedResultsController *)runningProjects:(NSManagedObjectContext *)context
                                    withinStart:(NSDate *)start
                                         andEnd:(NSDate *)end {
    NSDate *finalStart;
    NSDate *finalEnd;
    
    if (start == nil) {
        finalStart = [NSDate date];
    } else {
        finalStart = start;
    }
    
    if (end == nil) {
        finalEnd = [NSDate date];
    } else {
        finalEnd = end;
    }
    
    NSPredicate *predicate = [NSPredicate
                              predicateWithFormat:@"parent == %@ AND fromDate <= %@ AND (toDate == %@ OR toDate >= %@)",
                              nil,
                              finalStart,
                              nil,
                              finalEnd];
    
    return [self getProjectsWithPredicate:predicate
                              withContext:context];
}

- (NSFetchedResultsController *)getAllProjectsWithoutBasic {
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"parent == %@ AND name != %@  AND basicProject == %@", nil, BASIC_GLOBAL_PROJECT_NAME, @NO];
    return [self getProjectsWithPredicate:predicate
                              withContext:nil];
}

- (NSFetchedResultsController *)getAllProjectsWithFilterActivated {
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"parent == %@ AND filterActive == %@", nil, @YES];
    return [self getProjectsWithPredicate:predicate
                              withContext:nil];
}

- (NSFetchedResultsController *)getAllProjectsWithFilterAndPartialFilterActivated {
    NSPredicate *predicate = [NSPredicate predicateWithFormat:@"parent == %@ AND (filterActive == %@ OR partialFilterActive == %@)", nil, @YES, @YES];
    return [self getProjectsWithPredicate:predicate
                              withContext:nil];
}

- (NSFetchedResultsController *)getProjectsWithPredicate:(NSPredicate *)predicate
                                             withContext:(NSManagedObjectContext *)context {
    NSManagedObjectContext *currentContext;
    NSFetchRequest *fetchRequest;
    NSEntityDescription *entity;
    NSFetchedResultsController *aFetchedResultsController;
    if (context == nil) {
        currentContext = self.managedObjectContext;
    } else {
        currentContext = context;
    }
    
    fetchRequest = [NSFetchRequest new];
    entity = [NSEntityDescription
              entityForName:NSStringFromClass([Project class])
              inManagedObjectContext:currentContext];


	[fetchRequest setEntity:entity];
	// Edit the sort key as appropriate.

	NSSortDescriptor *sortDescriptor = [[NSSortDescriptor alloc] initWithKey:@"name" ascending:YES];
	NSArray *sortDescriptors = [NSArray arrayWithObjects:sortDescriptor, nil];

	[fetchRequest setSortDescriptors:sortDescriptors];
	[fetchRequest setPredicate:predicate];

	// Edit the section name key path and cache name if appropriate.
	// nil for section name key path means "no sections".
	aFetchedResultsController = [[NSFetchedResultsController alloc]
                                 initWithFetchRequest:fetchRequest
                                 managedObjectContext:currentContext
                                 sectionNameKeyPath:nil
                                 cacheName:nil];

    return [self loadController:aFetchedResultsController];
}

- (NSFetchedResultsController *)getAllActiveCustomers {
    return [self getAllActiveCustomersWithContext:self.managedObjectContext];
}

- (NSInteger)projectPosition {
	NSFetchRequest *fetchRequest = [NSFetchRequest new];
	NSEntityDescription *entity = [NSEntityDescription entityForName:NSStringFromClass([Project class]) inManagedObjectContext:self.managedObjectContext];
	[fetchRequest setEntity:entity];
    
    NSSortDescriptor *sortDescriptor = [[NSSortDescriptor alloc] initWithKey:@"position" ascending:NO];
    NSArray *sortDescriptors = [NSArray arrayWithObjects:sortDescriptor, nil];
    [fetchRequest setSortDescriptors:sortDescriptors];
    
	NSPredicate *predicate = [NSPredicate predicateWithFormat:@"active == %@", [NSNumber numberWithBool:YES]];
	[fetchRequest setPredicate:predicate];
    
    fetchRequest.fetchLimit = 1;

    NSArray *answer = [self readRequest:fetchRequest inContext:self.managedObjectContext];
    if (!answer) return NSNotFound;
    Project *project = answer.firstObject;
    return project ? project.position.integerValue + 1 : 0;
}

#pragma mark - private methods

- (void)handleDataModelChange:(NSNotification *)notification {
    // Restore owns the parent save and must see any error before applying settings.
    [self savePendingChanges];
}

- (void)contextDidSave:(NSNotification *)notification {
    NSSet *deletedObjects = [[notification userInfo] objectForKey:NSDeletedObjectsKey];
//    NSSet *updatedObjects = [[notification userInfo] objectForKey:NSUpdatedObjectsKey];
    NSSet *insertedObjects = [[notification userInfo] objectForKey:NSInsertedObjectsKey];
    
//    NSLog(@"insertObjects: %@", [insertedObjects description]);
//    NSLog(@"deletedObjects: %@", [deletedObjects description]);
//    NSLog(@"updatedObjects: %@", [updatedObjects description]);
    
    for (NSManagedObject *object in deletedObjects) {
        if ([object isKindOfClass:[DayEntry class]]) {
            DayEntry *dayEntry = (DayEntry *)object;
            // old comment
            if (![[dayEntry.comment trim] isEqualToString:@""]) {
                BOOL failed = NO;
                Comment *comment = [self getComment:dayEntry.comment readFailed:&failed];
                if (failed) continue;
                if([comment.usage isEqualToNumber:@(1)]){
                    [self deleteObject:comment];
                } else {
                    comment.usage = @([comment.usage intValue] - 1);
                }
            }
        }
    }
    
    for (NSManagedObject *object in insertedObjects) {
        if ([object isKindOfClass:[DayEntry class]]) {
            // new comment or updated comment
            DayEntry *dayEntry = (DayEntry *)object;
            
            if (dayEntry.comment &&
                ![[dayEntry.comment trim] isEqualToString:@""]) {
                BOOL failed = NO;
                Comment *comment = [self getComment:dayEntry.comment readFailed:&failed];
                if (failed) continue;
                if (comment) {
                    comment.usage = @([comment.usage intValue] + 1);
                    comment.lastUsedDate = [NSDate date];
                } else {
                    comment = [[self managedObjectContext] newCommentEntityWithComment:dayEntry.comment];
                }
            }
        }
    }
}

- (BOOL)savePendingChanges {
    // Restore owns its transaction. Never roll back edits from a normal autosave.
    NSManagedObjectContext *context = self.managedObjectContext;
    if (!context || self.restoringData || self.preservingImportedMetadata || self.saving) return NO;
    self.saving = YES;
    NSError *error = nil;
    BOOL saved = !context.hasChanges || [context save:&error];
    self.saving = NO;
    self.hasPendingSaveFailure = !saved;
    if (saved && self.pendingEditCompletion) {
        void (^completion)(void) = self.pendingEditCompletion;
        self.pendingEditCompletion = nil;
        completion();
    }
    if (!saved) {
        NSLog(@"Core Data save failed (%@, %ld)", error.domain, (long)error.code);
        [NSNotificationCenter.defaultCenter postNotificationName:AXStoreSaveFailed object:self];
    }
    return saved;
}

- (void)contextWillSave:(NSNotification *)notification {
    // If you change property values using primitive accessors, you avoid the possibility of infinite recursion, but Core Data will not notice the change you make.
    // https://developer.apple.com/library/mac/documentation/Cocoa/Reference/CoreDataFramework/Classes/NSManagedObject_Class/index.html

    if (self.preservingImportedMetadata) { return; }
    NSManagedObjectContext *context = [notification object];
    if ([context isEqual:self.managedObjectContext]) {
        NSDate *dateOfTheLastModification = [NSDate date];
        for (NSManagedObject *obj in [context insertedObjects]) {
            if ([obj respondsToSelector:@selector(creationDate)]) {
                [obj setPrimitiveValue:dateOfTheLastModification forKey:@"creationDate"];
            }
            if ([obj respondsToSelector:@selector(lastModifiedDate)]) {
                [obj setPrimitiveValue:dateOfTheLastModification forKey:@"lastModifiedDate"];
            }
            if ([obj respondsToSelector:@selector(identifier)]) {
                if ([obj primitiveValueForKey:@"identifier"] == nil) {
                    [obj setPrimitiveValue:[[NSUUID UUID] UUIDString] forKey:@"identifier"];
                }
                //                else {
                //                    DebugLog(@"identifier already set");
                //                }
            }
        }
        for (NSManagedObject *obj in [context updatedObjects]) {
            if ([obj respondsToSelector:@selector(lastModifiedDate)]) {
                [obj setPrimitiveValue:dateOfTheLastModification forKey:@"lastModifiedDate"];
            }
        }
        
    }
}

#pragma mark - Core Data stack

+ (NSPersistentContainer *)openStoreAtURL:(NSURL *)url
                                  model:(NSManagedObjectModel *)model
                         allowCreation:(BOOL)allowCreation
                                  error:(NSError **)error {
    if (!url.isFileURL || !model) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil];
        return nil;
    }

    // Never let an inaccessible file or a detached SQLite journal look like a fresh install.
    NSFileManager *files = NSFileManager.defaultManager;
    NSError *fileError = nil;
    NSDictionary *attributes = [files attributesOfItemAtPath:url.path error:&fileError];
    if (!attributes) {
        if (!allowCreation || ![fileError.domain isEqual:NSCocoaErrorDomain] ||
            fileError.code != NSFileReadNoSuchFileError) {
            if (error) *error = fileError;
            return nil;
        }
        for (NSString *suffix in @[@"-wal", @"-shm", @"-journal"]) {
            NSString *path = [url.path stringByAppendingString:suffix];
            if ([files fileExistsAtPath:path]) {
                if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
                return nil;
            }
        }
    } else if (![attributes.fileType isEqual:NSFileTypeRegular] || attributes.fileSize == 0) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError userInfo:nil];
        return nil;
    }

    NSPersistentStoreDescription *description = [NSPersistentStoreDescription persistentStoreDescriptionWithURL:url];
    description.type = NSSQLiteStoreType;
    description.shouldMigrateStoreAutomatically = YES;
    description.shouldInferMappingModelAutomatically = YES;
    // Existing controllers expect an immediately usable main-queue context at launch.
    description.shouldAddStoreAsynchronously = NO;
    NSPersistentContainer *container = [[NSPersistentContainer alloc] initWithName:dataModelName managedObjectModel:model];
    container.persistentStoreDescriptions = @[description];
    __block NSError *loadError = nil;
    [container loadPersistentStoresWithCompletionHandler:^(NSPersistentStoreDescription *loaded, NSError *failure) {
        loadError = failure;
    }];
    if (loadError || container.persistentStoreCoordinator.persistentStores.count != 1) {
        if (error) *error = loadError ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSPersistentStoreOpenError userInfo:nil];
        return nil;
    }
    return container;
}

@end
