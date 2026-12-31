#import <UIKit/UIKit.h>

typedef UIImage* (*MHSettingGlyph)(UIColor*);

@interface MHSetting : NSObject {
    NSString* _title;
    NSString* _detail;
    NSString* _value;
    MHSettingGlyph _glyph;
    SEL _action;
    BOOL _opensChoices;
    BOOL _switchable;
    BOOL _on;
}

@property (nonatomic, readonly) NSString* title;
@property (nonatomic, readonly) NSString* detail;
@property (nonatomic, readonly) NSString* value;
@property (nonatomic, readonly) MHSettingGlyph glyph;
@property (nonatomic, readonly) SEL action;
@property (nonatomic, readonly) BOOL opensChoices;
@property (nonatomic, readonly) BOOL switchable;
@property (nonatomic, assign) BOOL on;

+ (MHSetting*)choiceWithTitle:(NSString*)title value:(NSString*)value glyph:(MHSettingGlyph)glyph action:(SEL)action;
+ (MHSetting*)commandWithTitle:(NSString*)title detail:(NSString*)detail glyph:(MHSettingGlyph)glyph action:(SEL)action;
+ (MHSetting*)switchWithTitle:(NSString*)title detail:(NSString*)detail glyph:(MHSettingGlyph)glyph on:(BOOL)on action:(SEL)action;

@end

@interface MHSettingGroup : NSObject {
    NSString* _title;
    NSArray* _settings;
}

@property (nonatomic, readonly) NSString* title;
@property (nonatomic, readonly) NSArray* settings;

+ (MHSettingGroup*)groupWithTitle:(NSString*)title settings:(NSArray*)settings;

@end

@interface MHSettingsView : UIView {
    id _target;
    UIScrollView* _scrollView;
    NSArray* _groups;
    NSString* _version;
    NSString* _note;
    NSMutableArray* _cards;
    UIView* _footer;
    CGFloat _arrangedWidth;
    BOOL _complete;
}

@property (nonatomic, assign) id target;
@property (nonatomic, assign) CGPoint contentOffset;

+ (CGFloat)columnInsetForWidth:(CGFloat)width;
- (void)setGroups:(NSArray*)groups version:(NSString*)version note:(NSString*)note;
- (CGRect)rectOfSettingWithAction:(SEL)action;

@end
