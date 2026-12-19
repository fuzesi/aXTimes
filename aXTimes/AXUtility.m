//
//  AXUtility.m
//  aXTimes
//
//  Created by fuesec on 5/21/13.
//  Copyright (c) 2013 aXimilate. All rights reserved.
//

#import "AXUtility.h"
#import "NSCalendar+AXNSCalendarCategory.h"

@implementation AXUtility

+ (void)showWarning:(NSString *)message from:(UIViewController *)presenter {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:NSLS_WARNINGPOPUP
                                                                  message:message
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLS_OKPOPUP style:UIAlertActionStyleDefault handler:nil]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

+ (NSString *)localeToExportLanguageString:(NSString *)localeString {
	if ([localeString isEqualToString:NULLSTRING]) {
		NSString *deviceLanguageLocaleString = [[NSLocale preferredLanguages] objectAtIndex:0];
		NSLocale *locale = [[NSLocale alloc] initWithLocaleIdentifier:deviceLanguageLocaleString];
		NSString *language = [locale displayNameForKey:NSLocaleIdentifier value:deviceLanguageLocaleString];
		return [NSString stringWithFormat:@"%@ (%@)", NSLS_SYSTEM, language];
	}
	NSLocale *locale = [[NSLocale alloc] initWithLocaleIdentifier:localeString];
	NSString *language = [locale displayNameForKey:NSLocaleIdentifier value:localeString];

	return [NSString stringWithFormat:@"%@",  language];
}


+ (void)dayTypeChangedWithIndex:(NSInteger)selectedSegment withDate:(NSDate *)date {
    BOOL failed = NO;
    DayType *dayType = [[AXDataStore sharedInstance] getDayTypeForCalendarDay:date readFailed:&failed];
    if (failed) return;
    
    BOOL work = NO;
        
    if (selectedSegment == DayTypusNotAWorkingDay || selectedSegment == UISegmentedControlNoSegment) {
        WorkingWeekSetting *workingWeekSetting = [[AXDataStore sharedInstance] getLatestWorkingWeekSettingForDate:date readFailed:&failed];
        if (failed) return;
        NSCalendar *cal = [NSCalendar defaultCalendar_Static:YES];
        NSDateComponents *components = [cal components:CALENDARUNITCOMPONENTS fromDate:date];
        
        NSDate *tempDate =  [cal dateFromComponents:components];
        NSDateComponents *tempComponents = [cal components:NSCalendarUnitWeekday fromDate:tempDate];
        NSUInteger weekday = [tempComponents weekday];
        NSInteger position = [AXUtility standardizeWeekDayFromDateComponents:weekday];
        NSArray *settingsWorkingweek = nil;
        
        if (workingWeekSetting == nil) {
            settingsWorkingweek = [[SettingsManager new] workingWeek];
        } else {
            settingsWorkingweek = [workingWeekSetting workingWeek];
        }
        
        work = [((NSNumber *)settingsWorkingweek[position])boolValue];
    } else if (dayType == nil) {
        dayType = [[[AXDataStore sharedInstance] managedObjectContext] newDayTypeEntityForTargetDate:date];
    }
    
    switch (selectedSegment) {
        case DayTypusNotAWorkingDay :
            if (!work) {
                if (dayType != nil) {
                    [[AXDataStore sharedInstance] deleteObject:dayType];
                }
            } else {
                if (dayType == nil) {
                    dayType = [[[AXDataStore sharedInstance] managedObjectContext] newDayTypeEntityForTargetDate:date];
                }
                [dayType setOff];
            }
            break;
        case UISegmentedControlNoSegment :
            if (work) {
                if (dayType != nil) {
                    [[AXDataStore sharedInstance] deleteObject:dayType];
                }
            } else {
                if (dayType == nil) {
                    dayType = [[[AXDataStore sharedInstance] managedObjectContext] newDayTypeEntityForTargetDate:date];
                }
                [dayType setWork];
            }
            break;
        case DayTypusSickDay :
            [dayType setSickness];
            break;
        case DayTypusVacationDay :
            [dayType setVacation];
            break;
        case DayTypusHoliday :
            [dayType setHoliday];
            break;
        default :
            break;
    }
}

+ (void)dayTypeArrayChanged:(NSInteger)selectedSegment withDateArray:(NSMutableArray *)dateArray {
    for(NSDate* d in dateArray){
        [self dayTypeChangedWithIndex:selectedSegment withDate:d];
    }
}

//return value: week starts on monday with index 0
+ (NSUInteger)standardizeWeekDayFromDateComponents:(NSUInteger)weekDayFromComponents {
    return fmod(weekDayFromComponents + 5, 7);
}

+ (BOOL)acceptDraft:(NSManagedObjectContext *)draft from:(UIViewController *)presenter afterSave:(void (^)(void))completion {
    AXDataStore *store = AXDataStore.sharedInstance;
    AXEditResult result = [store commitEditingContext:draft afterSave:completion];
    if (result != AXEditResultRejected) return YES; // Pending writes use the global retry alert.
    if (!store.hasPendingSaveFailure) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self showWarning:NSLocalizedString(@"EditRejected", nil) from:presenter];
        });
    }
    return NO;
}

+ (BOOL)handleCommentChange:(DayEntry *)dayEntry andText:(NSString *)textViewString {
    if (!textViewString || [textViewString isEqualToString:dayEntry.comment]) return YES;
    NSManagedObjectContext *context = dayEntry.managedObjectContext;
    if (!context) return NO;
    // New entries are counted once by the parent did-save observer.
    if (dayEntry.isInserted || [dayEntry.comment.trim isEqualToString:textViewString.trim]) {
        dayEntry.comment = textViewString;
        return YES;
    }
    AXDataStore *store = AXDataStore.sharedInstance;
    BOOL failed = NO;
    Comment *old = dayEntry.comment.trim.length ? [store getComment:dayEntry.comment inContext:context readFailed:&failed] : nil;
    if (failed) return NO;
    Comment *next = textViewString.trim.length ? [store getComment:textViewString inContext:context readFailed:&failed] : nil;
    if (failed) return NO;
    if (next) {
        next.usage = @(next.usage.integerValue + 1);
        next.lastUsedDate = NSDate.date;
    } else if (textViewString.trim.length) {
        (void)[context newCommentEntityWithComment:textViewString.trim];
    }
    if (old.usage.integerValue == 1) [context deleteObject:old];
    else if (old) old.usage = @(old.usage.integerValue - 1);
    dayEntry.comment = textViewString;
    return YES;
}

@end
