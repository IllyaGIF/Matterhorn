#import <UIKit/UIKit.h>

@class MHFindBar;

@protocol MHFindBarDelegate <NSObject>

- (void)findBar:(MHFindBar*)findBar didRequestText:(NSString*)text forward:(BOOL)forward;
- (void)findBarDidClearText:(MHFindBar*)findBar;
- (void)findBarDidFinish:(MHFindBar*)findBar;

@end

@interface MHFindBar : UIView <UITextFieldDelegate> {
    id<MHFindBarDelegate> _delegate;
    UIView* _pill;
    UITextField* _field;
    UILabel* _countLabel;
    UIButton* _previousButton;
    UIButton* _nextButton;
    UIButton* _doneButton;
}

@property (nonatomic, assign) id<MHFindBarDelegate> delegate;

- (void)beginEditing;
- (void)showMatch:(NSUInteger)index ofCount:(NSUInteger)count;
- (void)clearCount;
- (void)findAgain;

@end
