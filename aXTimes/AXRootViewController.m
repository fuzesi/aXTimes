//
//  DEMOViewController.m
//  RESideMenuStoryboards
//
//  Created by Roman Efimov on 10/9/13.
//  Copyright (c) 2013 Roman Efimov. All rights reserved.
//

#import "AXRootViewController.h"
#import "AXLeftMenuViewController.h"

#import "AXMainViewController.h"
#import "AXOverviewViewController.h"
#import "AXSummaryCalendarViewController.h"
#import "AXOverviewSettingsTableViewController.h"

typedef NS_ENUM (NSUInteger, TabIndex) {
    TabIndexLive = 0,
    TabIndexDetail,
    TabIndexReport,
    TabIndexSettings
};

@interface AXRootViewController ()
@property (strong, nonatomic) UIView *menuViewContainer;
@property (strong, nonatomic) UIView *contentViewContainer;
@property (strong, nonatomic) UIButton *contentButton;
@property (nonatomic) BOOL menuVisible;
@property (nonatomic) BOOL menuAnimating;
@property (nonatomic) BOOL menuPanning;
@property (nonatomic) CGFloat panStartOffset;
@end

@implementation AXRootViewController

- (void)awakeFromNib {
    [super awakeFromNib];
    self.contentViewController = [self.storyboard instantiateViewControllerWithIdentifier:@"contentViewController"];
    
    UITabBarController *tabBarController = (UITabBarController *)self.contentViewController;
    
    NSArray<UIViewController *> *viewControllers;
    
    AXMainViewController *aXMainViewController = [self.storyboard instantiateViewControllerWithIdentifier:NSStringFromClass([AXMainViewController class])];
    UINavigationController *liveNavigationController = [[UINavigationController alloc] initWithRootViewController:aXMainViewController];
    liveNavigationController.title = NSLS_TABMAIN;
    liveNavigationController.tabBarItem.image = [UIImage imageNamed:@"clock_fine"];
    liveNavigationController.tabBarItem.selectedImage = [UIImage imageNamed:@"clock_fine_selected"];

    SelectedDateViewModel *selectedDateViewModel = [[SelectedDateViewModel alloc] initWithDate:[NSDate date]];

    AXOverviewViewController *aXOverviewViewController = [AXOverviewViewController new];
    aXOverviewViewController.selectedDateViewModel = selectedDateViewModel;
    UINavigationController *detailNavigationController = [[UINavigationController alloc] initWithRootViewController:aXOverviewViewController];
    detailNavigationController.title = NSLS_TABDETAIL;
    detailNavigationController.tabBarItem.image = [UIImage imageNamed:@"detail_fine"];
    detailNavigationController.tabBarItem.selectedImage = [UIImage imageNamed:@"detail_fine_selected"];
    
    AXSummaryCalendarViewController *aXSummaryCalendarViewController = [self.storyboard instantiateViewControllerWithIdentifier:NSStringFromClass([AXSummaryCalendarViewController class])];
    aXSummaryCalendarViewController.selectedDateViewModel = selectedDateViewModel;
    aXSummaryCalendarViewController.title = NSLS_TABSUMMARY;
    UINavigationController *reportNavigationController = [[UINavigationController alloc] initWithRootViewController:aXSummaryCalendarViewController];
    reportNavigationController.title = NSLS_TABSUMMARY;
    reportNavigationController.tabBarItem.image = [UIImage imageNamed:@"overview_fine"];
    reportNavigationController.tabBarItem.selectedImage = [UIImage imageNamed:@"overview_fine_selected"];
    
    AXOverviewSettingsTableViewController *aXOverviewSettingsTableViewController = [AXOverviewSettingsTableViewController new];
    UINavigationController *settingsNavigationController = [[UINavigationController alloc] initWithRootViewController:aXOverviewSettingsTableViewController];
    settingsNavigationController.title = NSLS_TABSETTINGS;
    settingsNavigationController.tabBarItem.image = [UIImage imageNamed:@"settings_fine"];
    settingsNavigationController.tabBarItem.selectedImage = [UIImage imageNamed:@"settings_fine_selected"];
    
    viewControllers = @[liveNavigationController,
                        detailNavigationController,
                        reportNavigationController,
                        settingsNavigationController];
    
    [tabBarController setViewControllers:viewControllers];
    
    if (![[NSUserDefaults standardUserDefaults] boolForKey:TABBAR_FIRST_START]) {
        tabBarController.selectedIndex = TabIndexSettings;
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:TABBAR_FIRST_START];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
    
    AXLeftMenuViewController *leftMenuViewController = [AXLeftMenuViewController new];
    UINavigationController *navigationController = [[UINavigationController alloc]
                                                    initWithRootViewController:leftMenuViewController];
    
    self.leftMenuViewController = navigationController;
}

- (CGFloat)menuWidthForSize:(CGSize)size {
    return size.width / 2.0 + 115.0;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.menuViewContainer = [[UIView alloc] initWithFrame:self.view.bounds];
    self.menuViewContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.menuViewContainer];
    [self addChildViewController:self.leftMenuViewController];
    [self.menuViewContainer addSubview:self.leftMenuViewController.view];
    [self.leftMenuViewController didMoveToParentViewController:self];

    self.contentViewContainer = [[UIView alloc] initWithFrame:self.view.bounds];
    self.contentViewContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.contentViewContainer.layer.shadowColor = [UIColor blackColor].CGColor;
    self.contentViewContainer.layer.shadowOffset = CGSizeZero;
    self.contentViewContainer.layer.shadowOpacity = 0.6;
    self.contentViewContainer.layer.shadowRadius = 12;
    [self.view addSubview:self.contentViewContainer];
    [self addChildViewController:self.contentViewController];
    self.contentViewController.view.frame = self.contentViewContainer.bounds;
    self.contentViewController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.contentViewContainer addSubview:self.contentViewController.view];
    [self.contentViewController didMoveToParentViewController:self];

    self.contentButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.contentButton.frame = self.contentViewContainer.bounds;
    self.contentButton.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.contentButton addTarget:self action:@selector(hideMenuViewController) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleMenuPan:)];
    pan.delegate = self;
    [self.view addGestureRecognizer:pan];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    self.leftMenuViewController.view.frame = CGRectMake(0, 0, [self menuWidthForSize:size], size.height);
    if (!self.menuAnimating && !self.menuPanning) {
        self.contentViewContainer.frame = CGRectMake(self.menuVisible ? [self menuWidthForSize:size] : 0, 0, size.width, size.height);
    }
    self.contentViewContainer.layer.shadowPath = [UIBezierPath bezierPathWithRect:self.contentViewContainer.bounds].CGPath;
}

- (BOOL)canUseMenuGesture {
    if (![self.contentViewController isKindOfClass:[UITabBarController class]]) return NO;
    NSUInteger selected = ((UITabBarController *)self.contentViewController).selectedIndex;
    return selected == TabIndexDetail || selected == TabIndexReport;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (![self canUseMenuGesture]) return NO;
    if (!self.menuVisible && [gestureRecognizer isKindOfClass:[UIPanGestureRecognizer class]]) {
        CGPoint point = [touch locationInView:self.view];
        return point.x < 20.0 || point.x > self.view.bounds.size.width - 20.0;
    }
    return YES;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (![gestureRecognizer isKindOfClass:[UIPanGestureRecognizer class]]) return YES;
    CGPoint velocity = [(UIPanGestureRecognizer *)gestureRecognizer velocityInView:self.view];
    return [self canUseMenuGesture] && fabs(velocity.x) > fabs(velocity.y);
}

- (void)setMenuOpen:(BOOL)open animated:(BOOL)animated {
    if (open && !self.leftMenuViewController) return;
    [self.view.window endEditing:YES];
    if (open && !self.contentButton.superview) [self.contentViewContainer addSubview:self.contentButton];
    self.menuVisible = open;
    self.menuPanning = NO;
    self.menuAnimating = animated;
    CGFloat offset = open ? [self menuWidthForSize:self.view.bounds.size] : 0;
    [UIView animateWithDuration:animated ? 0.35 : 0 animations:^{
        CGRect frame = self.contentViewContainer.frame;
        frame.origin.x = offset;
        self.contentViewContainer.frame = frame;
    } completion:^(BOOL finished) {
        self.menuAnimating = NO;
        if (!self.menuVisible) [self.contentButton removeFromSuperview];
        [self.view setNeedsLayout];
    }];
}

- (void)presentLeftMenuViewController { [self setMenuOpen:YES animated:YES]; }
- (void)presentRightMenuViewController { }
- (void)hideMenuViewController { [self setMenuOpen:NO animated:YES]; }

- (void)handleMenuPan:(UIPanGestureRecognizer *)pan {
    CGFloat width = [self menuWidthForSize:self.view.bounds.size];
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.menuPanning = YES;
        self.panStartOffset = self.contentViewContainer.frame.origin.x;
        if (!self.contentButton.superview) [self.contentViewContainer addSubview:self.contentButton];
        [self.view.window endEditing:YES];
    } else if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat x = self.panStartOffset + [pan translationInView:self.view].x;
        CGRect frame = self.contentViewContainer.frame;
        frame.origin.x = MIN(width, MAX(0, x));
        self.contentViewContainer.frame = frame;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        CGFloat velocity = [pan velocityInView:self.view].x;
        CGFloat offset = self.contentViewContainer.frame.origin.x;
        BOOL open = pan.state == UIGestureRecognizerStateEnded && (velocity > 0 ? offset >= 60 : (velocity < 0 ? NO : offset >= width / 2));
        [self setMenuOpen:open animated:YES];
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle { return self.contentViewController.preferredStatusBarStyle; }
- (BOOL)prefersStatusBarHidden { return self.contentViewController.prefersStatusBarHidden; }
- (UIStatusBarAnimation)preferredStatusBarUpdateAnimation { return self.contentViewController.preferredStatusBarUpdateAnimation; }
- (BOOL)shouldAutorotate { return self.contentViewController.shouldAutorotate; }

@end
