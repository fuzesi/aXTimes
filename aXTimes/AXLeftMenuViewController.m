//
//  AXLeftMenuViewController.m
//  RESideMenuStoryboards
//
//  Created by fuesec on 5/8/13.
//  Copyright (c) 2013 aXimilate. All rights reserved.
//

#import "AXLeftMenuViewController.h"
#import "UIViewController+RESideMenu.h"
#import "UITableView+Helper.h"

#import "SKSTableViewCellMulti.h"

@interface AXLeftMenuViewController ()

@property (strong, readwrite, nonatomic) UITableView *tableView;
@property (strong, nonatomic) NSMutableSet<Project *> *expandedProjects;
@property (strong, nonatomic) NSArray<NSDictionary *> *visibleProjectRows;
@property (strong, nonatomic) NSFetchedResultsController *fetchedResultsController;

@end

@implementation AXLeftMenuViewController
@synthesize fetchedResultsController = __fetchedResultsController;

#pragma mark - view lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = NSLS_FILTER;
    
    self.expandedProjects = [NSMutableSet set];
    self.tableView = ({
        UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        tableView.dataSource = self;
        tableView.delegate = self;
        tableView.opaque = NO;
        tableView.backgroundColor = [UIColor clearColor];
        tableView.backgroundView = nil;
        tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        tableView;
    });
    [self.view addSubview:self.tableView];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];
    
    UINib *cellNib = [UINib nibWithNibName:NSStringFromClass([SKSTableViewCellMulti class])
                                    bundle:nil];
    [self.tableView registerNib:cellNib
         forCellReuseIdentifier:NSStringFromClass([SKSTableViewCellMulti class])];
    
    [[NSNotificationCenter defaultCenter]
     addObserver:self
     selector:@selector(contextDidSave:)
     name:NSManagedObjectContextDidSaveNotification
     object:[[AXDataStore sharedInstance] managedObjectContext]];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44.0;
}

#pragma mark - UITableView Datasource

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewAutomaticDimension;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (void)rebuildVisibleProjectRows {
    NSMutableArray *rows = [NSMutableArray array];
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects ?: @[];
    [self.expandedProjects intersectSet:[NSSet setWithArray:projects]];
    for (Project *project in projects) {
        [rows addObject:@{ @"project": project }];
        if ([self.expandedProjects containsObject:project]) {
            for (Project *child in project.sortedSubProjects) {
                [rows addObject:@{ @"project": child, @"parent": project }];
            }
        }
    }
    self.visibleProjectRows = rows;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 4;
    if (!self.visibleProjectRows) [self rebuildVisibleProjectRows];
    return self.visibleProjectRows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        static NSString *identifier = @"FilterOption";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.textLabel.text = @[NSLS_ALL_Projects, NSLS_ACTIVE, NSLS_INACTIVE, NSLS_FILTER_NONE][indexPath.row];
        return cell;
    }

    NSDictionary *row = self.visibleProjectRows[indexPath.row];
    Project *project = row[@"project"];
    if (row[@"parent"]) {
        static NSString *identifier = @"FilterSubproject";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.backgroundColor = GLOBALBACKGROUNDCOLOR2;
        cell.textLabel.text = project.name;
        cell.accessoryType = project.isFilterActive ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }

    SKSTableViewCellMulti *cell = [tableView dequeueReusableCellWithIdentifier:NSStringFromClass([SKSTableViewCellMulti class]) forIndexPath:indexPath];
    [self configureParentCell:cell project:project];
    cell.expanded = [self.expandedProjects containsObject:project];
    [cell removeIndicatorView];
    cell.expandButton.imageView.transform = cell.expanded ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
    if (cell.expanded) [cell addIndicatorView];
    [cell.expandButton removeTarget:self action:@selector(toggleExpandedProject:) forControlEvents:UIControlEventTouchUpInside];
    [cell.expandButton addTarget:self action:@selector(toggleExpandedProject:) forControlEvents:UIControlEventTouchUpInside];
    cell.expandButton.enabled = cell.isExpandable;
    return cell;
}

- (void)toggleExpandedProject:(UIButton *)button {
    CGPoint position = [button convertPoint:CGPointZero toView:self.tableView];
    NSIndexPath *indexPath = [self.tableView indexPathForRowAtPoint:position];
    if (!indexPath || indexPath.section != 1) return;
    NSDictionary *row = self.visibleProjectRows[indexPath.row];
    if (row[@"parent"]) return;
    Project *project = row[@"project"];
    if ([self.expandedProjects containsObject:project]) [self.expandedProjects removeObject:project];
    else [self.expandedProjects addObject:project];
    [self rebuildVisibleProjectRows];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        switch (indexPath.row) {
            case 0: [self selectAll]; break;
            case 1: [self selectActive]; break;
            case 2: [self selectInactive]; break;
            case 3: [self selectNone]; break;
        }
    } else {
        NSDictionary *row = self.visibleProjectRows[indexPath.row];
        Project *project = row[@"project"];
        if (row[@"parent"]) {
            [project configureFilter:!project.isFilterActive];
        } else {
            BOOL selected = project.isFilterActive || project.isFilterActiveForAtLeastOneSubProject;
            [project configureFilter:!selected];
        }
    }
    [self.tableView reloadData];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) {
        return NSLS_OPTIONS;
    } else {
        return NSLS_PROJECTS;
    }
}

#pragma mark - private methods

- (void)configureParentCell:(SKSTableViewCellMulti *)cell project:(Project *)tempProject {
    
    [cell setSecondaryColor:GLOBALBACKGROUNDCOLOR2];
    
    if (tempProject.isFilterActive) {
        [cell setTintColor:SELECTIONCOLOR];
    } else {
        [cell setTintColor:[UIColor lightGrayColor]];
    }
    cell.customTextLabel.text = [tempProject displayName];
    cell.colorView.backgroundColor = [tempProject color];
    if ([tempProject.subProjects count] > 0) {
        cell.expandable = YES;
    } else {
        cell.expandable = NO;
    }
    
    if ([tempProject.filterActive boolValue] ||
        [tempProject isFilterActiveForAtLeastOneSubProject]) {
        cell.accessoryType = UITableViewCellAccessoryCheckmark;
    } else {
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
}

- (void)selectAll {
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects;
    for (Project *project in projects) {
        [project configureFilter:YES];
    }
}

- (void)selectActive {
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects;
    for (Project *project in projects) {
        if (project.isRunning) {
            [project configureFilter:YES];
        } else {
            [project configureFilter:NO];
        }
    }
}

- (void)selectInactive {
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects;
    for (Project *project in projects) {
        if (project.isRunning) {
            [project configureFilter:NO];
        } else {
            [project configureFilter:YES];
        }
    }
}

- (void)selectNone {
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects;
    for (Project *project in projects) {
        [project configureFilter:NO];
    }
}


#pragma mark - Fetched results controller

- (NSFetchedResultsController *)fetchedResultsController {
    if (__fetchedResultsController != nil) {
        return __fetchedResultsController;
    }
    
    self.fetchedResultsController = [[AXDataStore sharedInstance] getAllProjects];
    self.fetchedResultsController.delegate = self;
    
    return __fetchedResultsController;
}

#pragma mark - notification methods

- (void)contextDidSave:(NSNotification *)notification {
    NSSet *deletedObjects = [[notification userInfo] objectForKey:NSDeletedObjectsKey];
    NSSet *updatedObjects = [[notification userInfo] objectForKey:NSUpdatedObjectsKey];
    NSSet *insertedObjects = [[notification userInfo] objectForKey:NSInsertedObjectsKey];
    
    DebugLog(@"insertObjects: %@", [insertedObjects description]);
    DebugLog(@"deletedObjects: %@", [deletedObjects description]);
    DebugLog(@"updatedObjects: %@", [updatedObjects description]);
    
    BOOL refresh = NO;
    BOOL fullRefreshRequired = NO;
    
    for (NSManagedObject *object in insertedObjects) {
        if ([object isKindOfClass:[Project class]]) {
            refresh = YES;
            fullRefreshRequired = YES;
        }
    }
    
    if (!refresh) {
        for (NSManagedObject *object in deletedObjects) {
            if ([object isKindOfClass:[Project class]]) {
                refresh = YES;
                fullRefreshRequired = YES;
            }
        }
    }
    
    if (!refresh) {
        for (NSManagedObject *object in updatedObjects) {
            if ([object isKindOfClass:[Project class]]) {
                refresh = YES;
            }
        }
    }
    
    if (refresh) {
        if (fullRefreshRequired) {
            self.fetchedResultsController = nil;
        }
        [self rebuildVisibleProjectRows];
        [self.tableView reloadData];
    }
}

@end
