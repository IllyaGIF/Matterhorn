#import "MHLoadingLine.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppearance.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kSegmentShare = 0.35f;
constexpr CFTimeInterval kPassDuration = 1.1;
NSString* const kPassAnimation = @"pass";

}

@implementation MHLoadingLine

- (id)initWithFrame:(CGRect)frame
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.hidden = YES;
    self.clipsToBounds = YES;
    self.userInteractionEnabled = NO;
    _segment = [[CALayer alloc] init];
    [self applyAppearance];
    [self.layer addSublayer:_segment];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(restartPass) name:UIApplicationWillEnterForegroundNotification object:nil];
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_segment release];
    [super dealloc];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    const CGRect frame = CGRectMake(-size.width * kSegmentShare, 0, size.width * kSegmentShare, size.height);
    if (CGRectEqualToRect(_segment.frame, frame))
        return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _segment.frame = frame;
    [CATransaction commit];
    [self restartPass];
}

- (void)applyAppearance
{
    _segment.backgroundColor = textColor().CGColor;
}

- (void)restartPass
{
    [_segment removeAnimationForKey:kPassAnimation];
    if (!_running)
        return;
    CABasicAnimation* pass = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    pass.fromValue = [NSNumber numberWithFloat:0];
    pass.toValue = [NSNumber numberWithFloat:self.bounds.size.width * (1 + kSegmentShare)];
    pass.duration = kPassDuration;
    pass.repeatCount = HUGE_VALF;
    pass.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [_segment addAnimation:pass forKey:kPassAnimation];
}

- (void)setRunning:(BOOL)running
{
    if (_running == running)
        return;
    _running = running;
    self.hidden = !running;
    [self restartPass];
}

@end
