#import <UIKit/UIKit.h>

@interface MHEdgeArrowView : UIView {
    UIImageView* _arrow;
    UIImage* _idleImage;
    UIImage* _readyImage;
    BOOL _fromLeft;
    BOOL _ready;
}

@property (nonatomic, readonly, getter=isReady) BOOL ready;

- (id)initFromLeft:(BOOL)fromLeft;
- (void)showDistance:(CGFloat)distance atHeight:(CGFloat)height;
- (void)hide;

@end
