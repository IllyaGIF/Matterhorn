#import "MHTabsPanel.h"

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kBarHeight = 44;
constexpr CGFloat kTextButtonWidth = 128;
constexpr CGFloat kNewTabButtonWidth = 64;
constexpr CGFloat kSideInset = 16;
constexpr CGFloat kDoneButtonWidth = 48;
constexpr CGFloat kFontSize = 16;

}

@interface MHTabsPanel ()

- (UIButton*)textButtonWithTitle:(NSString*)title font:(UIFont*)font action:(SEL)action;
- (void)requestNewTab;
- (void)requestClosingAllTabs;
- (void)finish;

@end

@implementation MHTabsPanel

@synthesize topInset = _topInset;

- (id)initWithTabList:(MHTabList*)tabList delegate:(id<MHTabsPanelDelegate>)delegate
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _delegate = delegate;
    self.backgroundColor = baseColor();
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _overview = [[MHTabOverviewView alloc] initWithFrame:CGRectZero tabList:tabList];
    _overview.overviewDelegate = delegate;
    [self addSubview:_overview];
    _bar = [[UIView alloc] initWithFrame:CGRectZero];
    _bar.backgroundColor = barColor();
    [self addSubview:_bar];
    _closeAllButton = [[self textButtonWithTitle:NSLocalizedString(@"Close all", nil) font:[UIFont systemFontOfSize:kFontSize] action:@selector(requestClosingAllTabs)] retain];
    _doneButton = [dismissButton(self, @selector(finish)) retain];
    [_bar addSubview:_doneButton];
    _closeAllButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    _newTabButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_newTabButton setImage:addGlyph(textColor()) forState:UIControlStateNormal];
    [_newTabButton setImage:addGlyph(secondaryTextColor()) forState:UIControlStateHighlighted];
    _newTabButton.accessibilityLabel = NSLocalizedString(@"New tab", nil);
    [_newTabButton addTarget:self action:@selector(requestNewTab) forControlEvents:UIControlEventTouchUpInside];
    [_bar addSubview:_newTabButton];
    [self reloadTabs];
    return self;
}

- (void)dealloc
{
    [_overview release];
    [_bar release];
    [_closeAllButton release];
    [_newTabButton release];
    [_doneButton release];
    [super dealloc];
}

- (UIButton*)textButtonWithTitle:(NSString*)title font:(UIFont*)font action:(SEL)action
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.titleLabel.font = font;
    button.contentEdgeInsets = UIEdgeInsetsMake(0, kSideInset, 0, kSideInset);
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:textColor() forState:UIControlStateNormal];
    [button setTitleColor:secondaryTextColor() forState:UIControlStateHighlighted];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [_bar addSubview:button];
    return button;
}

- (void)setTopInset:(CGFloat)topInset
{
    _topInset = topInset;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    _overview.frame = CGRectMake(0, _topInset, size.width, MAX(0, size.height - _topInset - kBarHeight));
    _bar.frame = CGRectMake(0, size.height - kBarHeight, size.width, kBarHeight);
    _closeAllButton.frame = CGRectMake(0, 0, kTextButtonWidth, kBarHeight);
    _newTabButton.frame = CGRectMake(floorf((size.width - kNewTabButtonWidth) / 2), 0, kNewTabButtonWidth, kBarHeight);
    _doneButton.frame = CGRectMake(size.width - kDoneButtonWidth, 0, kDoneButtonWidth, kBarHeight);
}

- (void)reloadTabs
{
    [_overview reloadTabs];
}

- (void)revealSelectedTab
{
    [self layoutIfNeeded];
    [_overview revealSelectedTab];
}

- (void)requestNewTab
{
    [_delegate tabsPanelDidRequestNewTab:self];
}

- (void)requestClosingAllTabs
{
    [_delegate tabsPanelDidRequestClosingAllTabs:self];
}

- (void)finish
{
    [_delegate tabsPanelDidFinish:self];
}

@end
