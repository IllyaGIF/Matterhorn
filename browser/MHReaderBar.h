#import <UIKit/UIKit.h>

#include "page/article.h"

@class MHReaderBar;

@protocol MHReaderBarDelegate <NSObject>

- (void)readerBar:(MHReaderBar*)readerBar didChooseStyle:(mh::page::ReaderStyle)style;
- (void)readerBarDidFinish:(MHReaderBar*)readerBar;

@end

@interface MHReaderBar : UIView {
    id<MHReaderBarDelegate> _delegate;
    mh::page::ReaderStyle _style;
    UILabel* _titleLabel;
    UIButton* _smallerButton;
    UIButton* _largerButton;
    UIButton* _themeButton;
    UIButton* _doneButton;
}

@property (nonatomic, assign) id<MHReaderBarDelegate> delegate;

+ (mh::page::ReaderStyle)savedStyle;

@end
