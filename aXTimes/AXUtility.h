//
//  AXUtility.h
//  aXTimes
//
//  Created by fuesec on 5/21/13.
//  Copyright (c) 2013 aXimilate. All rights reserved.
//


@class UIViewController;

@interface AXUtility : NSObject

+ (NSString *)localeToExportLanguageString:(NSString *)localeString;

+ (NSUInteger)standardizeWeekDayFromDateComponents:(NSUInteger)weekDayFromComponents;

+ (void)dayTypeChangedWithIndex:(NSInteger)selectedSegment withDate:(NSDate *)date;

+ (void)dayTypeArrayChanged:(NSInteger)selectedSegment withDateArray:(NSMutableArray *)dateArray;

+ (BOOL)acceptDraft:(NSManagedObjectContext *)draft from:(UIViewController *)presenter afterSave:(void (^)(void))completion;

+ (BOOL)handleCommentChange:(DayEntry *)dayEntry andText:(NSString *)textViewString NS_SWIFT_NAME(updateComment(_:text:));

+ (void)showWarning:(NSString *)message from:(UIViewController *)presenter;

@end
