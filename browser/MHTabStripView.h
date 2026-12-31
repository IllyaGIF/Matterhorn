#import <UIKit/UIKit.h>

@class MHTab;
@class MHTabList;
@class MHTabStripView;

@protocol MHTabStripViewDelegate <NSObject>

- (void)tabStrip:(MHTabStripView*)tabStrip didSelectTab:(MHTab*)tab;
- (void)tabStrip:(MHTabStripView*)tabStrip didCloseTab:(MHTab*)tab;
- (void)tabStripDidRequestNewTab:(MHTabStripView*)tabStrip;

@end

@interface MHTabStripView : UIView {
    id<MHTabStripViewDelegate> _delegate;
    MHTabList* _tabList;
    UIScrollView* _scrollView;
    UIButton* _newTabButton;
    NSMutableArray* _items;
    uint32_t _revealedIdentifier;
}

@property (nonatomic, assign) id<MHTabStripViewDelegate> delegate;

- (id)initWithFrame:(CGRect)frame tabList:(MHTabList*)tabList;
- (void)reloadTabs;

@end
