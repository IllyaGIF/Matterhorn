#import <UIKit/UIKit.h>

@interface MHPanelView : UIView {
    UILabel* _titleLabel;
    UIButton* _doneButton;
    UIView* _contentView;
    CGFloat _topInset;
    CGFloat (^_columnInset)(CGFloat);
}

@property (nonatomic, assign) CGFloat topInset;

- (id)initWithTitle:(NSString*)title contentView:(UIView*)contentView target:(id)target doneAction:(SEL)doneAction;
- (void)useLargeTitleWithColumnInset:(CGFloat (^)(CGFloat width))columnInset;

@end
