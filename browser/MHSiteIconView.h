#import <UIKit/UIKit.h>

@interface MHSiteIconView : UIView {
    NSString* _address;
    UILabel* _letter;
    UIImageView* _icon;
}

@property (nonatomic, copy) NSString* address;

@end
