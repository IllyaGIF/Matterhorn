#import <UIKit/UIKit.h>

@class MHContentBlocker;
@class MHSwitchView;

@interface MHWelcomeView : UIView {
    MHContentBlocker* _contentBlocker;
    UIImageView* _mountain;
    UILabel* _titleLabel;
    UILabel* _summaryLabel;
    UILabel* _searchLabel;
    NSMutableArray* _engineButtons;
    UIButton* _blockingButton;
    MHSwitchView* _blockingSwitch;
    UIButton* _startButton;
    CGFloat _topInset;
}

@property (nonatomic, assign) CGFloat topInset;

+ (BOOL)isNeeded;
+ (void)finish;
- (id)initWithContentBlocker:(MHContentBlocker*)contentBlocker target:(id)target startAction:(SEL)startAction;

@end
