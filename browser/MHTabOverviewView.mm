#import "MHTabOverviewView.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHSiteIconView.h"
#import "MHSnapshotView.h"
#import "MHTab.h"
#import "MHTabList.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kSpacing = 10;
constexpr CGFloat kMinimumCardWidth = 140;
constexpr CGFloat kSnapshotAspect = 0.9f;
constexpr CGFloat kTitleHeight = 32;
constexpr CGFloat kTitleInset = 10;
constexpr CGFloat kMaskInset = 6;
constexpr CGFloat kMaskWidth = 24;
constexpr CGFloat kIconSide = 18;
constexpr CGFloat kIconInset = 8;
constexpr CGFloat kCloseButtonWidth = 40;
constexpr CGFloat kCloseGlyphShift = 6;
constexpr CGFloat kTitleFontSize = 13;
constexpr CGFloat kCornerRadius = 8;
constexpr CGFloat kSelectionWidth = 2;
constexpr NSUInteger kSpareRows = 1;

}

@interface MHTabCard : UIControl {
    MHTab* _tab;
    UILabel* _titleLabel;
    UIImageView* _maskView;
    MHSiteIconView* _siteIcon;
    UIButton* _closeButton;
    MHSnapshotView* _snapshotView;
}

@property (nonatomic, readonly) MHTab* tab;
@property (nonatomic, readonly) UIButton* closeButton;
@property (nonatomic, readonly) MHSnapshotView* snapshotView;

- (id)initWithTab:(MHTab*)tab;
- (void)updateTitle;

@end

@implementation MHTabCard

@synthesize tab = _tab;
@synthesize closeButton = _closeButton;
@synthesize snapshotView = _snapshotView;

- (id)initWithTab:(MHTab*)tab
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _tab = [tab retain];
    self.backgroundColor = tab.confidential ? raisedPrivateColor() : raisedColor();
    self.clipsToBounds = YES;
    roundCorners(self.layer, kCornerRadius);
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.textColor = textColor();
    _titleLabel.font = [UIFont systemFontOfSize:kTitleFontSize];
    [self addSubview:_titleLabel];
    if (tab.confidential) {
        _maskView = [[UIImageView alloc] initWithImage:maskGlyph(textColor())];
        _maskView.contentMode = UIViewContentModeCenter;
        [self addSubview:_maskView];
    }
    _snapshotView = [[MHSnapshotView alloc] initWithFrame:CGRectZero];
    _snapshotView.backgroundColor = barColor();
    [self addSubview:_snapshotView];
    _siteIcon = [[MHSiteIconView alloc] initWithFrame:CGRectMake(0, 0, kIconSide, kIconSide)];
    [self addSubview:_siteIcon];
    _closeButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_closeButton setImage:closeGlyph(textColor()) forState:UIControlStateNormal];
    [_closeButton setImage:closeGlyph(secondaryTextColor()) forState:UIControlStateHighlighted];
    _closeButton.imageEdgeInsets = UIEdgeInsetsMake(0, kCloseGlyphShift * 2, 0, 0);
    _closeButton.accessibilityLabel = NSLocalizedString(@"Close tab", nil);
    [self addSubview:_closeButton];
    return self;
}

- (void)dealloc
{
    [_tab release];
    [_titleLabel release];
    [_maskView release];
    [_siteIcon release];
    [_closeButton release];
    [_snapshotView release];
    [super dealloc];
}

- (void)setSelected:(BOOL)selected
{
    [super setSelected:selected];
    outlineLayer(self.layer, selected ? kSelectionWidth : 0, textColor());
}

- (void)updateTitle
{
    _titleLabel.text = [_tab displayTitle];
    _siteIcon.address = _tab.confidential ? nil : [_tab currentEntry].address;
    _siteIcon.hidden = !_siteIcon.address;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGFloat titleInset = _maskView ? kMaskInset * 2 + kMaskWidth : _siteIcon.hidden ? kTitleInset : kIconInset * 2 + kIconSide;
    _siteIcon.frame = CGRectMake(kIconInset, floorf((kTitleHeight - kIconSide) / 2), kIconSide, kIconSide);
    _maskView.frame = CGRectMake(kMaskInset, 0, kMaskWidth, kTitleHeight);
    _titleLabel.frame = CGRectMake(titleInset, 0, size.width - titleInset - kCloseButtonWidth, kTitleHeight);
    _closeButton.frame = CGRectMake(size.width - kCloseButtonWidth, 0, kCloseButtonWidth, kTitleHeight);
    _snapshotView.frame = CGRectMake(0, kTitleHeight, size.width, size.height - kTitleHeight);
}

@end

@interface MHTabOverviewView ()

- (NSUInteger)columnCount;
- (CGRect)frameOfCardAtIndex:(NSUInteger)index;
- (NSRange)indexesNearVisibleArea;
- (void)updateCard:(MHTabCard*)card;
- (MHTabCard*)addCardForTab:(MHTab*)tab frame:(CGRect)frame;
- (void)selectCard:(MHTabCard*)card;
- (void)closeCard:(UIButton*)button;

@end

@implementation MHTabOverviewView

@synthesize overviewDelegate = _overviewDelegate;

- (id)initWithFrame:(CGRect)frame tabList:(MHTabList*)tabList
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    self.alwaysBounceVertical = YES;
    self.indicatorStyle = indicatorStyle();
    _tabList = [tabList retain];
    _cards = [[NSMutableDictionary alloc] init];
    return self;
}

- (void)dealloc
{
    [_tabList release];
    [_cards release];
    [super dealloc];
}

- (NSUInteger)columnCount
{
    return MAX(1, static_cast<NSInteger>((self.bounds.size.width - kSpacing) / (kMinimumCardWidth + kSpacing)));
}

- (CGRect)frameOfCardAtIndex:(NSUInteger)index
{
    const NSUInteger columns = [self columnCount];
    const CGFloat cardWidth = floorf((self.bounds.size.width - kSpacing) / columns) - kSpacing;
    const CGFloat cardHeight = floorf(cardWidth * kSnapshotAspect) + kTitleHeight;
    return CGRectMake(kSpacing + (index % columns) * (cardWidth + kSpacing), kSpacing + (index / columns) * (cardHeight + kSpacing), cardWidth, cardHeight);
}

- (NSRange)indexesNearVisibleArea
{
    const CGRect visible = self.bounds;
    const NSUInteger count = [_tabList.tabs count];
    if (CGRectIsEmpty(visible) || !count)
        return NSMakeRange(0, 0);
    const NSUInteger columns = [self columnCount];
    const NSUInteger lastRow = (count - 1) / columns;
    const CGFloat rowHeight = CGRectGetMinY([self frameOfCardAtIndex:columns]) - CGRectGetMinY([self frameOfCardAtIndex:0]);
    const NSUInteger topRow = MIN(lastRow, static_cast<NSUInteger>(MAX(0, CGRectGetMinY(visible) / rowHeight)));
    const NSUInteger bottomRow = MIN(lastRow, static_cast<NSUInteger>(MAX(0, CGRectGetMaxY(visible) / rowHeight)) + kSpareRows);
    const NSUInteger first = (topRow > kSpareRows ? topRow - kSpareRows : 0) * columns;
    return NSMakeRange(first, MIN(count, (bottomRow + 1) * columns) - first);
}

- (void)updateCard:(MHTabCard*)card
{
    card.selected = card.tab == _tabList.selectedTab;
    [card updateTitle];
    card.snapshotView.image = [_overviewDelegate tabOverview:self snapshotOfTab:card.tab];
}

- (MHTabCard*)addCardForTab:(MHTab*)tab frame:(CGRect)frame
{
    const BOOL animated = [UIView areAnimationsEnabled];
    [UIView setAnimationsEnabled:NO];
    MHTabCard* card = [[[MHTabCard alloc] initWithTab:tab] autorelease];
    [card addTarget:self action:@selector(selectCard:) forControlEvents:UIControlEventTouchUpInside];
    [card.closeButton addTarget:self action:@selector(closeCard:) forControlEvents:UIControlEventTouchUpInside];
    card.frame = frame;
    [self updateCard:card];
    [self insertSubview:card atIndex:0];
    [card layoutIfNeeded];
    [UIView setAnimationsEnabled:animated];
    return card;
}

- (void)reloadTabs
{
    for (MHTabCard* card in [_cards allValues])
        [self updateCard:card];
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    NSArray* tabs = _tabList.tabs;
    const NSUInteger count = [tabs count];
    const CGSize content = CGSizeMake(self.bounds.size.width, count ? CGRectGetMaxY([self frameOfCardAtIndex:count - 1]) + kSpacing : 0);
    if (!CGSizeEqualToSize(content, self.contentSize))
        self.contentSize = content;
    const NSRange shown = [self indexesNearVisibleArea];
    NSMutableDictionary* previous = _cards;
    _cards = [[NSMutableDictionary alloc] initWithCapacity:shown.length];
    for (NSUInteger index = shown.location; index < NSMaxRange(shown); ++index) {
        MHTab* tab = [tabs objectAtIndex:index];
        NSNumber* key = [NSNumber numberWithUnsignedInt:tab.identifier];
        const CGRect frame = [self frameOfCardAtIndex:index];
        MHTabCard* card = [previous objectForKey:key];
        if (card && !CGRectEqualToRect(card.frame, frame))
            card.frame = frame;
        [_cards setObject:card ? card : [self addCardForTab:tab frame:frame] forKey:key];
        [previous removeObjectForKey:key];
    }
    for (MHTabCard* card in [previous allValues])
        [card removeFromSuperview];
    [previous release];
}

- (void)revealSelectedTab
{
    [self layoutIfNeeded];
    const NSUInteger index = [_tabList.tabs indexOfObjectIdenticalTo:_tabList.selectedTab];
    if (index != NSNotFound)
        [self scrollRectToVisible:CGRectInset([self frameOfCardAtIndex:index], 0, -kSpacing) animated:NO];
}

- (void)selectCard:(MHTabCard*)card
{
    [_overviewDelegate tabOverview:self didSelectTab:card.tab];
}

- (void)closeCard:(UIButton*)button
{
    MHTabCard* card = (MHTabCard*)button.superview;
    [_overviewDelegate tabOverview:self didCloseTab:[[card.tab retain] autorelease]];
}

@end
