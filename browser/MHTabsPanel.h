#import <UIKit/UIKit.h>

#import "MHTabOverviewView.h"

@class MHTabList;
@class MHTabsPanel;

@protocol MHTabsPanelDelegate <MHTabOverviewViewDelegate>

- (void)tabsPanelDidRequestNewTab:(MHTabsPanel*)panel;
- (void)tabsPanelDidRequestClosingAllTabs:(MHTabsPanel*)panel;
- (void)tabsPanelDidFinish:(MHTabsPanel*)panel;

@end

@interface MHTabsPanel : UIView {
    id<MHTabsPanelDelegate> _delegate;
    MHTabOverviewView* _overview;
    UIView* _bar;
    UIButton* _closeAllButton;
    UIButton* _newTabButton;
    UIButton* _doneButton;
    CGFloat _topInset;
}

@property (nonatomic, assign) CGFloat topInset;

- (id)initWithTabList:(MHTabList*)tabList delegate:(id<MHTabsPanelDelegate>)delegate;
- (void)reloadTabs;
- (void)revealSelectedTab;

@end
