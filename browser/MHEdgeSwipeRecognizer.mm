#import "MHEdgeSwipeRecognizer.h"

#import <UIKit/UIGestureRecognizerSubclass.h>

#include "page/touch_map.h"

namespace {

constexpr CGFloat kEdgeWidth = 16;
constexpr NSTimeInterval kPageAnswerTime = 0.1;

}

@interface MHEdgeSwipeRecognizer ()

- (id<MHEdgeSwipeRecognizerDelegate>)edgeDelegate;
- (void)pageDidNotAnswer;
- (void)stopWaiting;

@end

@implementation MHEdgeSwipeRecognizer

@synthesize fromLeft = _fromLeft;
@synthesize startPoint = _startPoint;
@synthesize currentPoint = _currentPoint;

- (id)initWithTarget:(id)target action:(SEL)action
{
    self = [super initWithTarget:target action:action];
    if (self)
        self.delaysTouchesEnded = NO;
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [super dealloc];
}

- (id<MHEdgeSwipeRecognizerDelegate>)edgeDelegate
{
    return static_cast<id<MHEdgeSwipeRecognizerDelegate>>(self.delegate);
}

- (CGFloat)distance
{
    const CGFloat shift = _currentPoint.x - _startPoint.x;
    return MAX(0, _fromLeft ? shift : -shift);
}

- (void)stopWaiting
{
    _waiting = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(pageDidNotAnswer) object:nil];
}

- (void)pageDidNotAnswer
{
    _waiting = NO;
    if (self.state != UIGestureRecognizerStatePossible || !_touch)
        return;
    self.state = [[self edgeDelegate] edgeSwipeStaysAllowed:self] ? UIGestureRecognizerStateBegan : UIGestureRecognizerStateFailed;
}

- (void)reset
{
    [super reset];
    [self stopWaiting];
    _touch = nil;
}

- (void)touchesBegan:(NSSet*)touches withEvent:(UIEvent*)event
{
    [super touchesBegan:touches withEvent:event];
    if (_touch) {
        self.state = self.state == UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
        return;
    }
    UITouch* touch = [touches anyObject];
    const CGPoint point = [touch locationInView:self.view];
    const CGFloat width = self.view.bounds.size.width;
    _fromLeft = point.x < width / 2;
    const CGFloat inset = _fromLeft ? point.x : width - point.x;
    if ([touches count] != 1 || inset > kEdgeWidth || ![[self edgeDelegate] edgeSwipe:self canStartFromLeft:_fromLeft]) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    _touch = touch;
    _startPoint = point;
    _currentPoint = point;
}

- (void)touchesMoved:(NSSet*)touches withEvent:(UIEvent*)event
{
    [super touchesMoved:touches withEvent:event];
    if (!_touch || ![touches containsObject:_touch])
        return;
    _currentPoint = [_touch locationInView:self.view];
    if (self.state != UIGestureRecognizerStatePossible) {
        self.state = UIGestureRecognizerStateChanged;
        return;
    }
    const CGFloat x = _currentPoint.x - _startPoint.x;
    const CGFloat y = _currentPoint.y - _startPoint.y;
    if (hypotf(x, y) <= mh::page::kTouchSlop)
        return;
    if (![self distance] || !mh::page::pansHorizontally(x, y)) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    if (_waiting) {
        if (![[self edgeDelegate] edgeSwipeStaysAllowed:self])
            self.state = UIGestureRecognizerStateFailed;
        return;
    }
    switch ([[self edgeDelegate] edgeSwipeDecision:self]) {
    case MHEdgeSwipeRefused:
        self.state = UIGestureRecognizerStateFailed;
        break;
    case MHEdgeSwipeAccepted:
        self.state = UIGestureRecognizerStateBegan;
        break;
    case MHEdgeSwipeUndecided:
        _waiting = YES;
        [self performSelector:@selector(pageDidNotAnswer) withObject:nil afterDelay:kPageAnswerTime inModes:[NSArray arrayWithObject:NSRunLoopCommonModes]];
        break;
    }
}

- (void)touchesEnded:(NSSet*)touches withEvent:(UIEvent*)event
{
    [super touchesEnded:touches withEvent:event];
    if (!_touch || ![touches containsObject:_touch])
        return;
    _currentPoint = [_touch locationInView:self.view];
    self.state = self.state == UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateEnded;
}

- (void)touchesCancelled:(NSSet*)touches withEvent:(UIEvent*)event
{
    [super touchesCancelled:touches withEvent:event];
    self.state = self.state == UIGestureRecognizerStatePossible ? UIGestureRecognizerStateFailed : UIGestureRecognizerStateCancelled;
}

@end
