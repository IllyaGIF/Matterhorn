#import <UIKit/UIKit.h>

@interface MHMenuItem : NSObject {
    NSString* _title;
    NSString* _detail;
    UIImage* _picture;
    BOOL _selected;
    SEL _action;
    id _value;
}

@property (nonatomic, readonly) NSString* title;
@property (nonatomic, readonly) NSString* detail;
@property (nonatomic, readonly) UIImage* picture;
@property (nonatomic, readonly) BOOL selected;
@property (nonatomic, readonly) SEL action;
@property (nonatomic, readonly) id value;

+ (MHMenuItem*)itemWithTitle:(NSString*)title detail:(NSString*)detail action:(SEL)action;
+ (MHMenuItem*)itemWithTitle:(NSString*)title detail:(NSString*)detail action:(SEL)action value:(id)value;
+ (MHMenuItem*)choiceWithTitle:(NSString*)title picture:(UIImage*)picture selected:(BOOL)selected action:(SEL)action value:(id)value;

@end

@interface MHMenuTile : UIButton

@end

@interface MHMenuView : UIView {
    UIControl* _shade;
    UIScrollView* _panel;
    UILabel* _titleLabel;
    NSArray* _items;
    NSMutableArray* _rows;
    id _target;
    CGRect _anchor;
    CGFloat _rowHeight;
    BOOL _tiled;
    CGSize _arrangedSize;
}

- (id)initWithItems:(NSArray*)items title:(NSString*)title target:(id)target;
- (void)addItem:(MHMenuItem*)item;
- (void)presentInView:(UIView*)view anchor:(CGRect)anchor;
- (void)dismiss;

@end
