#import "MHDialogView.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"
#import "MHLoadingLine.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kPanelWidth = 284;
constexpr CGFloat kCornerRadius = 12;
constexpr CGFloat kTextInset = 18;
constexpr CGFloat kTextSpacing = 8;
constexpr CGFloat kButtonHeight = 46;
constexpr CGFloat kFieldHeight = 36;
constexpr CGFloat kFieldTextInset = 10;
constexpr CGFloat kFieldCornerRadius = 6;
constexpr CGFloat kTrackHeight = 3;
constexpr CGFloat kScreenMargin = 24;
constexpr CGFloat kTitleFontSize = 17;
constexpr CGFloat kMessageFontSize = 14;
constexpr CGFloat kShadeAlpha = 0.6f;
constexpr NSTimeInterval kAnimationDuration = 0.2;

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

UIView* createSeparator()
{
    UIView* separator = [[UIView alloc] initWithFrame:CGRectZero];
    separator.backgroundColor = disabledColor();
    return separator;
}

}

@interface MHDialogView ()

- (UIButton*)buttonWithTitle:(NSString*)title font:(UIFont*)font action:(SEL)action;
- (void)createTrack;
- (void)accept;
- (void)cancel;

@end

@implementation MHDialogView

@synthesize delegate = _delegate;
@synthesize keyboardTop = _keyboardTop;

- (id)initWithTitle:(NSString*)title message:(NSString*)message cancelTitle:(NSString*)cancelTitle acceptTitle:(NSString*)acceptTitle input:(NSString*)input
{
    self = [super initWithFrame:CGRectZero];
    if (!self)
        return nil;
    _keyboardTop = CGFLOAT_MAX;
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:kShadeAlpha];
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    if ([self respondsToSelector:@selector(setAccessibilityViewIsModal:)])
        self.accessibilityViewIsModal = YES;
    _panel = [[UIView alloc] initWithFrame:CGRectZero];
    _panel.backgroundColor = raisedColor();
    roundCorners(_panel.layer, kCornerRadius);
    _panel.clipsToBounds = YES;
    [self addSubview:_panel];
    _textView = [[UIScrollView alloc] initWithFrame:CGRectZero];
    _textView.indicatorStyle = indicatorStyle();
    _textView.scrollsToTop = NO;
    [_panel addSubview:_textView];
    _titleLabel = createLabel(title, [UIFont boldSystemFontOfSize:kTitleFontSize], textColor());
    [_textView addSubview:_titleLabel];
    _messageLabel = createLabel(message, [UIFont systemFontOfSize:kMessageFontSize], textColor());
    [_textView addSubview:_messageLabel];
    if (input) {
        _fieldBackground = [[UIView alloc] initWithFrame:CGRectZero];
        _fieldBackground.backgroundColor = barColor();
        roundCorners(_fieldBackground.layer, kFieldCornerRadius);
        [_panel addSubview:_fieldBackground];
        _field = [[UITextField alloc] initWithFrame:CGRectZero];
        _field.delegate = self;
        _field.font = [UIFont systemFontOfSize:kMessageFontSize];
        _field.textColor = textColor();
        _field.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
        _field.keyboardAppearance = keyboardAppearance();
        _field.text = input;
        useNeutralInputColors(_field);
        [_panel addSubview:_field];
    }
    _buttonSeparator = createSeparator();
    [_panel addSubview:_buttonSeparator];
    if (cancelTitle) {
        _cancelButton = [[self buttonWithTitle:cancelTitle font:[UIFont systemFontOfSize:kTitleFontSize] action:@selector(cancel)] retain];
    }
    if (cancelTitle && acceptTitle) {
        _middleSeparator = createSeparator();
        [_panel addSubview:_middleSeparator];
    }
    if (acceptTitle)
        _acceptButton = [[self buttonWithTitle:acceptTitle font:[UIFont boldSystemFontOfSize:kTitleFontSize] action:@selector(accept)] retain];
    return self;
}

- (void)dealloc
{
    _field.delegate = nil;
    [_panel release];
    [_textView release];
    [_titleLabel release];
    [_messageLabel release];
    [_fieldBackground release];
    [_field release];
    [_buttonSeparator release];
    [_middleSeparator release];
    [_cancelButton release];
    [_acceptButton release];
    [_track release];
    [_trackFill release];
    [_activityLine release];
    [super dealloc];
}

- (UIButton*)buttonWithTitle:(NSString*)title font:(UIFont*)font action:(SEL)action
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.titleLabel.font = font;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:textColor() forState:UIControlStateNormal];
    [button setTitleColor:secondaryTextColor() forState:UIControlStateHighlighted];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [_panel addSubview:button];
    return button;
}

- (void)setKeyboardTop:(CGFloat)keyboardTop
{
    _keyboardTop = keyboardTop;
    [self setNeedsLayout];
}

- (void)setMessage:(NSString*)message
{
    if ([message isEqualToString:_messageLabel.text])
        return;
    _messageLabel.text = message;
    [self setNeedsLayout];
}

- (void)createTrack
{
    if (_track)
        return;
    _track = [[UIView alloc] initWithFrame:CGRectZero];
    _track.backgroundColor = disabledColor();
    _track.clipsToBounds = YES;
    [_panel addSubview:_track];
    _trackFill = [[UIView alloc] initWithFrame:CGRectZero];
    _trackFill.backgroundColor = textColor();
    [_track addSubview:_trackFill];
    _activityLine = [[MHLoadingLine alloc] initWithFrame:CGRectZero];
    [_track addSubview:_activityLine];
    [self setNeedsLayout];
}

- (void)showProgress:(CGFloat)progress
{
    [self createTrack];
    _progress = MAX(0, MIN(1, progress));
    [_activityLine setRunning:NO];
    [self setNeedsLayout];
}

- (void)showActivity
{
    [self createTrack];
    _progress = 0;
    [_activityLine setRunning:YES];
    [self setNeedsLayout];
}

- (void)removeButtons
{
    [_buttonSeparator removeFromSuperview];
    [_middleSeparator removeFromSuperview];
    [_cancelButton removeFromSuperview];
    [_acceptButton removeFromSuperview];
    [_cancelButton release];
    _cancelButton = nil;
    [_acceptButton release];
    _acceptButton = nil;
    [self setNeedsLayout];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = CGSizeMake(self.bounds.size.width, MIN(self.bounds.size.height, _keyboardTop));
    const CGFloat width = MIN(kPanelWidth, size.width - kScreenMargin);
    const CGSize available = CGSizeMake(width - kTextInset * 2, CGFLOAT_MAX);
    const CGFloat titleHeight = [_titleLabel.text length] ? ceilf([_titleLabel sizeThatFits:available].height) : 0;
    const CGFloat messageHeight = [_messageLabel.text length] ? ceilf([_messageLabel sizeThatFits:available].height) : 0;
    const CGFloat spacing = titleHeight && messageHeight ? kTextSpacing : 0;
    const CGFloat textHeight = kTextInset * 2 + titleHeight + spacing + messageHeight;
    const CGFloat fieldSpace = _field ? kFieldHeight + kTextInset : _track ? kTrackHeight + kTextInset : 0;
    const CGFloat buttonHeight = _cancelButton || _acceptButton ? kButtonHeight : 0;
    const CGFloat shownTextHeight = MIN(textHeight, MAX(0, size.height - kScreenMargin - fieldSpace - buttonHeight));
    const CGFloat height = shownTextHeight + fieldSpace + buttonHeight;
    _panel.frame = CGRectMake(floorf((size.width - width) / 2), floorf((size.height - height) / 2), width, height);
    _textView.frame = CGRectMake(0, 0, width, shownTextHeight);
    _textView.contentSize = CGSizeMake(width, textHeight);
    _titleLabel.frame = CGRectMake(kTextInset, kTextInset, available.width, titleHeight);
    _messageLabel.frame = CGRectMake(kTextInset, kTextInset + titleHeight + spacing, available.width, messageHeight);
    _fieldBackground.frame = CGRectMake(kTextInset, shownTextHeight, available.width, kFieldHeight);
    _field.frame = CGRectInset(_fieldBackground.frame, kFieldTextInset, 0);
    const CGFloat line = 1 / [UIScreen mainScreen].scale;
    const CGFloat buttonsTop = height - buttonHeight;
    const CGFloat middle = !_cancelButton ? 0 : _acceptButton ? floorf(width / 2) : width;
    _track.frame = CGRectMake(kTextInset, shownTextHeight, available.width, kTrackHeight);
    _trackFill.frame = CGRectMake(0, 0, floorf(available.width * _progress), kTrackHeight);
    _activityLine.frame = _track.bounds;
    _buttonSeparator.frame = CGRectMake(0, buttonsTop, width, line);
    _middleSeparator.frame = CGRectMake(middle, buttonsTop, line, kButtonHeight);
    _cancelButton.frame = CGRectMake(0, buttonsTop, middle, kButtonHeight);
    _acceptButton.frame = CGRectMake(middle, buttonsTop, width - middle, kButtonHeight);
}

- (void)presentInView:(UIView*)view
{
    self.frame = view.bounds;
    [view addSubview:self];
    [self layoutIfNeeded];
    self.alpha = 0;
    [UIView animateWithDuration:kAnimationDuration delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self.alpha = 1; } completion:nil];
    [_field becomeFirstResponder];
}

- (NSString*)input
{
    return _field.text;
}

- (void)accept
{
    [self finishAccepted:YES];
}

- (void)cancel
{
    [self finishAccepted:NO];
}

- (BOOL)textFieldShouldReturn:(UITextField*)field
{
    [self accept];
    return NO;
}

- (void)finishAccepted:(BOOL)accepted
{
    if (!self.userInteractionEnabled)
        return;
    self.userInteractionEnabled = NO;
    [self endEditing:YES];
    [UIView animateWithDuration:kAnimationDuration animations:^{ self.alpha = 0; } completion:^(BOOL finished) { [self removeFromSuperview]; }];
    [_delegate dialogView:self didFinishAccepted:accepted];
}

@end
