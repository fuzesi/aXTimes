// Shared behavior for the app's expandable report and project rows.
#import <UIKit/UIKit.h>

NS_SWIFT_UI_ACTOR
@protocol AXExpandableCell <NSObject>
- (BOOL)isExpandable;
- (BOOL)isExpanded;
- (void)setExpanded:(BOOL)expanded;
- (UIButton *)getExpandButton;
- (void)setSecondaryColor:(UIColor *)color;
- (void)addIndicatorView;
- (void)removeIndicatorView;
@end
