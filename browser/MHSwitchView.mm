#import "MHSwitchView.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kWidth = 46;
constexpr CGFloat kHeight = 26;
constexpr CGFloat kKnobInset = 4;
constexpr CGFloat kKnobSize = kHeight - kKnobInset * 2;
constexpr CGFloat kOutlineWidth = 1.5f;
constexpr NSTimeInterval kMotionDuration = 0.2;

}

@interface MHSwitchView ()

- (void)showState;

@end

@implementation MHSwitchView

@synthesize on = _on;

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:CGRectMake(frame.origin.x, frame.origin.y, kWidth, kHeight)];
    if (!self)
        return nil;
    self.userInteractionEnabled = NO;
    self.layer.cornerRadius = kHeight / 2;
    self.layer.borderWidth = kOutlineWidth;
    _knob = [[UIView alloc] initWithFrame:CGRectMake(kKnobInset, kKnobInset, kKnobSize, kKnobSize)];
    _knob.layer.cornerRadius = kKnobSize / 2;
    [self addSubview:_knob];
    [self showState];
    return self;
}

- (void)dealloc
{
    [_knob release];
    [super dealloc];
}

- (void)showState
{
    self.backgroundColor = _on ? textColor() : [textColor() colorWithAlphaComponent:0];
    self.layer.borderColor = (_on ? textColor() : secondaryTextColor()).CGColor;
    _knob.backgroundColor = _on ? baseColor() : secondaryTextColor();
    _knob.frame = CGRectMake(_on ? kWidth - kKnobInset - kKnobSize : kKnobInset, kKnobInset, kKnobSize, kKnobSize);
}

- (void)setOn:(BOOL)on
{
    [self setOn:on animated:NO];
}

- (void)setOn:(BOOL)on animated:(BOOL)animated
{
    if (_on == on)
        return;
    _on = on;
    if (!animated) {
        [self showState];
        return;
    }
    [UIView animateWithDuration:kMotionDuration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{ [self showState]; } completion:nil];
}

@end
