#import <UIKit/UIKit.h>

@class MHStartView;
@class MHTab;
@class MHVisit;

@protocol MHStartViewDelegate <NSObject>

- (void)startView:(MHStartView*)startView didSelectBookmark:(MHVisit*)bookmark;
- (void)startView:(MHStartView*)startView didSelectFrequentSite:(MHVisit*)site;
- (void)startView:(MHStartView*)startView didPressFrequentSite:(MHVisit*)site inTile:(UIView*)tile;
- (void)startView:(MHStartView*)startView didSelectClosedTab:(MHTab*)tab;

@end

@interface MHStartView : UIScrollView {
    id<MHStartViewDelegate> _startDelegate;
    UIImageView* _mountain;
    UILabel* _title;
    UILabel* _bookmarksTitle;
    UILabel* _frequentTitle;
    UILabel* _closedTitle;
    UILabel* _privateNote;
    NSArray* _bookmarks;
    NSArray* _frequentSites;
    NSArray* _closedTabs;
    NSMutableArray* _tiles;
    NSMutableArray* _frequentTiles;
    NSMutableArray* _closedRows;
}

@property (nonatomic, assign) id<MHStartViewDelegate> startDelegate;

- (void)showBookmarks:(NSArray*)bookmarks frequentSites:(NSArray*)frequentSites closedTabs:(NSArray*)closedTabs;
- (void)showPrivateNoteWithBookmarks:(NSArray*)bookmarks;

@end
