//
//  AXOverviewViewController.m
//  aXTimes
//
//  Created by Christopher Füseschi on 31/05/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

#import <os/log.h>

#import "AXOverviewViewController.h"
#import "UIViewController+Container.h"
#import "AXDayEntriesListViewController.h"
#import "AXTimeLineViewController.h"
#import "NSDate+AXNSDateCategory.h"
#import "AXUtility.h"
#import "AXDayEntryEditViewController.h"
#import "UIViewController+AXSideMenu.h"
#import "AXRootViewController.h"
#import "NSDateFormatter+AXDateFormatters.h"
#import "UIImage+AXUIImageCategory.h"
#import "NSCalendar+AXNSCalendarCategory.h"

#import <AudioToolbox/AudioToolbox.h>

// UIKit weekday header, configured by the owning calendar view.
@interface AXCalendarWeekdayHeader : UIView
@property (nonatomic, strong) NSCalendar *calendar;
@property (nonatomic, strong) NSArray<UILabel *> *labels;
@end

@implementation AXCalendarWeekdayHeader
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSMutableArray<UILabel *> *labels = [NSMutableArray arrayWithCapacity:7];
        for (NSInteger i = 0; i < 7; i++) {
            UILabel *label = [UILabel new];
            label.textAlignment = NSTextAlignmentCenter;
            label.textColor = UIColor.blackColor;
            label.font = [UIFont systemFontOfSize:11];
            [self addSubview:label];
            [labels addObject:label];
        }
        self.labels = labels;
    }
    return self;
}
- (void)reload {
    NSCalendar *calendar = self.calendar;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = calendar.locale;
    formatter.timeZone = calendar.timeZone;
    NSArray<NSString *> *symbols = formatter.shortStandaloneWeekdaySymbols;
    for (NSUInteger i = 0; i < self.labels.count; i++) {
        NSUInteger index = (calendar.firstWeekday - 1 + i) % 7;
        self.labels[i].text = [symbols[index] uppercaseStringWithLocale:calendar.locale];
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds) / 7.0;
    for (NSUInteger i = 0; i < self.labels.count; i++) {
        self.labels[i].frame = CGRectMake(i * width, 0, width, CGRectGetHeight(self.bounds));
    }
}
@end

@class AXCalendarDayCell;
@class AXCalendarGridView;
@interface AXOverviewViewController (AXCalendarCallbacks)
- (void)prepareDayView:(AXCalendarDayCell *)dayView;
- (void)didTouchDayView:(AXCalendarDayCell *)dayView;
- (void)calendarDidSwipeToDate:(NSDate *)date;
@end



@implementation AXCalendarDayCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) { [self commonInit]; }
    return self;
}
- (void)setDate:(NSDate *)date { _date = date; [self reload]; }
- (void)commonInit {
    self.clipsToBounds = YES;
    self.circleRatio = 0.9;
    self.dotRatio = 1.0 / 9.0;
    self.axSquare = [UIView new];
    self.axSquare.hidden = YES;
    self.axSquare.layer.borderWidth = 2;
    self.axSquare.layer.cornerRadius = 2;
    [self addSubview:self.axSquare];
    self.axCircle = [UIView new];
    self.axCircle.hidden = YES;
    [self addSubview:self.axCircle];
    self.axDotsContainer = [UIView new];
    self.axDotsContainer.hidden = YES;
    self.axDots = [NSMutableArray array];
    [self addSubview:self.axDotsContainer];
    self.axLabel = [UILabel new];
    self.axLabel.textAlignment = NSTextAlignmentCenter;
    self.axLabel.font = [UIFont systemFontOfSize:[UIFont systemFontSize]];
    [self addSubview:self.axLabel];
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(axDidTouch)]];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
}
- (UIView *)squareView { return self.axSquare; }
- (UIView *)circleView { return self.axCircle; }
- (UILabel *)textLabel { return self.axLabel; }
- (void)axDidTouch { [self.owner didTouchDayView:self]; }
- (void)reload {
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"dd";
    self.axLabel.text = [formatter stringFromDate:self.date];
    self.accessibilityLabel = [NSDateFormatter localizedStringFromDate:self.date dateStyle:NSDateFormatterFullStyle timeStyle:NSDateFormatterNoStyle];
    [self.owner prepareDayView:self];
}
- (void)setDotViewColors:(NSArray<UIColor *> *)colors {
    for (UIView *dot in self.axDots) { [dot removeFromSuperview]; }
    [self.axDots removeAllObjects];
    for (UIColor *color in [colors subarrayWithRange:NSMakeRange(0, MIN(colors.count, 4))]) {
        UIView *dot = [UIView new];
        dot.backgroundColor = color;
        [self.axDotsContainer addSubview:dot];
        [self.axDots addObject:dot];
    }
    self.axDotsContainer.hidden = self.axDots.count == 0;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat size = MIN(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds));
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds) - 5);
    CGFloat square = MAX(0, round(size * 0.9) - 10);
    self.axSquare.frame = CGRectMake(0, 0, square, square);
    self.axSquare.center = center;
    CGFloat circle = MAX(0, round(size * self.circleRatio - 1));
    self.axCircle.frame = CGRectMake(0, 0, circle, circle);
    self.axCircle.center = center;
    self.axCircle.layer.cornerRadius = circle / 2;
    self.axLabel.frame = self.bounds;
    self.axLabel.center = center;
    CGFloat dotSize = MAX(0, round(size * self.dotRatio));
    CGFloat spacing = dotSize * 1.3;
    self.axDotsContainer.frame = CGRectMake(center.x - self.axDots.count * spacing / 2, center.y + size * 0.27, self.axDots.count * spacing, dotSize);
    for (NSUInteger i = 0; i < self.axDots.count; i++) {
        UIView *dot = self.axDots[i];
        dot.frame = CGRectMake(i * spacing, 0, dotSize, dotSize);
        dot.layer.cornerRadius = dotSize / 2;
    }
}
@end

@interface AXCalendarGridView : UIView
@property (nonatomic, strong) NSCalendar *calendar;
@property (nonatomic, weak) AXOverviewViewController *owner;
@property (nonatomic) BOOL weekModeEnabled;
@property (nonatomic, strong) NSDate *date;
@property (nonatomic, strong) NSDate *visibleDate;
@property (nonatomic, strong) AXCalendarWeekdayHeader *weekdayHeader;
@property (nonatomic, strong) NSMutableArray<AXCalendarDayCell *> *dayCells;
@end

@implementation AXCalendarGridView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) { [self commonInit]; }
    return self;
}
- (void)commonInit {
    self.clipsToBounds = YES;
    self.weekdayHeader = [AXCalendarWeekdayHeader new];
    [self addSubview:self.weekdayHeader];
    self.dayCells = [NSMutableArray arrayWithCapacity:42];
    UISwipeGestureRecognizer *next = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipePage:)];
    next.direction = UISwipeGestureRecognizerDirectionLeft;
    [self addGestureRecognizer:next];
    UISwipeGestureRecognizer *previous = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipePage:)];
    previous.direction = UISwipeGestureRecognizerDirectionRight;
    [self addGestureRecognizer:previous];
}
- (NSDate *)date { return self.visibleDate; }
- (void)setDate:(NSDate *)date {
    if (!date || !self.calendar) { self.visibleDate = date; return; }
    self.visibleDate = date;
    NSCalendar *calendar = self.calendar;
    self.weekdayHeader.calendar = calendar;
    [self.weekdayHeader reload];
    if (!self.dayCells.count) {
        for (NSInteger i = 0; i < 42; i++) {
            AXCalendarDayCell *cell = [AXCalendarDayCell new];
            cell.owner = self.owner;
            [self.dayCells addObject:cell];
            [self addSubview:cell];
        }
    }
    NSDate *first = date;
    if (!self.weekModeEnabled) {
        NSDateComponents *components = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:date];
        components.day = 1;
        first = [calendar dateFromComponents:components];
    }
    NSDate *weekStart = nil;
    [calendar rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&weekStart interval:NULL forDate:first];
    NSUInteger count = self.weekModeEnabled ? 7 : 42;
    for (NSUInteger i = 0; i < self.dayCells.count; i++) {
        AXCalendarDayCell *cell = self.dayCells[i];
        cell.hidden = i >= count;
        if (i < count) {
            cell.date = [calendar dateByAddingUnit:NSCalendarUnitDay value:i toDate:weekStart options:0];
        }
    }
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    CGFloat width = CGRectGetWidth(self.bounds) / 7.0;
    NSUInteger rows = self.weekModeEnabled ? 1 : 6;
    CGFloat height = CGRectGetHeight(self.bounds) / (rows + 1);
    self.weekdayHeader.frame = CGRectMake(0, 0, CGRectGetWidth(self.bounds), height);
    for (NSUInteger i = 0; i < self.dayCells.count; i++) {
        self.dayCells[i].frame = CGRectMake((i % 7) * width, (1 + i / 7) * height, width, height);
    }
}
- (void)loadPreviousPage { [self movePage:-1]; }
- (void)loadNextPage { [self movePage:1]; }
- (void)loadPreviousPageWithInAnimation { [self loadPreviousPage]; }
- (void)loadNextPageWithInAnimation { [self loadNextPage]; }
- (void)movePage:(NSInteger)direction {
    NSCalendarUnit unit = self.weekModeEnabled ? NSCalendarUnitWeekOfYear : NSCalendarUnitMonth;
    NSDate *date = [self.calendar dateByAddingUnit:unit value:direction toDate:self.date options:0];
    if (date) { self.date = date; }
}
- (void)swipePage:(UISwipeGestureRecognizer *)gesture {
    BOOL next = gesture.direction == UISwipeGestureRecognizerDirectionLeft;
    [self movePage:next ? 1 : -1];
    [self.owner calendarDidSwipeToDate:self.date];
}
@end

@interface AXOverviewViewController ()
@property (strong, nonatomic) UILabel *calendarMenuView;
@property (strong, nonatomic) AXCalendarGridView *calendarContentView;
@property (strong, nonatomic) NSCalendar *displayCalendar;
@property (strong, nonatomic) NSLayoutConstraint *calendarContentViewHeightConstraint;

@property (strong, nonatomic) UIView *containerView;
@property (strong, nonatomic) UIViewController *activeContainerViewController;

@property (strong, nonatomic) NSFetchedResultsController *dayEntryFetchedResultsController;
@property (strong, nonatomic) NSFetchedResultsController *dayTypeFetchedResultsController;
@property (strong, nonatomic) NSFetchedResultsController *workingWeekSettingFetchedResultsController;

@property (strong, nonatomic) NSMutableDictionary *fetchedDayEntries;

@property (strong, nonatomic) NSMutableArray<NSString *> *dayEntrySectionNames;
@property (strong, nonatomic) NSMutableArray<NSString *> *dayTypeSectionNames;
@property (strong, nonatomic) NSMutableArray<NSString *> *workingWeekSettingSectionNames;

@property (strong, nonatomic) UIColor *colorNotWorkingCellColor;
@property (strong, nonatomic) UIColor *colorWorkingCellColor;

@property (nonatomic) BOOL loadingPage;

@property (strong, nonatomic) NSArray *fromUserSettingsWorkingWeekArray;

@property (strong, nonatomic) AXDayEntriesListViewController *aXDayEntriesListViewController;
@property (strong, nonatomic) AXTimeLineViewController *aXTimeLineViewController;

@property (strong, nonatomic) UIBarButtonItem *switchViewButton;
@property (strong, nonatomic) UIBarButtonItem *addButton;
@property (strong, nonatomic) UIImage *weekImage;
@property (strong, nonatomic) UIImage *monthImage;


@end

@implementation AXOverviewViewController
@synthesize dayEntryFetchedResultsController = __dayEntryFetchedResultsController;
@synthesize dayTypeFetchedResultsController = __dayTypeFetchedResultsController;
@synthesize workingWeekSettingFetchedResultsController = __workingWeekSettingFetchedResultsController;

#pragma mark - view lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = NSLS_TABDETAIL;
    self.view.backgroundColor = GLOBALBACKGROUNDCOLOR;
    
    self.aXDayEntriesListViewController = [AXDayEntriesListViewController new];
    self.aXTimeLineViewController = [AXTimeLineViewController new];

    self.loadingPage = NO;
    self.displayCalendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    self.displayCalendar.timeZone = [NSTimeZone localTimeZone];
    self.displayCalendar.locale = [NSLocale currentLocale];
    
    self.fromUserSettingsWorkingWeekArray = [[SettingsManager new] workingWeek];

    self.colorWorkingCellColor = GLOBALBACKGROUNDCOLOR;
    self.colorNotWorkingCellColor = NOTWORKINGCELLCOLOR;
    
    self.dayEntrySectionNames = [NSMutableArray new];
    self.dayTypeSectionNames = [NSMutableArray new];
    self.workingWeekSettingSectionNames = [NSMutableArray new];
    
    [self prepareDayEntryDataSource];
    [self prepareDayTypeDataSource];
    [self prepareWorkingWeekSettingDataSource];
    
    [self setupViewsAndConstraints];
    [self setupBarButtonItems];
    [self setupCalendManager];
    
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(contextDidSave:)
     name:NSManagedObjectContextDidSaveNotification
     object:[[AXDataStore sharedInstance] managedObjectContext]];
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(importDataFinished:)
     name:NOTIFICATION_IMPORTDATAFINISHED
     object:nil];
    [[NSUserDefaults standardUserDefaults]
     addObserver:self
     forKeyPath:@"settings_workingweek"
     options:NSKeyValueObservingOptionNew
     context:NULL];
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(jumpToDate:)
     name:NOTIFICATION_JUMP_TO_DATE
     object:nil];
    
    self.curDaySelectionArray = [[NSMutableArray alloc] init];

}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter]
     removeObserver:self
     name:NSManagedObjectContextDidSaveNotification
     object:[[AXDataStore sharedInstance] managedObjectContext]];
    [[NSNotificationCenter defaultCenter]
     removeObserver:self
     name:NOTIFICATION_IMPORTDATAFINISHED
     object:nil];
    [[NSUserDefaults standardUserDefaults]
     removeObserver:self
     forKeyPath:@"settings_workingweek"];
    [[NSNotificationCenter defaultCenter]
     removeObserver:self
     name:NOTIFICATION_JUMP_TO_DATE
     object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self selectDate:self.selectedDateViewModel.currentlySelectedDate];
}

#pragma mark - setup methods

- (void)setupViewsAndConstraints {
    self.calendarMenuView = [UILabel new];
    self.calendarMenuView.textAlignment = NSTextAlignmentCenter;
    self.calendarMenuView.userInteractionEnabled = YES;
    self.calendarContentView = [AXCalendarGridView new];
    self.calendarContentView.owner = self;
    self.calendarContentView.calendar = self.displayCalendar;
    for (NSNumber *direction in @[@(UISwipeGestureRecognizerDirectionLeft), @(UISwipeGestureRecognizerDirectionRight)]) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self.calendarContentView action:@selector(swipePage:)];
        swipe.direction = direction.unsignedIntegerValue;
        [self.calendarMenuView addGestureRecognizer:swipe];
    }
    self.containerView = [UIView new];
    
    [self.view addSubview:_calendarMenuView];
    [self.view addSubview:self.calendarContentView];
    [self.view addSubview:self.containerView];
    
    self.calendarMenuView.translatesAutoresizingMaskIntoConstraints = NO;
    self.calendarContentView.translatesAutoresizingMaskIntoConstraints = NO;
    self.containerView.translatesAutoresizingMaskIntoConstraints = NO;
    self.calendarContentViewHeightConstraint = [self.calendarContentView.heightAnchor constraintEqualToConstant:300];
    [NSLayoutConstraint activateConstraints:@[
        [self.calendarMenuView.topAnchor constraintEqualToAnchor:self.topLayoutGuide.bottomAnchor],
        [self.calendarMenuView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.calendarMenuView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.calendarMenuView.heightAnchor constraintEqualToConstant:50],
        [self.calendarContentView.topAnchor constraintEqualToAnchor:self.calendarMenuView.bottomAnchor],
        [self.calendarContentView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.calendarContentView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        self.calendarContentViewHeightConstraint,
        [self.containerView.topAnchor constraintEqualToAnchor:self.calendarContentView.bottomAnchor],
        [self.containerView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.containerView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.containerView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
}

- (void)setupCalendManager {
    [self selectDate:self.selectedDateViewModel.currentlySelectedDate];
}

- (void)setupBarButtonItems {
    self.weekImage = [UIImage imageNamed:@"week"];
    self.monthImage = [UIImage imageNamed:@"month"];
    UIBarButtonItem *sideMenuButton = [[UIBarButtonItem alloc] initWithImage:[UIImage imageNamed:@"filter"] style:UIBarButtonItemStylePlain target:self action:@selector(showSideMenu)];
    
    UIBarButtonItem *todayButton = [[UIBarButtonItem alloc] initWithTitle:NSLS_TODAY style:UIBarButtonItemStylePlain target:self action:@selector(today)];
    [todayButton setTitleTextAttributes:@{NSForegroundColorAttributeName: [UIColor blackColor]} forState:UIControlStateNormal];
    self.navigationItem.leftBarButtonItems = @[sideMenuButton, todayButton];
    
    self.switchViewButton = [[UIBarButtonItem alloc] initWithImage:self.weekImage style:UIBarButtonItemStylePlain target:self action:@selector(switchView)];
    self.switchViewButton.accessibilityLabel = NSLocalizedString(@"calendar_show_week", nil);
    self.addButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(insertNewObject)];
    self.navigationItem.rightBarButtonItems = @[self.addButton, self.switchViewButton];
}

#pragma mark - barbuttonitem methods

- (void)switchView {
    self.calendarContentView.weekModeEnabled = !self.calendarContentView.weekModeEnabled;

    [self selectDate:self.selectedDateViewModel.currentlySelectedDate];

    CGFloat newHeight = 300;
    if(self.calendarContentView.weekModeEnabled){
        newHeight = 86;
        [self.switchViewButton setImage:self.monthImage];
        self.switchViewButton.accessibilityLabel = NSLocalizedString(@"calendar_show_month", nil);
    } else {
        [self.switchViewButton setImage:self.weekImage];
        self.switchViewButton.accessibilityLabel = NSLocalizedString(@"calendar_show_week", nil);
    }
    self.calendarContentViewHeightConstraint.constant = newHeight;
    [self.view layoutIfNeeded];
}

- (void)insertNewObject {
    if (![self allowedToCreateEntry]) {
        return;
    }
    AXDayEntryEditViewController *aXDayEntryEditViewController = [AXDayEntryEditViewController new];
    aXDayEntryEditViewController.dayEntry = nil;
    aXDayEntryEditViewController.newDayEntry = YES;
    aXDayEntryEditViewController.date = self.selectedDateViewModel.currentlySelectedDate;
    
    UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:aXDayEntryEditViewController];
    navigationController.extendedLayoutIncludesOpaqueBars = YES;
    
    [self presentViewController:navigationController
                       animated:YES
                     completion:nil];
}

- (void)showSideMenu {
    [self.sideMenuViewController presentLeftMenuViewController];
}

- (void)today {
    [self selectDate:[NSDate date]];
}

#pragma mark - CalendarManager delegate

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    AXCalendarDayCell *dayView = (AXCalendarDayCell *)gesture.view;
    NSDate *pressedDate = dayView.date;

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"dd-MM-yyyy HH:mm"];
    NSString *dateString = [formatter stringFromDate: pressedDate];
    
    
    
    if(UIGestureRecognizerStateBegan == gesture.state) {
        

        // Called on start of gesture, do work here
        os_log(OS_LOG_DEFAULT, "LONG PRESSS UIGestureRecognizerStateBegan");
        
        // Prepare the generator when the gesture begins.
        
        UIImpactFeedbackGenerator *myGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:(UIImpactFeedbackStyleHeavy)];
        [myGen impactOccurred];
        myGen = NULL;
        
        // Do end work here when finger is lifted
        os_log(OS_LOG_DEFAULT, "LONG PRESSS UIGestureRecognizerStateEnded");
        os_log(OS_LOG_DEFAULT, " Date %@ long pressed", dateString);
        
        [self.curDaySelectionArray removeAllObjects];
        
        if(self.selectedDateViewModel.currentlySelectedDate){
            
            NSDate *selectedDate = self.selectedDateViewModel.currentlySelectedDate;
            
            os_log(OS_LOG_DEFAULT, " selected Date %@ ",[formatter stringFromDate: selectedDate]);
            [self.curDaySelectionArray addObjectsFromArray:[self datesFromDate:selectedDate throughDate:pressedDate]];
            [self showDayArrayTypeChooserAlert];
        }
    }
    
    if(UIGestureRecognizerStateChanged == gesture.state) {
        // Do repeated work here (repeats continuously) while finger is down
        os_log(OS_LOG_DEFAULT, "LONG PRESSS UIGestureRecognizerStateChanged");
        // Trigger selection feedback.
        
        // Keep the generator in a prepared state.

    }
    
    /*
     
     */
    
    if(UIGestureRecognizerStateEnded == gesture.state) {
        
    }
}


// Calendar arithmetic keeps ranges inclusive across month boundaries and clock changes.
- (NSArray<NSDate *> *)datesFromDate:(NSDate *)firstDate throughDate:(NSDate *)secondDate {
    NSDate *firstDay = [self.displayCalendar startOfDayForDate:firstDate];
    NSDate *secondDay = [self.displayCalendar startOfDayForDate:secondDate];
    NSDate *start = [firstDay compare:secondDay] == NSOrderedDescending ? secondDay : firstDay;
    NSDate *end = [firstDay compare:secondDay] == NSOrderedDescending ? firstDay : secondDay;
    NSMutableArray<NSDate *> *dates = [NSMutableArray array];
    for (NSDate *date = start; date && [self.displayCalendar compareDate:date toDate:end toUnitGranularity:NSCalendarUnitDay] != NSOrderedDescending;
         date = [self.displayCalendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:date options:0]) {
        [dates addObject:date];
    }
    return dates;
}

// Customize the appearance of dayView
- (void)prepareDayView:(AXCalendarDayCell *)dayView {
    // Day views are reused and prepared repeatedly when the calendar reloads.
    // Keep exactly one range-selection recognizer on each view.
    NSString *recognizerName = @"com.aximilate.axtimes.calendar.rangeSelection";
    BOOL hasRangeSelection = NO;
    for (UIGestureRecognizer *recognizer in dayView.gestureRecognizers) {
        if ([recognizer.name isEqualToString:recognizerName]) {
            hasRangeSelection = YES;
            break;
        }
    }
    if (!hasRangeSelection) {
        UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc]
                                                   initWithTarget:self
                                                   action:@selector(handleLongPress:)];
        longPress.name = recognizerName;
        longPress.minimumPressDuration = 0.45;
        [dayView addGestureRecognizer:longPress];
    }


    dayView.squareView.hidden = YES;
    dayView.squareView.backgroundColor = [UIColor clearColor];
    [dayView setDotViewColors:nil];
    dayView.squareView.layer.backgroundColor = [[UIColor clearColor] CGColor];
    dayView.squareView.layer.borderColor = [[UIColor clearColor] CGColor];
    dayView.circleView.hidden = YES;
    dayView.textLabel.textColor = [UIColor blackColor];

    // Today and in current month
    if ([self.displayCalendar isDate:[NSDate date] inSameDayAsDate:dayView.date] &&
        [self.displayCalendar isDate:self.calendarContentView.date equalToDate:dayView.date toUnitGranularity:NSCalendarUnitMonth]) {
        dayView.circleRatio = 0.55;
        dayView.circleView.hidden = NO;
        dayView.circleView.backgroundColor = C_TODAY;
        dayView.textLabel.textColor = [UIColor whiteColor];

        // special case if today is also selected
        if (self.selectedDateViewModel.currentlySelectedDate &&
            [self.displayCalendar isDate:self.selectedDateViewModel.currentlySelectedDate inSameDayAsDate:dayView.date]) {
            dayView.squareView.layer.borderColor = [C_SELECTEDDATE CGColor];
            dayView.squareView.layer.backgroundColor = [[UIColor clearColor] CGColor];
            dayView.squareView.hidden = NO;
        } else {
            dayView.squareView.hidden = YES;
        }
    }
    // Selected date
    else if (self.selectedDateViewModel.currentlySelectedDate &&
             [self.displayCalendar isDate:self.selectedDateViewModel.currentlySelectedDate inSameDayAsDate:dayView.date]) {
        dayView.squareView.layer.borderColor = [C_SELECTEDDATE CGColor];
        dayView.squareView.layer.backgroundColor = [[UIColor clearColor] CGColor];
        dayView.squareView.hidden = NO;
    }

    // Other month RETURN
    if (![self.displayCalendar isDate:self.calendarContentView.date equalToDate:dayView.date toUnitGranularity:NSCalendarUnitMonth]) {
        dayView.textLabel.textColor = C_NEXTMONTH;
        return;
    }
    
    NSArray<Project *> *projects = [DayEntry distinctParentProjectsForArray:[self dayEntriesForDate:dayView.date]];
    NSMutableArray<UIColor *> *colors = [NSMutableArray new];
    for (Project *project in projects) {
        if ([project color] != nil) {
            [colors addObject:[project color]];
        }
    }
    [dayView setDotViewColors:colors];

    if ([self haveDayTypeForDate:dayView.date]) {
        DayType *dayType = [self dayTypeForDate:dayView.date];
        if ([dayType isWork] &&
            ![dayType isVacation] &&
            ![dayType isSickness]) {
            dayView.textLabel.textColor = [UIColor blackColor];
        } else {
            dayView.squareView.backgroundColor = [dayType primaryColor];
            dayView.squareView.hidden = NO;
            dayView.textLabel.textColor = [UIColor whiteColor];
        }
        
        return; //DO NOT CHANGE the textlabel color LATER ON
    }
    
    // setNotWorkingColor
    if ([self isDateNotWorkingColor:dayView.date]) {
        dayView.textLabel.textColor = C_WEEKEND;
    }
}

- (void)didTouchDayView:(AXCalendarDayCell *)dayView {
    [self selectDate:dayView.date];
}

- (void)calendarDidSwipeToDate:(NSDate *)date {
    if (!self.calendarContentView.weekModeEnabled) {
        NSDateComponents *components = [self.displayCalendar components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:date];
        components.day = 1;
        date = [self.displayCalendar dateFromComponents:components];
    }
    [self selectDate:date];
}

#pragma mark - private methods

- (BOOL)isDateNotWorkingColor:(NSDate *)date {
    BOOL setNotWorkingColor = NO;
    NSArray<WorkingWeekSetting *> *workSettingsArray = [self.workingWeekSettingFetchedResultsController fetchedObjects];
    WorkingWeekSetting *workingWeekSetting = nil;
    
    if ([workSettingsArray count] != 0) {
        // TODO kann optimiert werden
        
        NSNumberFormatter *numberFormatter = [NSNumberFormatter new];
        [numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
        NSNumber *yearNumber = [numberFormatter numberFromString:[date formatAs_yyyy]];
        NSNumber *monthNumber = [numberFormatter numberFromString:[date formatAs_MM]];
        NSNumber *dayNumber = [numberFormatter numberFromString:[date formatAs_dd]];
        
        // TODO kann optimiert werden
        NSArray *tempDayTypesArray = [workSettingsArray filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"((year = %@) AND (month = %@) AND (day >= %@)) OR ((year = %@) AND (month > %@) AND (day >=%@))  OR ((year > %@) AND (month => %@) AND (day => %@))", yearNumber, monthNumber, dayNumber, yearNumber, monthNumber, [NSNumber numberWithInt:1], yearNumber, [NSNumber numberWithInt:1], [NSNumber numberWithInt:1]] ];
        
        if ([tempDayTypesArray count] != 0) {
            if ([tempDayTypesArray count] > 1) {
                NSSortDescriptor *sortDescriptor = [[NSSortDescriptor alloc] initWithKey:@"validUntil" ascending:YES];
                NSArray *sortDescriptors = [NSArray arrayWithObject:sortDescriptor];
                NSArray *sortedArray = [tempDayTypesArray sortedArrayUsingDescriptors:sortDescriptors];
                
                workingWeekSetting = sortedArray[0];
            } else {
                workingWeekSetting = tempDayTypesArray[0];
            }
        }
    }
    
    // TODO kann optimiert werden
    NSCalendar *calendar = [NSCalendar defaultCalendar_Static:YES];

    NSDateComponents *components = [calendar components:CALENDARUNITCOMPONENTS fromDate:date];
    
    NSDate *tempDate =  [calendar dateFromComponents:components];
    NSDateComponents *tempComponents = [calendar components:NSCalendarUnitWeekday fromDate:tempDate];
    NSUInteger weekday = [tempComponents weekday];
    NSInteger position = [AXUtility standardizeWeekDayFromDateComponents:weekday];
    NSArray *settingsWorkingweek = nil;
    
    if (workingWeekSetting == nil) {
        settingsWorkingweek = self.fromUserSettingsWorkingWeekArray;
    } else {
        settingsWorkingweek = [workingWeekSetting workingWeek];
    }
    
    if (![((NSNumber *)settingsWorkingweek[position]) boolValue]) {
        setNotWorkingColor = YES;
    }
    
    return setNotWorkingColor;
}

- (void)selectDate:(NSDate *)date {
    self.selectedDateViewModel.currentlySelectedDate = date;
    [self tryToEnableAddButton];
    self.calendarContentView.date = date;
    self.calendarMenuView.text = [[NSDateFormatter formatter_Month_Year_Static:YES] stringFromDate:date];
    [self displayDayEntriesListWithDate:date];
}

- (BOOL)haveDayEntryForDate:(NSDate *)date {
    if ([self.dayEntrySectionNames containsObject:[date dayKey]]) {
        return YES;
    }
    
    return NO;
}

- (BOOL)haveDayTypeForDate:(NSDate *)date {
    if ([self.dayTypeSectionNames containsObject:[date dayKey]]) {
        return YES;
    }
    
    return NO;
}

- (void)displayDayEntriesListWithDate:(NSDate *)date {
    if (!self.activeContainerViewController) {
        self.activeContainerViewController = self.aXDayEntriesListViewController;
    } else if (![self.activeContainerViewController isKindOfClass:[AXDayEntriesListViewController class]]){
        [self containerRemoveChildViewController:self.activeContainerViewController];
        self.activeContainerViewController = self.aXDayEntriesListViewController;
    }
    
    self.aXDayEntriesListViewController.date = date;

    if ([self haveDayEntryForDate:date]) {
        self.aXDayEntriesListViewController.entries = [NSMutableArray arrayWithArray:[self dayEntriesForDate:date]];
    } else {
        self.aXDayEntriesListViewController.entries = nil;
    }
    
    if ([self haveDayTypeForDate:date]) {
        DayType *dayType = [self dayTypeForDate:date];
        self.aXDayEntriesListViewController.dayType = dayType;
    } else {
        self.aXDayEntriesListViewController.working = ![self isDateNotWorkingColor:date];
        self.aXDayEntriesListViewController.dayType = nil;
    }
    
    [self.aXDayEntriesListViewController refresh];
    
    [self containerAddChildViewController:self.activeContainerViewController
                          toContainerView:self.containerView
                            useAutolayout:YES];
}

- (void)displayTimeLineViewController:(NSDate *)date {
    if (!self.activeContainerViewController) {
        self.activeContainerViewController = self.aXTimeLineViewController;
    } else if (![self.activeContainerViewController isKindOfClass:[AXTimeLineViewController class]]){
        [self containerRemoveChildViewController:self.activeContainerViewController];
        self.activeContainerViewController = self.aXTimeLineViewController;
    }
    
    self.aXTimeLineViewController.entries = [self dayEntriesForDate:date];
    self.aXTimeLineViewController.date = date;
    [self.aXTimeLineViewController refresh];
    
    [self containerAddChildViewController:self.activeContainerViewController
                          toContainerView:self.containerView
                            useAutolayout:YES];
}

- (void)getDayEntries {
    [self.fetchedDayEntries removeAllObjects];
    
    NSArray *results = [[AXDataStore sharedInstance] getListDayEntryForMonthInDetailView:self.selectedDateViewModel.currentlySelectedDate];
    if (results != nil && [results count] > 0) {
        for (DayEntry *dayEntry in results) {
            NSDateComponents *components = [[NSCalendar defaultCalendar_Static:YES]
                                            components:NSCalendarUnitDay
                                            fromDate:[dayEntry checkInTime]];
            NSMutableArray *array = [self.fetchedDayEntries objectForKey:[NSNumber numberWithInteger:[components day]]];
            if (array == nil) {
                NSMutableArray *newArray = [[NSMutableArray alloc] initWithArray:@[dayEntry]];
                [self.fetchedDayEntries setObject:newArray forKey:[NSNumber numberWithInteger:[components day]]];
            } else {
                [array addObject:dayEntry];
            }
        }
    }
}

- (NSArray<DayEntry *> *)dayEntriesForDate:(NSDate *)date {

    NSUInteger index = [self.dayEntrySectionNames indexOfObject:[date dayKey]];
    if (NSNotFound != index) {
        id<NSFetchedResultsSectionInfo> section = [self.dayEntryFetchedResultsController sections][index];
        
        return [section objects];
    }
    return nil;
}

- (DayType *)dayTypeForDate:(NSDate *)date {
    
    NSUInteger index = [self.dayTypeSectionNames indexOfObject:[date dayKey]];
    if (NSNotFound != index) {
        
        id<NSFetchedResultsSectionInfo> section = [self.dayTypeFetchedResultsController sections][index];
        
        return [section objects][0];
    }
    return nil;
}

- (void)tryToEnableAddButton {
    self.addButton.enabled = [self allowedToAdd];
}

- (BOOL)allowedToAdd {
    return [self allowedToCreateEntryFutureRule];
}

- (BOOL)allowedToCreateEntry {
    NSDate *currentDate = self.selectedDateViewModel.currentlySelectedDate;
    
    NSArray<DayEntry *> *entries = [self dayEntriesForDate:currentDate];
    DayEntry *lastEntry = entries[[entries count] - 1];
    
    if (lastEntry) {
        if (lastEntry.checkOutTime == nil ||
            ![lastEntry.checkOutTime isSameDay:currentDate
                      withReceiverTimeZoneName:lastEntry.checkInTimeZone
                          andInputTimeZoneName:[[NSTimeZone systemTimeZone] name]]) {
                UIAlertView *alert = [[UIAlertView alloc] initWithTitle:NSLS_WARNINGPOPUP
                                                                message:NSLS_CANTADD_INCOMPLETE
                                                               delegate:nil
                                                      cancelButtonTitle:nil
                                                      otherButtonTitles:NSLS_OKPOPUP, nil];
                [alert show];
                return NO;
            }
    }
    
    
    DayEntry *tempDayEntry = [[AXDataStore sharedInstance] previousDayEntryWithCheckinLesser:currentDate];
    
    // dayentry cuts over several days
    if (![tempDayEntry.checkInTime isSameDay:currentDate] && [tempDayEntry.checkInTime compare:currentDate] == NSOrderedAscending &&
        ![tempDayEntry.checkOutTime isSameDay:currentDate] && [tempDayEntry.checkOutTime compare:currentDate] == NSOrderedDescending) {
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:NSLS_WARNINGPOPUP
                                                        message:NSLS_CANTCREATEENTRY
                                                       delegate:nil
                                              cancelButtonTitle:nil
                                              otherButtonTitles:NSLS_OKPOPUP, nil];
        [alert show];
        return NO;
    }
    
    return YES;
}

- (BOOL)allowedToCreateEntryFutureRule {
    NSDate *currentDate = self.selectedDateViewModel.currentlySelectedDate;
    NSDate *nowDate = [NSDate date];
//    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:NSLS_WARNINGPOPUP message:NSLS_FUTURERULE delegate:nil cancelButtonTitle:nil otherButtonTitles:NSLS_OKPOPUP, nil];
//    [alert show];
    if ([currentDate compare:nowDate] == NSOrderedDescending) {
        return NO;
    }
    return YES;
}


#pragma mark - NSFetchedResultsController methods

- (NSFetchedResultsController *)dayEntryFetchedResultsController {
    if (__dayEntryFetchedResultsController != nil) {
        return __dayEntryFetchedResultsController;
    }
    
    self.dayEntryFetchedResultsController = [[AXDataStore sharedInstance] getAllDayEntryEntitiesHonouringFilter];
    self.dayEntryFetchedResultsController.delegate = self;
    
    return __dayEntryFetchedResultsController;
}

- (NSFetchedResultsController *)dayTypeFetchedResultsController {
    if (__dayTypeFetchedResultsController != nil) {
        return __dayTypeFetchedResultsController;
    }
    
    self.dayTypeFetchedResultsController = [[AXDataStore sharedInstance] getAllDayTypeEntities];
    self.dayTypeFetchedResultsController.delegate = self;
    
    return __dayTypeFetchedResultsController;
}

- (NSFetchedResultsController *)workingWeekSettingFetchedResultsController {
    if (__workingWeekSettingFetchedResultsController != nil) {
        return __workingWeekSettingFetchedResultsController;
    }
    
    self.workingWeekSettingFetchedResultsController = [[AXDataStore sharedInstance] getAllWorkingWeekSettingEntities];
    self.workingWeekSettingFetchedResultsController.delegate = self;
    
    return __workingWeekSettingFetchedResultsController;
}

//- (NSFetchedResultsController *)projectsFetchedResultsController {
//    if (__projectsFetchedResultsController != nil) {
//        return __projectsFetchedResultsController;
//    }
//    
//    self.projectsFetchedResultsController = [[AXDataStore sharedInstance] getAllProjects];
//    self.projectsFetchedResultsController.delegate = self;
//    
//    return __projectsFetchedResultsController;
//}


- (void)controllerWillChangeContent:(NSFetchedResultsController *)controller {
//    [self.tableView beginUpdates];
}

- (void)controller:(NSFetchedResultsController *)controller didChangeObject:(id)anObject
       atIndexPath:(NSIndexPath *)indexPath forChangeType:(NSFetchedResultsChangeType)type
      newIndexPath:(NSIndexPath *)newIndexPath {
//    UITableView *tableView = self.tableView;
//    
//    switch (type) {
//        case NSFetchedResultsChangeInsert :
//            [tableView insertRowsAtIndexPaths:[NSArray arrayWithObject:newIndexPath] withRowAnimation:UITableViewRowAnimationFade];
//            break;
//            
//        case NSFetchedResultsChangeDelete :
//            [tableView deleteRowsAtIndexPaths:[NSArray arrayWithObject:indexPath] withRowAnimation:UITableViewRowAnimationFade];
//            break;
//            
//        case NSFetchedResultsChangeUpdate :
//            //TODO
////            [self configureCell:[tableView cellForRowAtIndexPath:indexPath] atIndexPath:indexPath];
//            break;
//        case NSFetchedResultsChangeMove :
//            [tableView deleteRowsAtIndexPaths:[NSArray arrayWithObject:indexPath] withRowAnimation:UITableViewRowAnimationFade];
//            [tableView insertRowsAtIndexPaths:[NSArray arrayWithObject:newIndexPath] withRowAnimation:UITableViewRowAnimationFade];
//            break;
//    }
}

- (void)controllerDidChangeContent:(NSFetchedResultsController *)controller {
//    [self.tableView endUpdates];

    if ([controller isEqual:self.dayEntryFetchedResultsController]) {
        [self prepareDayEntryDataSource];
    } else if([controller isEqual:self.dayTypeFetchedResultsController]) {
        [self prepareDayTypeDataSource];
    } else if ([controller isEqual:self.workingWeekSettingFetchedResultsController]) {
        [self prepareWorkingWeekSettingDataSource];
    }
//    else if  ([controller isEqual:self.projectsFetchedResultsController]) {
//
//    }
    
    [self selectDate:self.selectedDateViewModel.currentlySelectedDate];
}

#pragma mark - notification methods

- (void)importDataFinished:(NSNotification *)notification {
    self.dayTypeFetchedResultsController = nil;
    self.workingWeekSettingFetchedResultsController = nil;
    self.dayEntryFetchedResultsController = nil;
//    self.projectsFetchedResultsController = nil;
    [self prepareDayEntryDataSource];
    [self prepareDayTypeDataSource];
    [self prepareWorkingWeekSettingDataSource];
    [self selectDate:self.selectedDateViewModel.currentlySelectedDate];
}

- (void)contextDidSave:(NSNotification *)notification {
    NSSet *deletedObjects = [[notification userInfo] objectForKey:NSDeletedObjectsKey];
    NSSet *updatedObjects = [[notification userInfo] objectForKey:NSUpdatedObjectsKey];
    NSSet *insertedObjects = [[notification userInfo] objectForKey:NSInsertedObjectsKey];
    
    //    NSLog(@"insertObjects: %@", [insertedObjects description]);
    //    NSLog(@"deletedObjects: %@", [deletedObjects description]);
    //    NSLog(@"updatedObjects: %@", [updatedObjects description]);
    
    BOOL projectsChanged = NO;
    for (NSManagedObject *object in deletedObjects) {
        if ([object isKindOfClass:[Project class]]) {
            projectsChanged = YES;
        }
    }
    
    for (NSManagedObject *object in insertedObjects) {
        if ([object isKindOfClass:[Project class]]) {
            projectsChanged = YES;
        }
    }
    
    for (NSManagedObject *object in updatedObjects) {
        if ([object isKindOfClass:[Project class]]) {
            projectsChanged = YES;
        }
    }
    
    if (projectsChanged) {
        self.dayEntryFetchedResultsController = nil;
        [self prepareDayEntryDataSource];
        [self selectDate:self.selectedDateViewModel.currentlySelectedDate];
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary<NSKeyValueChangeKey,id> *)change context:(void *)context {
    if ([keyPath isEqual:@"settings_workingweek"]) {
        self.fromUserSettingsWorkingWeekArray = [[SettingsManager new] workingWeek];
        [self prepareWorkingWeekSettingDataSource];
        [self selectDate:self.selectedDateViewModel.currentlySelectedDate];
    }
}

- (void)jumpToDate:(NSNotification *)notification {
    NSDate *date;
    
    if ([notification.object isKindOfClass:[NSDate class]]) {
        date = (NSDate *)notification.object;
    }
    
    if (date) {
        [self selectDate:date];
    }
}

#pragma mark - data source

- (void)prepareDayEntryDataSource {
    [self.dayEntrySectionNames removeAllObjects];
    if ([[self.dayEntryFetchedResultsController sections] count] > 0) {
        for (id<NSFetchedResultsSectionInfo> object in [self.dayEntryFetchedResultsController sections]) {
            [self.dayEntrySectionNames addObject:[object name]];
        }
    }
}

- (void)prepareDayTypeDataSource {
    [self.dayTypeSectionNames removeAllObjects];
    if ([[self.dayTypeFetchedResultsController sections] count] > 0) {
        for (id<NSFetchedResultsSectionInfo> object in [self.dayTypeFetchedResultsController sections]) {
            [self.dayTypeSectionNames addObject:[object name]];
        }
    }
}

- (void)prepareWorkingWeekSettingDataSource {
    [self.workingWeekSettingSectionNames removeAllObjects];
    if ([[self.workingWeekSettingFetchedResultsController sections] count] > 0) {
        for (id<NSFetchedResultsSectionInfo> object in [self.workingWeekSettingFetchedResultsController sections]) {
            [self.workingWeekSettingSectionNames addObject:[object name]];
        }
    }
}

@end
