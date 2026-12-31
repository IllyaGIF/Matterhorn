#import "MHWelcomeView.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHContentBlocker.h"
#import "MHSearchEngine.h"
#import "MHSwitchView.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kContentWidth = 360;
constexpr CGFloat kSideInset = 20;
constexpr CGFloat kTitleHeight = 34;
constexpr CGFloat kTitleFontSize = 28;
constexpr CGFloat kSummaryFontSize = 15;
constexpr CGFloat kCaptionFontSize = 14;
constexpr CGFloat kCaptionHeight = 24;
constexpr CGFloat kFontSize = 16;
constexpr CGFloat kRowHeight = 44;
constexpr CGFloat kCornerRadius = 10;
constexpr CGFloat kSmallSpacing = 8;
constexpr CGFloat kLargeSpacing = 20;
constexpr CGFloat kRowInset = 12;
constexpr CGFloat kHeadingShare = 0.4f;
constexpr CGFloat kVerticalPosition = 0.45f;
constexpr NSUInteger kColumns = 2;
NSString* const kPendingKey = @"MatterhornWelcomePending";
NSString* const kPreferencePrefix = @"Matterhorn";

UILabel* createLabel(NSString* text, UIFont* font, UIColor* color)
{
    UILabel* label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.backgroundColor = [UIColor clearColor];
    label.textColor = color;
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;
    label.font = font;
    label.text = text;
    return label;
}

UIButton* createButton(NSString* title, UIFont* font)
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.titleLabel.font = font;
    button.layer.cornerRadius = kCornerRadius;
    [button setTitle:title forState:UIControlStateNormal];
    return button;
}

void paintButton(UIButton* button, BOOL highlighted)
{
    button.backgroundColor = highlighted ? textColor() : raisedColor();
    [button setTitleColor:highlighted ? baseColor() : textColor() forState:UIControlStateNormal];
    [button setTitleColor:highlighted ? disabledColor() : secondaryTextColor() forState:UIControlStateHighlighted];
}

}

@interface MHWelcomeView ()

- (void)chooseEngine:(UIButton*)button;
- (void)toggleBlocking;
- (void)showChoices;
- (CGFloat)controlsHeight;
- (void)layoutHeadingAtX:(CGFloat)x y:(CGFloat)y width:(CGFloat)width summaryHeight:(CGFloat)summaryHeight;
- (void)layoutControlsAtX:(CGFloat)x y:(CGFloat)y width:(CGFloat)width;

@end

@implementation MHWelcomeView

@synthesize topInset = _topInset;

+ (BOOL)isNeeded
{
    NSUserDefaults* preferences = [NSUserDefaults standardUserDefaults];
    if ([preferences boolForKey:kPendingKey])
        return YES;
    NSString* library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) objectAtIndex:0];
    if ([[NSFileManager defaultManager] fileExistsAtPath:[library stringByAppendingPathComponent:@"Matterhorn"]])
        return NO;
    for (NSString* name in [preferences persistentDomainForName:[[NSBundle mainBundle] bundleIdentifier]]) {
        if ([name hasPrefix:kPreferencePrefix])
            return NO;
    }
    [preferences setBool:YES forKey:kPendingKey];
    [preferences synchronize];
    return YES;
}

+ (void)finish
{
    NSUserDefaults* preferences = [NSUserDefaults standardUserDefaults];
    [preferences removeObjectForKey:kPendingKey];
    [preferences synchronize];
}

- (id)initWithContentBlocker:(MHContentBlocker*)contentBlocker target:(id)target startAction:(SEL)startAction
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if ([self respondsToSelector:@selector(setAccessibilityViewIsModal:)])
        self.accessibilityViewIsModal = YES;
    _contentBlocker = [contentBlocker retain];
    _mountain = [[UIImageView alloc] initWithImage:mountainImage()];
    [self addSubview:_mountain];
    _titleLabel = createLabel(@"Matterhorn", lightFont(kTitleFontSize), textColor());
    [self addSubview:_titleLabel];
    _summaryLabel = createLabel(NSLocalizedString(@"A browser for older iPhones and iPads", nil), [UIFont systemFontOfSize:kSummaryFontSize], secondaryTextColor());
    [self addSubview:_summaryLabel];
    _searchLabel = createLabel(NSLocalizedString(@"Search engine", nil), [UIFont systemFontOfSize:kCaptionFontSize], secondaryTextColor());
    _searchLabel.textAlignment = NSTextAlignmentLeft;
    [self addSubview:_searchLabel];
    _engineButtons = [[NSMutableArray alloc] init];
    for (MHSearchEngine* engine in [MHSearchEngine availableEngines]) {
        UIButton* button = createButton(engine.name, [UIFont systemFontOfSize:kFontSize]);
        [button addTarget:self action:@selector(chooseEngine:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:button];
        [_engineButtons addObject:button];
    }
    if (_contentBlocker) {
        _blockingButton = [createButton(NSLocalizedString(@"Block ads", nil), [UIFont systemFontOfSize:kFontSize]) retain];
        _blockingButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        _blockingButton.titleLabel.adjustsFontSizeToFitWidth = YES;
        paintButton(_blockingButton, NO);
        [_blockingButton addTarget:self action:@selector(toggleBlocking) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_blockingButton];
        _blockingSwitch = [[MHSwitchView alloc] initWithFrame:CGRectZero];
        [_blockingButton addSubview:_blockingSwitch];
        _blockingButton.contentEdgeInsets = UIEdgeInsetsMake(0, kRowInset, 0, kRowInset + kSmallSpacing + _blockingSwitch.frame.size.width);
    }
    _startButton = [createButton(NSLocalizedString(@"Start", nil), [UIFont boldSystemFontOfSize:kFontSize]) retain];
    paintButton(_startButton, YES);
    [_startButton addTarget:target action:startAction forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_startButton];
    [self showChoices];
    return self;
}

- (void)dealloc
{
    [_contentBlocker release];
    [_mountain release];
    [_titleLabel release];
    [_summaryLabel release];
    [_searchLabel release];
    [_engineButtons release];
    [_blockingButton release];
    [_blockingSwitch release];
    [_startButton release];
    [super dealloc];
}

- (void)setTopInset:(CGFloat)topInset
{
    if (_topInset == topInset)
        return;
    _topInset = topInset;
    [self setNeedsLayout];
}

- (void)chooseEngine:(UIButton*)button
{
    [MHSearchEngine selectEngine:[[MHSearchEngine availableEngines] objectAtIndex:[_engineButtons indexOfObjectIdenticalTo:button]]];
    [self showChoices];
}

- (void)toggleBlocking
{
    _contentBlocker.enabled = !_contentBlocker.enabled;
    [self showChoices];
}

- (void)showChoices
{
    const NSUInteger selected = [[MHSearchEngine availableEngines] indexOfObjectIdenticalTo:[MHSearchEngine selectedEngine]];
    for (NSUInteger index = 0; index < [_engineButtons count]; ++index) {
        UIButton* button = [_engineButtons objectAtIndex:index];
        paintButton(button, index == selected);
        button.accessibilityTraits = UIAccessibilityTraitButton | (index == selected ? UIAccessibilityTraitSelected : 0);
    }
    [_blockingSwitch setOn:_contentBlocker.enabled animated:self.window != nil];
    _blockingButton.accessibilityValue = _contentBlocker.enabled ? NSLocalizedString(@"On", nil) : NSLocalizedString(@"Off", nil);
}

- (CGFloat)controlsHeight
{
    const NSUInteger rows = ([_engineButtons count] + kColumns - 1) / kColumns;
    const CGFloat blocking = _blockingButton ? kLargeSpacing + kRowHeight : 0;
    return kCaptionHeight + rows * kRowHeight + (rows - 1) * kSmallSpacing + blocking + kLargeSpacing + kRowHeight;
}

- (void)layoutHeadingAtX:(CGFloat)x y:(CGFloat)y width:(CGFloat)width summaryHeight:(CGFloat)summaryHeight
{
    const CGSize mountain = _mountain.image.size;
    _mountain.frame = CGRectMake(floorf(x + (width - mountain.width) / 2), y, mountain.width, mountain.height);
    y += mountain.height + kSmallSpacing;
    _titleLabel.frame = CGRectMake(x, y, width, kTitleHeight);
    _summaryLabel.frame = CGRectMake(x, y + kTitleHeight, width, summaryHeight);
}

- (void)layoutControlsAtX:(CGFloat)x y:(CGFloat)y width:(CGFloat)width
{
    _searchLabel.frame = CGRectMake(x, y, width, kCaptionHeight);
    y += kCaptionHeight;
    const CGFloat column = floorf((width - (kColumns - 1) * kSmallSpacing) / kColumns);
    for (NSUInteger index = 0; index < [_engineButtons count]; ++index)
        [[_engineButtons objectAtIndex:index] setFrame:CGRectMake(x + (index % kColumns) * (column + kSmallSpacing), y + (index / kColumns) * (kRowHeight + kSmallSpacing), column, kRowHeight)];
    y = CGRectGetMaxY([[_engineButtons lastObject] frame]) + kLargeSpacing;
    if (_blockingButton) {
        const CGSize image = _blockingSwitch.frame.size;
        _blockingButton.frame = CGRectMake(x, y, width, kRowHeight);
        _blockingSwitch.frame = CGRectMake(width - image.width - kRowInset, floorf((kRowHeight - image.height) / 2), image.width, image.height);
        y += kRowHeight + kLargeSpacing;
    }
    _startButton.frame = CGRectMake(x, y, width, kRowHeight);
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = CGSizeMake(self.bounds.size.width, self.bounds.size.height - _topInset);
    const CGFloat width = MIN(kContentWidth, size.width - kSideInset * 2);
    const CGFloat controls = [self controlsHeight];
    const CGFloat heading = _mountain.image.size.height + kSmallSpacing + kTitleHeight;
    const CGFloat summary = ceilf([_summaryLabel sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    const CGFloat total = heading + summary + kLargeSpacing + controls;
    if (total + kSmallSpacing * 2 <= size.height) {
        const CGFloat x = floorf((size.width - width) / 2);
        const CGFloat y = _topInset + floorf((size.height - total) * kVerticalPosition);
        [self layoutHeadingAtX:x y:y width:width summaryHeight:summary];
        [self layoutControlsAtX:x y:y + heading + summary + kLargeSpacing width:width];
        return;
    }
    const CGFloat headingWidth = floorf((size.width - kSideInset * 3) * kHeadingShare);
    const CGFloat controlsX = kSideInset * 2 + headingWidth;
    const CGFloat narrowSummary = ceilf([_summaryLabel sizeThatFits:CGSizeMake(headingWidth, CGFLOAT_MAX)].height);
    [self layoutHeadingAtX:kSideInset y:_topInset + floorf((size.height - heading - narrowSummary) / 2) width:headingWidth summaryHeight:narrowSummary];
    [self layoutControlsAtX:controlsX y:_topInset + floorf((size.height - controls) / 2) width:size.width - controlsX - kSideInset];
}

@end
