#import <UIKit/UIKit.h>

@interface MHSwitchView : UIView {
    UIView* _knob;
    BOOL _on;
}

@property (nonatomic, assign) BOOL on;

- (void)setOn:(BOOL)on animated:(BOOL)animated;

@end
