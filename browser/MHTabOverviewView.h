#import <UIKit/UIKit.h>

@class MHTab;
@class MHTabList;
@class MHTabOverviewView;

@protocol MHTabOverviewViewDelegate <NSObject>

- (void)tabOverview:(MHTabOverviewView*)tabOverview didSelectTab:(MHTab*)tab;
- (void)tabOverview:(MHTabOverviewView*)tabOverview didCloseTab:(MHTab*)tab;
- (UIImage*)tabOverview:(MHTabOverviewView*)tabOverview snapshotOfTab:(MHTab*)tab;

@end

@interface MHTabOverviewView : UIScrollView {
    id<MHTabOverviewViewDelegate> _overviewDelegate;
    MHTabList* _tabList;
    NSMutableDictionary* _cards;
}

@property (nonatomic, assign) id<MHTabOverviewViewDelegate> overviewDelegate;

- (id)initWithFrame:(CGRect)frame tabList:(MHTabList*)tabList;
- (void)reloadTabs;
- (void)revealSelectedTab;

@end
