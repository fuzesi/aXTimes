//
//  AXOverviewViewController.h
//  aXTimes
//
//  Created by Christopher Füseschi on 31/05/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

#import <UIKit/UIKit.h>


@class SelectedDateViewModel;

@interface AXOverviewViewController : UIViewController<NSFetchedResultsControllerDelegate>

@property (strong, nonatomic) SelectedDateViewModel *selectedDateViewModel;
@property (strong, nonatomic) NSMutableArray *curDaySelectionArray;


@end

@interface AXCalendarDayCell : UIView
@property (nonatomic, strong) NSDate *date;
@property (nonatomic, weak) AXOverviewViewController *owner;
@property (nonatomic) CGFloat circleRatio;
@property (nonatomic) CGFloat dotRatio;
@property (nonatomic, readonly) UIView *squareView;
@property (nonatomic, readonly) UIView *circleView;
@property (nonatomic, readonly) UILabel *textLabel;
@property (nonatomic, strong) UIView *axSquare;
@property (nonatomic, strong) UIView *axCircle;
@property (nonatomic, strong) UIView *axDotsContainer;
@property (nonatomic, strong) NSMutableArray<UIView *> *axDots;
@property (nonatomic, strong) UILabel *axLabel;
- (void)setDotViewColors:(NSArray<UIColor *> *)colors;
@end
