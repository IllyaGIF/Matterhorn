#import <UIKit/UIKit.h>

@class MHEdgeSwipeRecognizer;

typedef enum {
    MHEdgeSwipeRefused,
    MHEdgeSwipeAccepted,
    MHEdgeSwipeUndecided
} MHEdgeSwipeDecision;

@protocol MHEdgeSwipeRecognizerDelegate <UIGestureRecognizerDelegate>

- (BOOL)edgeSwipe:(MHEdgeSwipeRecognizer*)edgeSwipe canStartFromLeft:(BOOL)fromLeft;
- (MHEdgeSwipeDecision)edgeSwipeDecision:(MHEdgeSwipeRecognizer*)edgeSwipe;
- (BOOL)edgeSwipeStaysAllowed:(MHEdgeSwipeRecognizer*)edgeSwipe;

@end

@interface MHEdgeSwipeRecognizer : UIGestureRecognizer {
    UITouch* _touch;
    CGPoint _startPoint;
    CGPoint _currentPoint;
    BOOL _fromLeft;
    BOOL _waiting;
}

@property (nonatomic, readonly) BOOL fromLeft;
@property (nonatomic, readonly) CGPoint startPoint;
@property (nonatomic, readonly) CGPoint currentPoint;

- (CGFloat)distance;

@end
