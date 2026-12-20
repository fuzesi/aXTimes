//
//  AXTimeUnitSettingsTableViewController.h
//  aXTimes
//
//  Created by Christopher Füseschi on 03/05/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

#import <UIKit/UIKit.h>

NS_SWIFT_UI_ACTOR
@protocol AXTimeUnitSettingsTableViewControllerDelegate<NSObject>
- (void)setSelectedTimeUnit:(NSUInteger)timeUnitInMinutes;
@end
