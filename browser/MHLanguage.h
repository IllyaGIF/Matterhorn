#import <Foundation/Foundation.h>

@interface MHLanguage : NSObject {
    NSString* _code;
    NSString* _name;
}

@property (nonatomic, readonly) NSString* code;
@property (nonatomic, readonly) NSString* name;

+ (void)install;
+ (NSArray*)availableLanguages;
+ (MHLanguage*)chosenLanguage;
+ (void)chooseLanguage:(MHLanguage*)language;

@end
