#import <UIKit/UIKit.h>

@class MHDialogView;
@class MHLoadingLine;

@protocol MHDialogViewDelegate <NSObject>

- (void)dialogView:(MHDialogView*)dialogView didFinishAccepted:(BOOL)accepted;

@end

@interface MHDialogView : UIView <UITextFieldDelegate> {
    id<MHDialogViewDelegate> _delegate;
    UIView* _panel;
    UIScrollView* _textView;
    UILabel* _titleLabel;
    UILabel* _messageLabel;
    UIView* _fieldBackground;
    UITextField* _field;
    UIView* _buttonSeparator;
    UIView* _middleSeparator;
    UIButton* _cancelButton;
    UIButton* _acceptButton;
    UIView* _track;
    UIView* _trackFill;
    MHLoadingLine* _activityLine;
    CGFloat _progress;
    CGFloat _keyboardTop;
}

@property (nonatomic, assign) id<MHDialogViewDelegate> delegate;
@property (nonatomic, assign) CGFloat keyboardTop;

- (id)initWithTitle:(NSString*)title message:(NSString*)message cancelTitle:(NSString*)cancelTitle acceptTitle:(NSString*)acceptTitle input:(NSString*)input;
- (void)presentInView:(UIView*)view;
- (void)setMessage:(NSString*)message;
- (void)showProgress:(CGFloat)progress;
- (void)showActivity;
- (void)removeButtons;
- (NSString*)input;
- (void)finishAccepted:(BOOL)accepted;

@end
