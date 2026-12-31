#import <UIKit/UIKit.h>

#include "net/http_transaction.h"

@interface MHErrorView : UIView {
    UILabel* _titleLabel;
    UILabel* _detailLabel;
    UIButton* _retryButton;
    mh::net::NetError _error;
    NSString* _address;
    BOOL _interrupted;
}

+ (BOOL)explainsError:(mh::net::NetError)error;
- (id)initWithTarget:(id)target retryAction:(SEL)retryAction;
- (void)applyAppearance;
- (void)showText;
- (void)showInterruptedAddress:(NSString*)address;
- (void)showError:(mh::net::NetError)error address:(NSString*)address;

@end
