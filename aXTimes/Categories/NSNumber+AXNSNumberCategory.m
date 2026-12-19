//
//  NSNumber+AXNSNumberCategory.m
//  aXTimes
//
//  Created by fuesec on 6/14/13.
//  Copyright (c) 2013 aXimilate. All rights reserved.
//

#import "NSNumber+AXNSNumberCategory.h"
#import "NSNumberFormatter+AXNSNumberFormatterCategory.h"

@implementation NSNumber (AXNSNumberCategory)

- (NSString *)stringValueNumberFormatted {
    return [[NSNumberFormatter defaultNumberFormatter_Static:YES] stringFromNumber:self];
}

- (NSNumber *)add:(NSNumber *)number {
    return [[self decimalNumber] decimalNumberByAdding:[number decimalNumber]];
}

@end
