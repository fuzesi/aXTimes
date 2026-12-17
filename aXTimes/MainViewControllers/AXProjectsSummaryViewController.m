//
//  AXProjectsSummaryTableViewController.m
//  aXTimes
//
//  Created by Christopher Füseschi on 31/10/2016.
//  Copyright © 2016 aXimilate. All rights reserved.
//

#import "AXProjectsSummaryViewController.h"
#import "NSNumber+AXNSNumberCategory.h"
#import "NSString+AXNSStringCategory.h"

static NSString *projectSummaryCellString = @"ProjectSummaryTableViewCell";
static NSString *projectSummarySubCellString = @"ProjectSummarySubTableViewCell";

@interface AXProjectsSummaryViewController ()

@property (strong, readwrite, nonatomic) UITableView *tableView;
@property (strong, nonatomic) NSMutableSet<Project *> *expandedProjects;
@property (strong, nonatomic) NSArray<NSDictionary *> *visibleProjectRows;

@end

@implementation AXProjectsSummaryViewController

- (void)setFetchedResultsController:(NSFetchedResultsController *)fetchedResultsController {
    if (_fetchedResultsController == fetchedResultsController) return;
    _fetchedResultsController = fetchedResultsController;
    if (self.isViewLoaded) [self reload];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.expandedProjects = [NSMutableSet set];
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;

    [self.view addSubview:self.tableView];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44.0;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;

    // fix for empty space at the top
    self.tableView.tableHeaderView = [[UIView alloc] initWithFrame:CGRectMake(0.0f, 0.0f, self.tableView.bounds.size.width, CGFLOAT_MIN)];
    UINib *projectSummaryCellNib = [UINib nibWithNibName:projectSummaryCellString bundle:nil];
    [self.tableView registerNib:projectSummaryCellNib
         forCellReuseIdentifier:projectSummaryCellString];
    UINib *projectSummarySubCellNib = [UINib nibWithNibName:projectSummarySubCellString bundle:nil];
    [self.tableView registerNib:projectSummarySubCellNib
         forCellReuseIdentifier:projectSummarySubCellString];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self rebuildVisibleProjectRows];
    [self.tableView reloadData];
}

#pragma mark - Table view datasource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (void)rebuildVisibleProjectRows {
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects ?: @[];
    [self.expandedProjects intersectSet:[NSSet setWithArray:projects]];
    NSMutableArray *rows = [NSMutableArray array];
    for (Project *project in projects) {
        [rows addObject:@{ @"project": project }];
        if ([self.expandedProjects containsObject:project]) {
            for (Project *child in project.sortedSubProjectsWithFilterActivated) {
                [rows addObject:@{ @"project": child, @"parent": project }];
            }
        }
    }
    self.visibleProjectRows = rows;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (!self.visibleProjectRows) [self rebuildVisibleProjectRows];
    return self.visibleProjectRows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSDictionary *row = self.visibleProjectRows[indexPath.row];
    Project *project = row[@"project"];
    if (row[@"parent"]) {
        ProjectSummarySubTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:projectSummarySubCellString forIndexPath:indexPath];
        cell.backgroundColor = GLOBALBACKGROUNDCOLOR2;
        [cell setExpandable:NO];
        [cell setProject:project];
        return cell;
    }
    ProjectSummaryTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:projectSummaryCellString forIndexPath:indexPath];
    [cell setSecondaryColor:GLOBALBACKGROUNDCOLOR2];
    cell.backgroundColor = GLOBALBACKGROUNDCOLOR;
    BOOL expandable = project.sortedSubProjectsWithFilterActivated.count > 0;
    [cell setExpandable:expandable];
    [cell setExpanded:expandable && [self.expandedProjects containsObject:project]];
    [cell removeIndicatorView];
    if (expandable) {
        UIButton *button = [cell getExpandButton];
        button.transform = [cell isExpanded] ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
        [button addTarget:self action:@selector(toggleExpandedProject:) forControlEvents:UIControlEventTouchUpInside];
        if ([cell isExpanded]) [cell addIndicatorView];
    }
    [cell setProject:project isProjectSubproject:NO];
    return cell;
}

- (void)toggleProjectAtIndexPath:(NSIndexPath *)indexPath {
    if (!indexPath || indexPath.section != 0 || indexPath.row >= self.visibleProjectRows.count) return;
    NSDictionary *row = self.visibleProjectRows[indexPath.row];
    Project *project = row[@"project"];
    if (row[@"parent"] || project.sortedSubProjectsWithFilterActivated.count == 0) return;
    if ([self.expandedProjects containsObject:project]) [self.expandedProjects removeObject:project];
    else [self.expandedProjects addObject:project];
    [self rebuildVisibleProjectRows];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)toggleExpandedProject:(UIButton *)button {
    CGPoint position = [button convertPoint:CGPointZero toView:self.tableView];
    [self toggleProjectAtIndexPath:[self.tableView indexPathForRowAtPoint:position]];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self toggleProjectAtIndexPath:indexPath];
}

#pragma mark - public methods

- (void)reload {
    [self.expandedProjects removeAllObjects];
    [self rebuildVisibleProjectRows];
    [self.tableView reloadData];
}


@end
