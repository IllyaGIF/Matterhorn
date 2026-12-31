#import "MHStartView.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHSiteIconStore.h"
#import "MHSiteIconView.h"
#import "MHTab.h"
#import "MHVisitStore.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kTitleHeight = 34;
constexpr CGFloat kTitleSpacing = 14;
constexpr CGFloat kVerticalPosition = 0.36f;
constexpr CGFloat kFilledTopInset = 28;
constexpr CGFloat kSectionSpacing = 24;
constexpr CGFloat kContentWidth = 560;
constexpr CGFloat kSideInset = 16;
constexpr CGFloat kTileWidth = 72;
constexpr CGFloat kTileIconSide = 48;
constexpr CGFloat kTileHeight = 78;
constexpr CGFloat kTileFontSize = 12;
constexpr CGFloat kRowHeight = 40;
constexpr CGFloat kRowFontSize = 15;
constexpr NSUInteger kMaximumTiles = 12;
constexpr NSUInteger kMaximumClosedRows = 5;
NSString* const kBrowserName = @"Matterhorn";

UIButton* createTile(MHVisit* place)
{
    UIButton* tile = [UIButton buttonWithType:UIButtonTypeCustom];
    NSString* site = [MHSiteIconStore siteOfAddress:place.address];
    tile.accessibilityLabel = [place.title length] ? place.title : [site length] ? site : place.address;
    MHSiteIconView* icon = [[MHSiteIconView alloc] initWithFrame:CGRectMake((kTileWidth - kTileIconSide) / 2, 0, kTileIconSide, kTileIconSide)];
    icon.address = place.address;
    [tile addSubview:icon];
    [icon release];
    UILabel* name = [[UILabel alloc] initWithFrame:CGRectMake(0, kTileIconSide + 4, kTileWidth, 18)];
    name.backgroundColor = [UIColor clearColor];
    name.textColor = secondaryTextColor();
    name.textAlignment = NSTextAlignmentCenter;
    name.font = [UIFont systemFontOfSize:kTileFontSize];
    name.text = tile.accessibilityLabel;
    [tile addSubview:name];
    [name release];
    return tile;
}

UILabel* createSectionTitle(NSString* text)
{
    UILabel* title = [[UILabel alloc] initWithFrame:CGRectZero];
    title.backgroundColor = baseColor();
    title.textColor = secondaryTextColor();
    title.font = [UIFont systemFontOfSize:kRowFontSize];
    title.text = text;
    return title;
}

UIButton* createRow(MHTab* tab)
{
    UIButton* row = [UIButton buttonWithType:UIButtonTypeCustom];
    row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    row.titleLabel.font = [UIFont systemFontOfSize:kRowFontSize];
    row.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [row setTitle:[tab displayTitle] forState:UIControlStateNormal];
    [row setTitleColor:textColor() forState:UIControlStateNormal];
    [row setTitleColor:secondaryTextColor() forState:UIControlStateHighlighted];
    return row;
}

void removeButtons(NSMutableArray* buttons)
{
    [buttons makeObjectsPerformSelector:@selector(removeFromSuperview)];
    [buttons removeAllObjects];
}

}

@interface MHStartView ()

- (void)chooseTile:(UIButton*)tile;
- (void)chooseFrequentTile:(UIButton*)tile;
- (void)frequentTilePressed:(UILongPressGestureRecognizer*)press;
- (void)chooseRow:(UIButton*)row;
- (CGFloat)layoutTiles:(NSArray*)tiles title:(UILabel*)title x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width;

@end

@implementation MHStartView

@synthesize startDelegate = _startDelegate;

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    self.alwaysBounceVertical = NO;
    self.scrollsToTop = NO;
    self.indicatorStyle = indicatorStyle();
    _tiles = [[NSMutableArray alloc] init];
    _frequentTiles = [[NSMutableArray alloc] init];
    _closedRows = [[NSMutableArray alloc] init];
    _mountain = [[UIImageView alloc] initWithImage:mountainImage()];
    [self addSubview:_mountain];
    _title = [[UILabel alloc] initWithFrame:CGRectZero];
    _title.backgroundColor = baseColor();
    _title.textColor = textColor();
    _title.textAlignment = NSTextAlignmentCenter;
    UIFont* const light = [UIFont fontWithName:@"HelveticaNeue-Light" size:26];
    _title.font = light ? light : [UIFont systemFontOfSize:26];
    _title.text = kBrowserName;
    [self addSubview:_title];
    _bookmarksTitle = createSectionTitle(NSLocalizedString(@"Bookmarks", nil));
    [self addSubview:_bookmarksTitle];
    _frequentTitle = createSectionTitle(NSLocalizedString(@"Frequently visited", nil));
    [self addSubview:_frequentTitle];
    _closedTitle = createSectionTitle(NSLocalizedString(@"Recently closed", nil));
    [self addSubview:_closedTitle];
    _privateNote = [[UILabel alloc] initWithFrame:CGRectZero];
    _privateNote.backgroundColor = baseColor();
    _privateNote.textColor = secondaryTextColor();
    _privateNote.textAlignment = NSTextAlignmentCenter;
    _privateNote.numberOfLines = 0;
    _privateNote.font = [UIFont systemFontOfSize:kRowFontSize];
    _privateNote.text = NSLocalizedString(@"Pages from private tabs are not saved in the history. Sign-ins and cookies are deleted when the last private tab is closed.", nil);
    _privateNote.hidden = YES;
    [self addSubview:_privateNote];
    return self;
}

- (void)dealloc
{
    [_mountain release];
    [_title release];
    [_bookmarksTitle release];
    [_frequentTitle release];
    [_closedTitle release];
    [_privateNote release];
    [_bookmarks release];
    [_frequentSites release];
    [_closedTabs release];
    [_tiles release];
    [_frequentTiles release];
    [_closedRows release];
    [super dealloc];
}

- (void)showPrivateNoteWithBookmarks:(NSArray*)bookmarks
{
    [self showBookmarks:bookmarks frequentSites:nil closedTabs:nil];
    _title.text = NSLocalizedString(@"Private tab", nil);
    _privateNote.hidden = NO;
}

- (void)showBookmarks:(NSArray*)bookmarks frequentSites:(NSArray*)frequentSites closedTabs:(NSArray*)closedTabs
{
    _title.text = kBrowserName;
    _privateNote.hidden = YES;
    [_bookmarks release];
    _bookmarks = [[bookmarks subarrayWithRange:NSMakeRange(0, MIN([bookmarks count], kMaximumTiles))] retain];
    [frequentSites retain];
    [_frequentSites release];
    _frequentSites = frequentSites;
    [_closedTabs release];
    _closedTabs = [[closedTabs subarrayWithRange:NSMakeRange(0, MIN([closedTabs count], kMaximumClosedRows))] retain];
    removeButtons(_tiles);
    removeButtons(_frequentTiles);
    removeButtons(_closedRows);
    for (MHVisit* bookmark in _bookmarks) {
        UIButton* tile = createTile(bookmark);
        [tile addTarget:self action:@selector(chooseTile:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:tile];
        [_tiles addObject:tile];
    }
    for (MHVisit* site in _frequentSites) {
        UIButton* tile = createTile(site);
        [tile addTarget:self action:@selector(chooseFrequentTile:) forControlEvents:UIControlEventTouchUpInside];
        UILongPressGestureRecognizer* press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(frequentTilePressed:)];
        [tile addGestureRecognizer:press];
        [press release];
        [self addSubview:tile];
        [_frequentTiles addObject:tile];
    }
    _frequentTitle.hidden = ![_frequentTiles count];
    _bookmarksTitle.hidden = _frequentTitle.hidden || ![_tiles count];
    for (MHTab* tab in _closedTabs) {
        UIButton* row = createRow(tab);
        [row addTarget:self action:@selector(chooseRow:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:row];
        [_closedRows addObject:row];
    }
    _closedTitle.hidden = ![_closedRows count];
    [self setNeedsLayout];
}

- (CGFloat)layoutTiles:(NSArray*)tiles title:(UILabel*)title x:(CGFloat)x y:(CGFloat)y width:(CGFloat)width
{
    if (![tiles count])
        return y;
    if (!title.hidden) {
        title.frame = CGRectMake(x, y, width, kRowHeight);
        y += kRowHeight;
    }
    const NSUInteger columns = MAX(1, static_cast<NSUInteger>(width / kTileWidth));
    const CGFloat step = width / columns;
    const CGFloat tilesX = title.hidden && [tiles count] < columns ? x + (columns - [tiles count]) * step / 2 : x;
    for (NSUInteger index = 0; index < [tiles count]; ++index)
        [[tiles objectAtIndex:index] setFrame:CGRectMake(floorf(tilesX + (index % columns) * step + (step - kTileWidth) / 2), y + (index / columns) * kTileHeight, kTileWidth, kTileHeight)];
    return y + (([tiles count] + columns - 1) / columns) * kTileHeight + kSectionSpacing / 2;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGSize mountain = _mountain.image.size;
    const CGFloat groupHeight = mountain.height + kTitleSpacing + kTitleHeight;
    const BOOL filled = [_tiles count] || [_frequentTiles count] || [_closedRows count];
    CGFloat y = filled ? kFilledTopInset : floorf(MAX(0, size.height * kVerticalPosition - groupHeight / 2));
    _mountain.frame = CGRectMake(floorf((size.width - mountain.width) / 2), y, mountain.width, mountain.height);
    _title.frame = CGRectMake(0, y + mountain.height + kTitleSpacing, size.width, kTitleHeight);
    y += groupHeight + kSectionSpacing;
    const CGFloat width = MIN(kContentWidth, size.width - kSideInset * 2);
    const CGFloat x = floorf((size.width - width) / 2);
    if (!_privateNote.hidden) {
        const CGFloat noteHeight = ceilf([_privateNote sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
        _privateNote.frame = CGRectMake(x, y - kSectionSpacing + kTitleSpacing, width, noteHeight);
        y += noteHeight + kTitleSpacing;
    }
    y = [self layoutTiles:_tiles title:_bookmarksTitle x:x y:y width:width];
    y = [self layoutTiles:_frequentTiles title:_frequentTitle x:x y:y width:width];
    if ([_closedRows count]) {
        _closedTitle.frame = CGRectMake(x, y, width, kRowHeight);
        y += kRowHeight;
        for (UIButton* row in _closedRows) {
            row.frame = CGRectMake(x, y, width, kRowHeight);
            y += kRowHeight;
        }
    }
    const CGSize content = CGSizeMake(size.width, filled ? y : 0);
    if (!CGSizeEqualToSize(content, self.contentSize))
        self.contentSize = content;
}

- (void)chooseTile:(UIButton*)tile
{
    [_startDelegate startView:self didSelectBookmark:[_bookmarks objectAtIndex:[_tiles indexOfObjectIdenticalTo:tile]]];
}

- (void)chooseFrequentTile:(UIButton*)tile
{
    [_startDelegate startView:self didSelectFrequentSite:[_frequentSites objectAtIndex:[_frequentTiles indexOfObjectIdenticalTo:tile]]];
}

- (void)frequentTilePressed:(UILongPressGestureRecognizer*)press
{
    const NSUInteger index = [_frequentTiles indexOfObjectIdenticalTo:press.view];
    if (press.state == UIGestureRecognizerStateBegan && index != NSNotFound)
        [_startDelegate startView:self didPressFrequentSite:[_frequentSites objectAtIndex:index] inTile:press.view];
}

- (void)chooseRow:(UIButton*)row
{
    [_startDelegate startView:self didSelectClosedTab:[_closedTabs objectAtIndex:[_closedRows indexOfObjectIdenticalTo:row]]];
}

@end
