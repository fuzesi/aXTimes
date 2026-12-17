//
//  AXProjectCheckinSettingsViewController.m
//  aXTimes
//
//  Created by Christopher Füseschi on 30/05/16.
//  Copyright © 2016 aXimilate. All rights reserved.
//

#import "AXProjectCheckinSettingsViewController.h"



typedef NS_ENUM(NSInteger, AXProjectSelectionKind) {
    AXProjectSelectionUnset, AXProjectSelectionNoProject, AXProjectSelectionLastProject, AXProjectSelectionProject
};

static NSString *ColorCellString = @"ColorSimpleProjectListTableViewCell";

@interface AXProjectCheckinSettingsViewController ()
@property (strong, readwrite, nonatomic) UITableView *tableView;
@property (strong, nonatomic) NSMutableSet<Project *> *expandedProjects;
@property (strong, nonatomic) NSArray<NSDictionary *> *visibleProjectRows;
@property (nonatomic) AXProjectSelectionKind selectionKind;
@property (strong, nonatomic) Project *chosenProject;
@property (strong, nonatomic) NSFetchedResultsController *fetchedResultsController;
@property (nonatomic, strong) SettingsManager *settingsManager;
@end

@implementation AXProjectCheckinSettingsViewController
@synthesize fetchedResultsController = __fetchedResultsController;

#pragma mark - view lifecycle

- (void)viewDidLoad {
    [super viewDidLoad];
    self.settingsManager = [SettingsManager new];

    self.title = self.controllerTitle;
    
    self.expandedProjects = [NSMutableSet set];
    self.tableView = ({
        UITableView *tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
        tableView.dataSource = self;
        tableView.delegate = self;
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
    
    if (self.isShowCancelAndDone) {
        UIBarButtonItem *rightButton = [[UIBarButtonItem alloc] initWithTitle:self.doneButtonTitle
                                                                        style:UIBarButtonItemStyleDone
                                                                       target:self
                                                                       action:@selector(done)];
        self.navigationItem.rightBarButtonItem = rightButton;
        
        UIBarButtonItem *leftButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
                                                                                    target:self
                                                                                    action:@selector(cancel)];
        self.navigationItem.leftBarButtonItem = leftButton;
    }
    
    UINib *colorCellNib;
    
    colorCellNib = [UINib nibWithNibName:ColorCellString
                                  bundle:nil];
    [self.tableView registerNib:colorCellNib
         forCellReuseIdentifier:ColorCellString];
    
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44.0;
    
    [self.settingsManager defaultProjectCheck];
    [self initializeSelection];
    [self rebuildVisibleProjectRows];
}

#pragma mark - UITableView Datasource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2;
}

- (void)initializeSelection {
    if (self.projectSelectionDelegate) {
        Project *project = [self.projectSelectionDelegate relevantProject];
        if (!project || [project.objectID isEqual:[[AXDataStore sharedInstance] getBasicProject].objectID]) {
            self.selectionKind = AXProjectSelectionNoProject;
        } else {
            self.selectionKind = AXProjectSelectionProject;
            self.chosenProject = project;
        }
    } else if (self.settingsManager.isCheckinSettingNoProject) {
        self.selectionKind = AXProjectSelectionNoProject;
    } else if (self.settingsManager.isCheckinSettingLastProject) {
        if (self.checkInOnProjectDelegate || self.isOldDataImport) {
            self.chosenProject = [[AXDataStore sharedInstance] lastProjectCheckedInOn];
            if (!self.chosenProject || [self.chosenProject.objectID isEqual:[[AXDataStore sharedInstance] getBasicProject].objectID]) {
                self.chosenProject = nil;
                self.selectionKind = AXProjectSelectionNoProject;
            } else {
                self.selectionKind = AXProjectSelectionProject;
            }
        } else {
            self.selectionKind = AXProjectSelectionLastProject;
        }
    } else {
        for (Project *project in self.fetchedResultsController.fetchedObjects) {
            if (project.defaultProject.boolValue) self.chosenProject = project;
            for (Project *child in project.sortedSubProjects) {
                if (child.defaultProject.boolValue) self.chosenProject = child;
            }
        }
        self.selectionKind = self.chosenProject ? AXProjectSelectionProject : AXProjectSelectionUnset;
    }
    for (Project *project in self.fetchedResultsController.fetchedObjects) {
        if (self.chosenProject && [project.sortedSubProjects containsObject:self.chosenProject]) {
            [self.expandedProjects addObject:project];
        }
    }
}

- (void)rebuildVisibleProjectRows {
    NSArray<Project *> *projects = self.fetchedResultsController.fetchedObjects ?: @[];
    [self.expandedProjects intersectSet:[NSSet setWithArray:projects]];
    NSMutableArray *rows = [NSMutableArray array];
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
    if (section == 0) return (self.projectSelectionDelegate || self.checkInOnProjectDelegate || self.isOldDataImport) ? 1 : 2;
    return self.visibleProjectRows.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        static NSString *identifier = @"ProjectSelectionOption";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.textLabel.text = indexPath.row == 0 ? NSLS_SETTINGS_DEFAULTPROJECT_NOPROJECT : NSLS_SETTINGS_DEFAULTPROJECT_LASTPROJECT;
        AXProjectSelectionKind kind = indexPath.row == 0 ? AXProjectSelectionNoProject : AXProjectSelectionLastProject;
        cell.accessoryType = self.selectionKind == kind ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }
    NSDictionary *row = self.visibleProjectRows[indexPath.row];
    Project *project = row[@"project"];
    if (row[@"parent"]) {
        static NSString *identifier = @"ProjectSelectionChild";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.backgroundColor = GLOBALBACKGROUNDCOLOR2;
        cell.textLabel.text = project.name;
        cell.accessoryType = self.selectionKind == AXProjectSelectionProject && [project isEqual:self.chosenProject] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        return cell;
    }
    ColorSimpleProjectListTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ColorCellString forIndexPath:indexPath];
    [cell setSecondaryColor:GLOBALBACKGROUNDCOLOR2];
    cell.customTextLabel.text = project.name;
    cell.colorView.backgroundColor = project.color;
    BOOL expandable = project.subProjects.count > 0;
    [cell setExpandable:expandable];
    [cell setExpanded:expandable && [self.expandedProjects containsObject:project]];
    [cell removeIndicatorView];
    if (expandable) {
        UIButton *button = [cell getExpandButton];
        button.transform = [cell isExpanded] ? CGAffineTransformMakeRotation(M_PI) : CGAffineTransformIdentity;
        [button removeTarget:self action:@selector(toggleExpandedProject:) forControlEvents:UIControlEventTouchUpInside];
        [button addTarget:self action:@selector(toggleExpandedProject:) forControlEvents:UIControlEventTouchUpInside];
        if ([cell isExpanded]) [cell addIndicatorView];
    } else {
        cell.accessoryType = self.selectionKind == AXProjectSelectionProject && [project isEqual:self.chosenProject] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    }
    return cell;
}

- (void)toggleProjectAtIndexPath:(NSIndexPath *)indexPath {
    if (!indexPath || indexPath.section != 1) return;
    NSDictionary *row = self.visibleProjectRows[indexPath.row];
    Project *project = row[@"project"];
    if (row[@"parent"] || project.subProjects.count == 0) return;
    if ([self.expandedProjects containsObject:project]) [self.expandedProjects removeObject:project];
    else [self.expandedProjects addObject:project];
    [self rebuildVisibleProjectRows];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:1] withRowAnimation:UITableViewRowAnimationNone];
}

- (void)toggleExpandedProject:(UIButton *)button {
    CGPoint position = [button convertPoint:CGPointZero toView:self.tableView];
    [self toggleProjectAtIndexPath:[self.tableView indexPathForRowAtPoint:position]];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    AXProjectSelectionKind kind;
    Project *project = nil;
    if (indexPath.section == 0) {
        kind = indexPath.row == 0 ? AXProjectSelectionNoProject : AXProjectSelectionLastProject;
    } else {
        NSDictionary *row = self.visibleProjectRows[indexPath.row];
        project = row[@"project"];
        if (!row[@"parent"] && project.subProjects.count > 0) {
            [self toggleProjectAtIndexPath:indexPath];
            return;
        }
        kind = AXProjectSelectionProject;
    }
    if (self.selectionKind == kind && (kind != AXProjectSelectionProject || [project isEqual:self.chosenProject])) return;
    self.selectionKind = kind;
    self.chosenProject = project;
    if (!self.isOldDataImport) [self saveSettings];
    [tableView reloadData];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    // wenn die letzten zwei bedingungen wahr sind bedeutet das,
    // dass dieser kontroller für die settings hergenommen wird
    // und wir den Erklärungstext sehen wollen
    if (self.firstSectionFooterTitle &&
        section == [tableView numberOfSections] - 1) {
        return self.firstSectionFooterTitle;
    }

    return @"";
}

#pragma mark - private methods

- (Project *)saveSettings {
    Project *selectedProject = nil;
    if (self.selectionKind == AXProjectSelectionUnset) return nil;
    if (self.selectionKind != AXProjectSelectionProject) {
        if (self.selectionKind == AXProjectSelectionNoProject) {
            if (self.projectSelectionDelegate ||
                self.checkInOnProjectDelegate) {
                Project *basicProject = [[AXDataStore sharedInstance] getBasicProjectWithContext:self.childContext];
                [self.projectSelectionDelegate projectSelectionChanged:basicProject];
                selectedProject = basicProject;
            } else {
                [self.settingsManager setIsCheckinSettingNoProject:YES];
                [self.settingsManager setIsCheckinSettingLastProject:NO];
                Project *project = [[AXDataStore sharedInstance] getBasicProjectWithContext:self.childContext];
                project.defaultProject = @YES;
                for (Project *item in self.fetchedResultsController.fetchedObjects) {
                    item.defaultProject = @NO;
                    NSArray<Project *> *subProjects = [item.subProjects allObjects];
                    if ([subProjects count] > 0) {
                        for (Project *item in subProjects) {
                            item.defaultProject = @NO;
                        }
                    }
                }
            }
        } else {
            // last project wird für
            // self.projectSelectionDelegate || self.checkInOnProjectDelegate
            // nicht angezeigt
            [self.settingsManager setIsCheckinSettingNoProject:NO];
            [self.settingsManager setIsCheckinSettingLastProject:YES];
            Project *project = [[AXDataStore sharedInstance] getBasicProjectWithContext:self.childContext];
            project.defaultProject = @NO;
            for (Project *item in self.fetchedResultsController.fetchedObjects) {
                item.defaultProject = @NO;
                NSArray<Project *> *subProjects = [item.subProjects allObjects];
                if ([subProjects count] > 0) {
                    for (Project *item in subProjects) {
                        item.defaultProject = @NO;
                    }
                }
            }
        }
    } else {
        Project *projectInQuestion = self.chosenProject;
        if (!projectInQuestion) return nil;

        if (self.projectSelectionDelegate ||
            self.checkInOnProjectDelegate) {
            [self.projectSelectionDelegate projectSelectionChanged:projectInQuestion];
            selectedProject = projectInQuestion;
        } else {
            Project *basicProject = [[AXDataStore sharedInstance] getBasicProjectWithContext:self.childContext];
            basicProject.defaultProject = @NO;
            [self.settingsManager setIsCheckinSettingNoProject:NO];
            [self.settingsManager setIsCheckinSettingLastProject:NO];
            for (Project *item in self.fetchedResultsController.fetchedObjects) {
                if ([item isEqual:projectInQuestion]) {
                    item.defaultProject = @YES;
                } else {
                    item.defaultProject = @NO;
                }
                NSArray<Project *> *subProjects = [item.subProjects allObjects];
                if ([subProjects count] > 0) {
                    for (Project *item in subProjects) {
                        if ([item isEqual:projectInQuestion]) {
                            item.defaultProject = @YES;
                        } else {
                            item.defaultProject = @NO;
                        }
                    }
                }
            }
        }
    }
    
    return selectedProject;
}

- (Project *)getSelectedProject {
    if (self.selectionKind == AXProjectSelectionNoProject) {
        return [[AXDataStore sharedInstance] getBasicProjectWithContext:self.childContext];
    }
    return self.selectionKind == AXProjectSelectionProject ? self.chosenProject : nil;
}

#pragma mark - Fetched results controller

- (NSFetchedResultsController *)fetchedResultsController {
    if (__fetchedResultsController != nil) {
        return __fetchedResultsController;
    }
    
    if (self.projectSelectionDelegate) {
        self.fetchedResultsController = [[AXDataStore sharedInstance]
                                         runningProjects:self.childContext
                                         withinStart:[self.projectSelectionDelegate projectStart]
                                         andEnd:[self.projectSelectionDelegate projectEnd]];
    } else if (self.isOldDataImport) {
        self.fetchedResultsController = [[AXDataStore sharedInstance]
                                         getAllActiveProjectsWithContext:self.childContext];
    } else {
        self.fetchedResultsController = [[AXDataStore sharedInstance]
                                         runningProjects:self.childContext
                                         withinStart:nil
                                         andEnd:nil];
    }
    
    self.fetchedResultsController.delegate = self;

    return __fetchedResultsController;
}

//- (void)controllerWillChangeContent:(NSFetchedResultsController *)controller {
//    [self.tableView beginUpdates];
//}
//
////- (void)controller:(NSFetchedResultsController *)controller didChangeSection:(id <NSFetchedResultsSectionInfo>)sectionInfo
////		   atIndex:(NSUInteger)sectionIndex forChangeType:(NSFetchedResultsChangeType)type {
////	switch (type) {
////		case NSFetchedResultsChangeInsert :
////			[self.tableView insertSections:[NSIndexSet indexSetWithIndex:sectionIndex] withRowAnimation:UITableViewRowAnimationFade];
////			break;
////
////		case NSFetchedResultsChangeDelete :
////			[self.tableView deleteSections:[NSIndexSet indexSetWithIndex:sectionIndex] withRowAnimation:UITableViewRowAnimationFade];
////			break;
////	}
////}
//
//- (void)controller:(NSFetchedResultsController *)controller didChangeObject:(id)anObject
//       atIndexPath:(NSIndexPath *)indexPath forChangeType:(NSFetchedResultsChangeType)type
//      newIndexPath:(NSIndexPath *)newIndexPath {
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
//            [self configureCell:[tableView cellForRowAtIndexPath:indexPath] atIndexPath:indexPath];
//            break;
//        case NSFetchedResultsChangeMove :
//            [tableView deleteRowsAtIndexPaths:[NSArray arrayWithObject:indexPath] withRowAnimation:UITableViewRowAnimationFade];
//            [tableView insertRowsAtIndexPaths:[NSArray arrayWithObject:newIndexPath] withRowAnimation:UITableViewRowAnimationFade];
//            break;
//    }
//}

- (void)controllerDidChangeContent:(NSFetchedResultsController *)controller {
//    [self.tableView endUpdates];
    [self rebuildVisibleProjectRows];
    [self.tableView reloadData];
}

#pragma mark - bar button methods

- (void)done {
    if (self.checkInOnProjectDelegate) {
        [self.checkInOnProjectDelegate triggerCheckInOnProject:[self saveSettings]];
    }
    [self dismissViewControllerAnimated:YES
                             completion:^{
                                 if (self.selectedProjectBlock) {
                                     self.selectedProjectBlock([self getSelectedProject]);
                                 }
                             }];
}

- (void)cancel {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
