#import "MHEdgeArrowView.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kSize = 48;
constexpr CGFloat kSideInset = 12;
constexpr CGFloat kReadyDistance = 80;
constexpr NSTimeInterval kHideDuration = 0.2;

}

@interface MHEdgeArrowView ()

- (void)moveToShare:(CGFloat)share height:(CGFloat)height;
- (void)applyReady:(BOOL)ready;

@end

@implementation MHEdgeArrowView

@synthesize ready = _ready;

- (id)initFromLeft:(BOOL)fromLeft
{
    self = [super initWithFrame:CGRectMake(0, 0, kSize, kSize)];
    if (!self)
        return nil;
    _fromLeft = fromLeft;
    self.userInteractionEnabled = NO;
    self.layer.cornerRadius = kSize / 2;
    self.layer.borderWidth = 1;
    self.layer.borderColor = disabledColor().CGColor;
    _idleImage = [(fromLeft ? backGlyph(textColor()) : forwardGlyph(textColor())) retain];
    _readyImage = [(fromLeft ? backGlyph(baseColor()) : forwardGlyph(baseColor())) retain];
    _arrow = [[UIImageView alloc] initWithFrame:self.bounds];
    _arrow.contentMode = UIViewContentModeCenter;
    [self addSubview:_arrow];
    [self applyReady:NO];
    return self;
}

- (void)dealloc
{
    [_arrow release];
    [_idleImage release];
    [_readyImage release];
    [super dealloc];
}

- (void)applyReady:(BOOL)ready
{
    _ready = ready;
    self.backgroundColor = ready ? textColor() : raisedColor();
    _arrow.image = ready ? _readyImage : _idleImage;
}

- (void)moveToShare:(CGFloat)share height:(CGFloat)height
{
    const CGFloat inset = share * (kSize + kSideInset) - kSize / 2;
    self.center = CGPointMake(_fromLeft ? inset : self.superview.bounds.size.width - inset, height);
}

- (void)showDistance:(CGFloat)distance atHeight:(CGFloat)height
{
    const BOOL ready = distance >= kReadyDistance;
    if (ready != _ready)
        [self applyReady:ready];
    [self moveToShare:MIN(1, distance / kReadyDistance) height:height];
}

- (void)hide
{
    [UIView animateWithDuration:kHideDuration animations:^{ [self moveToShare:0 height:self.center.y]; } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}

@end
