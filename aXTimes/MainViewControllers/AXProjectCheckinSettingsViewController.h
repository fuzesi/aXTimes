//
//  AXProjectCheckinSettingsViewController.h
//  aXTimes
//
//  Created by Christopher Füseschi on 30/05/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_UI_ACTOR
@protocol AXProjectCheckinSettingsViewControllerProtocol <NSObject>
- (void)projectSelectionChanged:(Project *)project;
- (nullable Project *)relevantProject;
- (NSDate *)projectStart;
- (NSDate *)projectEnd;
@end

NS_SWIFT_UI_ACTOR
@protocol AXInitiateCheckInOnSpecificProjectProtocol <NSObject>
- (void)triggerCheckInOnProject:(Project *)project;
@end

NS_ASSUME_NONNULL_END
