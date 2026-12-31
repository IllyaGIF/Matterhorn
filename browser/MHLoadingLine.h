#import <UIKit/UIKit.h>

@interface MHLoadingLine : UIView {
    CALayer* _segment;
    BOOL _running;
}

- (void)applyAppearance;
- (void)setRunning:(BOOL)running;

@end
