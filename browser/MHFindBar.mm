#import "MHFindBar.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kPillHeight = 36;
constexpr CGFloat kPillTextInset = 14;
constexpr CGFloat kSideInset = 8;
constexpr CGFloat kArrowWidth = 36;
constexpr CGFloat kDoneWidth = 48;
constexpr CGFloat kCountSpacing = 6;
constexpr CGFloat kFontSize = 16;
constexpr CGFloat kCountFontSize = 13;
constexpr NSTimeInterval kTypingDelay = 0.2;

}

@interface MHFindBar ()

- (UIButton*)arrowButtonWithGlyph:(UIImage* (*)(UIColor*))glyph label:(NSString*)label action:(SEL)action;
- (void)textChanged;
- (void)request:(BOOL)forward;
- (void)findPrevious;
- (void)findNext;
- (void)finish;

@end

@implementation MHFindBar

@synthesize delegate = _delegate;

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    _pill = [[UIView alloc] initWithFrame:CGRectZero];
    _pill.backgroundColor = barColor();
    roundCorners(_pill.layer, kPillHeight / 2);
    [self addSubview:_pill];
    _field = [[UITextField alloc] initWithFrame:CGRectZero];
    _field.delegate = self;
    _field.textColor = textColor();
    _field.font = [UIFont systemFontOfSize:kFontSize];
    _field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    _field.autocorrectionType = UITextAutocorrectionTypeNo;
    _field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _field.keyboardAppearance = keyboardAppearance();
    useNeutralInputColors(_field);
    _field.accessibilityLabel = NSLocalizedString(@"Find on page", nil);
    [_field addTarget:self action:@selector(textChanged) forControlEvents:UIControlEventEditingChanged];
    [self addSubview:_field];
    _countLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _countLabel.backgroundColor = [UIColor clearColor];
    _countLabel.textColor = secondaryTextColor();
    _countLabel.textAlignment = NSTextAlignmentRight;
    _countLabel.font = [UIFont systemFontOfSize:kCountFontSize];
    [self addSubview:_countLabel];
    _previousButton = [[self arrowButtonWithGlyph:&upGlyph label:NSLocalizedString(@"Previous match", nil) action:@selector(findPrevious)] retain];
    _nextButton = [[self arrowButtonWithGlyph:&downGlyph label:NSLocalizedString(@"Next match", nil) action:@selector(findNext)] retain];
    _doneButton = [dismissButton(self, @selector(finish)) retain];
    [self addSubview:_doneButton];
    [self clearCount];
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    _field.delegate = nil;
    [_pill release];
    [_field release];
    [_countLabel release];
    [_previousButton release];
    [_nextButton release];
    [_doneButton release];
    [super dealloc];
}

- (UIButton*)arrowButtonWithGlyph:(UIImage* (*)(UIColor*))glyph label:(NSString*)label action:(SEL)action
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setImage:glyph(textColor()) forState:UIControlStateNormal];
    [button setImage:glyph(secondaryTextColor()) forState:UIControlStateHighlighted];
    [button setImage:glyph(disabledColor()) forState:UIControlStateDisabled];
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:button];
    return button;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGRect pill = CGRectMake(kSideInset, floorf((size.height - kPillHeight) / 2), size.width - kSideInset - kArrowWidth * 2 - kDoneWidth, kPillHeight);
    _pill.frame = pill;
    const CGFloat countWidth = ceilf([_countLabel sizeThatFits:CGSizeZero].width);
    _countLabel.frame = CGRectMake(CGRectGetMaxX(pill) - kPillTextInset - countWidth, pill.origin.y, countWidth, kPillHeight);
    _field.frame = CGRectMake(pill.origin.x + kPillTextInset, pill.origin.y, pill.size.width - kPillTextInset * 2 - countWidth - (countWidth ? kCountSpacing : 0), kPillHeight);
    _previousButton.frame = CGRectMake(CGRectGetMaxX(pill), 0, kArrowWidth, size.height);
    _nextButton.frame = CGRectMake(CGRectGetMaxX(pill) + kArrowWidth, 0, kArrowWidth, size.height);
    _doneButton.frame = CGRectMake(size.width - kDoneWidth, 0, kDoneWidth, size.height);
}

- (void)beginEditing
{
    [_field becomeFirstResponder];
}

- (void)showMatch:(NSUInteger)index ofCount:(NSUInteger)count
{
    _countLabel.text = [NSString stringWithFormat:@"%lu/%lu", static_cast<unsigned long>(index), static_cast<unsigned long>(count)];
    _previousButton.enabled = count > 1;
    _nextButton.enabled = count > 1;
    [self setNeedsLayout];
}

- (void)clearCount
{
    _countLabel.text = nil;
    _previousButton.enabled = NO;
    _nextButton.enabled = NO;
    [self setNeedsLayout];
}

- (void)textChanged
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self performSelector:@selector(findAgain) withObject:nil afterDelay:kTypingDelay];
}

- (void)findAgain
{
    [self request:YES];
}

- (void)request:(BOOL)forward
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    if ([_field.text length]) {
        [_delegate findBar:self didRequestText:_field.text forward:forward];
        return;
    }
    [self clearCount];
    [_delegate findBarDidClearText:self];
}

- (void)findPrevious
{
    [self request:NO];
}

- (void)findNext
{
    [self request:YES];
}

- (BOOL)textFieldShouldReturn:(UITextField*)field
{
    [self request:YES];
    [field resignFirstResponder];
    return NO;
}

- (void)finish
{
    [_delegate findBarDidFinish:self];
}

@end
