#import "MHTabStripView.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHSiteIconView.h"
#import "MHTab.h"
#import "MHTabList.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kMinimumTabWidth = 112;
constexpr CGFloat kMaximumTabWidth = 230;
constexpr CGFloat kTabSpacing = 3;
constexpr CGFloat kTabTopInset = 4;
constexpr CGFloat kTabCornerRadius = 8;
constexpr CGFloat kTitleInset = 10;
constexpr CGFloat kMaskInset = 6;
constexpr CGFloat kMaskWidth = 24;
constexpr CGFloat kIconSide = 18;
constexpr CGFloat kIconInset = 8;
constexpr CGFloat kCloseButtonWidth = 36;
constexpr CGFloat kCloseGlyphShift = 4;
constexpr CGFloat kNewTabButtonWidth = 44;
constexpr CGFloat kTitleFontSize = 13;

}

@interface MHTabStripItem : UIControl {
    MHTab* _tab;
    UILabel* _titleLabel;
    UIImageView* _maskView;
    MHSiteIconView* _siteIcon;
    UIButton* _closeButton;
}

@property (nonatomic, retain) MHTab* tab;
@property (nonatomic, readonly) UIButton* closeButton;

- (void)updateTitle;

@end

@implementation MHTabStripItem

@synthesize tab = _tab;
@synthesize closeButton = _closeButton;

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    roundCorners(self.layer, kTabCornerRadius);
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.font = [UIFont systemFontOfSize:kTitleFontSize];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_titleLabel];
    _maskView = [[UIImageView alloc] initWithImage:maskGlyph(textColor())];
    _maskView.contentMode = UIViewContentModeCenter;
    [self addSubview:_maskView];
    _siteIcon = [[MHSiteIconView alloc] initWithFrame:CGRectMake(0, 0, kIconSide, kIconSide)];
    [self addSubview:_siteIcon];
    _closeButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_closeButton setImage:closeGlyph(secondaryTextColor()) forState:UIControlStateNormal];
    [_closeButton setImage:closeGlyph(textColor()) forState:UIControlStateHighlighted];
    _closeButton.imageEdgeInsets = UIEdgeInsetsMake(0, kCloseGlyphShift * 2, 0, 0);
    _closeButton.accessibilityLabel = NSLocalizedString(@"Close tab", nil);
    [self addSubview:_closeButton];
    [self setSelected:NO];
    return self;
}

- (void)dealloc
{
    [_tab release];
    [_titleLabel release];
    [_maskView release];
    [_siteIcon release];
    [_closeButton release];
    [super dealloc];
}

- (void)setSelected:(BOOL)selected
{
    [super setSelected:selected];
    self.backgroundColor = !selected ? barColor() : _tab.confidential ? raisedPrivateColor() : raisedColor();
    _titleLabel.textColor = selected ? textColor() : secondaryTextColor();
}

- (void)updateTitle
{
    _titleLabel.text = [_tab displayTitle];
    _siteIcon.address = _tab.confidential ? nil : [_tab currentEntry].address;
    _siteIcon.hidden = !_siteIcon.address;
    _maskView.hidden = !_tab.confidential;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGFloat visibleHeight = size.height - kTabCornerRadius;
    _closeButton.frame = CGRectMake(size.width - kCloseButtonWidth, 0, kCloseButtonWidth, visibleHeight);
    const CGFloat titleInset = _tab.confidential ? kMaskInset * 2 + kMaskWidth : _siteIcon.hidden ? kTitleInset : kIconInset * 2 + kIconSide;
    _siteIcon.frame = CGRectMake(kIconInset, floorf((visibleHeight - kIconSide) / 2), kIconSide, kIconSide);
    _maskView.frame = CGRectMake(kMaskInset, 0, kMaskWidth, visibleHeight);
    _titleLabel.frame = CGRectMake(titleInset, 0, size.width - titleInset - kCloseButtonWidth, visibleHeight);
}

@end

@interface MHTabStripView ()

- (void)layoutTabs;
- (void)revealSelectedTab;
- (void)selectItem:(MHTabStripItem*)item;
- (void)closeItem:(UIButton*)button;
- (void)requestNewTab;

@end

@implementation MHTabStripView

@synthesize delegate = _delegate;

- (id)initWithFrame:(CGRect)frame tabList:(MHTabList*)tabList
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    self.clipsToBounds = YES;
    _tabList = [tabList retain];
    _items = [[NSMutableArray alloc] init];
    _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.scrollsToTop = NO;
    [self addSubview:_scrollView];
    _newTabButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_newTabButton setImage:addGlyph(textColor()) forState:UIControlStateNormal];
    [_newTabButton setImage:addGlyph(secondaryTextColor()) forState:UIControlStateHighlighted];
    _newTabButton.accessibilityLabel = NSLocalizedString(@"New tab", nil);
    [_newTabButton addTarget:self action:@selector(requestNewTab) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_newTabButton];
    [self reloadTabs];
    return self;
}

- (void)dealloc
{
    [_tabList release];
    [_items release];
    [_scrollView release];
    [_newTabButton release];
    [super dealloc];
}

- (void)reloadTabs
{
    NSArray* tabs = _tabList.tabs;
    while ([_items count] > [tabs count]) {
        [[_items lastObject] removeFromSuperview];
        [_items removeLastObject];
    }
    while ([_items count] < [tabs count]) {
        MHTabStripItem* item = [[MHTabStripItem alloc] initWithFrame:CGRectZero];
        [item addTarget:self action:@selector(selectItem:) forControlEvents:UIControlEventTouchDown];
        [item.closeButton addTarget:self action:@selector(closeItem:) forControlEvents:UIControlEventTouchUpInside];
        [_scrollView addSubview:item];
        [_items addObject:item];
        [item release];
    }
    for (NSUInteger index = 0; index < [tabs count]; ++index) {
        MHTabStripItem* item = [_items objectAtIndex:index];
        item.tab = [tabs objectAtIndex:index];
        item.selected = item.tab == _tabList.selectedTab;
        [item updateTitle];
    }
    [self layoutTabs];
    if (_revealedIdentifier != _tabList.selectedTab.identifier)
        [self revealSelectedTab];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGFloat previousWidth = _scrollView.bounds.size.width;
    [self layoutTabs];
    if (previousWidth != _scrollView.bounds.size.width)
        [self revealSelectedTab];
}

- (void)layoutTabs
{
    const CGSize size = self.bounds.size;
    const NSUInteger count = [_items count];
    const CGFloat available = MAX(0, size.width - kNewTabButtonWidth);
    const CGFloat shared = count ? floorf(available / count) - kTabSpacing : 0;
    const CGFloat tabWidth = MAX(kMinimumTabWidth, MIN(kMaximumTabWidth, shared));
    const CGFloat contentWidth = count * (tabWidth + kTabSpacing);
    const CGFloat visibleWidth = MIN(available, contentWidth);
    _scrollView.frame = CGRectMake(0, 0, visibleWidth, size.height);
    _scrollView.contentSize = CGSizeMake(contentWidth, size.height);
    _newTabButton.frame = CGRectMake(visibleWidth, kTabTopInset, kNewTabButtonWidth, size.height - kTabTopInset);
    CGFloat x = kTabSpacing;
    for (MHTabStripItem* item in _items) {
        item.frame = CGRectMake(x, kTabTopInset, tabWidth, size.height - kTabTopInset + kTabCornerRadius);
        x += tabWidth + kTabSpacing;
    }
}

- (void)revealSelectedTab
{
    for (MHTabStripItem* item in _items) {
        if (!item.selected)
            continue;
        _revealedIdentifier = item.tab.identifier;
        const CGRect frame = item.frame;
        [_scrollView scrollRectToVisible:CGRectMake(frame.origin.x - kTabSpacing, 0, frame.size.width + kTabSpacing, 1) animated:NO];
        return;
    }
}

- (void)selectItem:(MHTabStripItem*)item
{
    if (item.tab != _tabList.selectedTab)
        [_delegate tabStrip:self didSelectTab:item.tab];
}

- (void)closeItem:(UIButton*)button
{
    MHTabStripItem* item = (MHTabStripItem*)button.superview;
    [_delegate tabStrip:self didCloseTab:[[item.tab retain] autorelease]];
}

- (void)requestNewTab
{
    [_delegate tabStripDidRequestNewTab:self];
}

@end
