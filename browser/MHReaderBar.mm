#import "MHReaderBar.h"

#import "MHAppearance.h"

using namespace mh::browser;
using mh::page::ReaderStyle;

namespace {

constexpr CGFloat kButtonWidth = 44;
constexpr CGFloat kDoneWidth = 48;
constexpr CGFloat kTitleFontSize = 14;
constexpr CGFloat kSmallestTitleFontSize = 11;
constexpr CGFloat kTextInset = 14;
constexpr CGFloat kFontSize = 16;
constexpr CGFloat kSmallerFontSize = 15;
constexpr CGFloat kLargerFontSize = 23;
NSString* const kTextStepKey = @"MatterhornReaderTextStep";
NSString* const kDarkKey = @"MatterhornReaderDark";

}

@interface MHReaderBar ()

- (UIButton*)buttonWithTitle:(NSString*)title fontSize:(CGFloat)fontSize label:(NSString*)label action:(SEL)action;
- (void)changeStyle:(ReaderStyle)style;
- (void)showStyle;
- (void)makeSmaller;
- (void)makeLarger;
- (void)switchTheme;
- (void)finish;

@end

@implementation MHReaderBar

@synthesize delegate = _delegate;

+ (ReaderStyle)savedStyle
{
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    ReaderStyle style;
    const NSInteger step = [defaults integerForKey:kTextStepKey];
    style.textStep = static_cast<mh::i32>(MAX(-ReaderStyle::kLargestStep, MIN(ReaderStyle::kLargestStep, step)));
    style.dark = [defaults boolForKey:kDarkKey];
    return style;
}

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _titleLabel.backgroundColor = [UIColor clearColor];
    _titleLabel.textColor = secondaryTextColor();
    _titleLabel.font = [UIFont systemFontOfSize:kTitleFontSize];
    _titleLabel.adjustsFontSizeToFitWidth = YES;
    _titleLabel.minimumFontSize = kSmallestTitleFontSize;
    _titleLabel.text = NSLocalizedString(@"Reader view", nil);
    [self addSubview:_titleLabel];
    _smallerButton = [[self buttonWithTitle:@"A" fontSize:kSmallerFontSize label:NSLocalizedString(@"Smaller text", nil) action:@selector(makeSmaller)] retain];
    _largerButton = [[self buttonWithTitle:@"A" fontSize:kLargerFontSize label:NSLocalizedString(@"Larger text", nil) action:@selector(makeLarger)] retain];
    _themeButton = [[self buttonWithTitle:nil fontSize:kFontSize label:nil action:@selector(switchTheme)] retain];
    [_themeButton setImage:contrastGlyph(textColor()) forState:UIControlStateNormal];
    [_themeButton setImage:contrastGlyph(secondaryTextColor()) forState:UIControlStateHighlighted];
    _doneButton = [dismissButton(self, @selector(finish)) retain];
    [self addSubview:_doneButton];
    _style = [MHReaderBar savedStyle];
    [self showStyle];
    return self;
}

- (void)dealloc
{
    [_titleLabel release];
    [_smallerButton release];
    [_largerButton release];
    [_themeButton release];
    [_doneButton release];
    [super dealloc];
}

- (UIButton*)buttonWithTitle:(NSString*)title fontSize:(CGFloat)fontSize label:(NSString*)label action:(SEL)action
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.titleLabel.font = [UIFont systemFontOfSize:fontSize];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:textColor() forState:UIControlStateNormal];
    [button setTitleColor:secondaryTextColor() forState:UIControlStateHighlighted];
    [button setTitleColor:disabledColor() forState:UIControlStateDisabled];
    if (label)
        button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:button];
    return button;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGFloat buttons = size.width - kDoneWidth - kButtonWidth * 3;
    _titleLabel.frame = CGRectMake(kTextInset, 0, MAX(0, buttons - kTextInset), size.height);
    _smallerButton.frame = CGRectMake(buttons, 0, kButtonWidth, size.height);
    _largerButton.frame = CGRectMake(buttons + kButtonWidth, 0, kButtonWidth, size.height);
    _themeButton.frame = CGRectMake(buttons + kButtonWidth * 2, 0, kButtonWidth, size.height);
    _doneButton.frame = CGRectMake(size.width - kDoneWidth, 0, kDoneWidth, size.height);
}

- (void)showStyle
{
    _smallerButton.enabled = _style.textStep > -ReaderStyle::kLargestStep;
    _largerButton.enabled = _style.textStep < ReaderStyle::kLargestStep;
    _themeButton.accessibilityLabel = _style.dark ? NSLocalizedString(@"Light view", nil) : NSLocalizedString(@"Dark view", nil);
}

- (void)changeStyle:(ReaderStyle)style
{
    _style = style;
    NSUserDefaults* defaults = [NSUserDefaults standardUserDefaults];
    [defaults setInteger:style.textStep forKey:kTextStepKey];
    [defaults setBool:style.dark forKey:kDarkKey];
    [self showStyle];
    [_delegate readerBar:self didChooseStyle:style];
}

- (void)makeSmaller
{
    ReaderStyle style = _style;
    --style.textStep;
    [self changeStyle:style];
}

- (void)makeLarger
{
    ReaderStyle style = _style;
    ++style.textStep;
    [self changeStyle:style];
}

- (void)switchTheme
{
    ReaderStyle style = _style;
    style.dark = !style.dark;
    [self changeStyle:style];
}

- (void)finish
{
    [_delegate readerBarDidFinish:self];
}

@end
